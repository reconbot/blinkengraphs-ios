/// A name found at or under a domain, and everywhere it was found (spec rules/hostnames.md).
public struct Hostname: Equatable, Sendable {
    /// In the order shown.
    public enum Source: String, CaseIterable, Sendable {
        case siteCertificate = "site-certificate", certificate, mailServer = "mail-server", nameServer = "name-server", alias, service
    }

    public let name: String
    public let sources: [Source]

    /// A pattern such as `*.example.com` names no host.
    public var isPattern: Bool { name.hasPrefix("*.") }

    public init(name: String, sources: [Source]) { self.name = name; self.sources = sources }

    /// Each name once, ordered from its last label.
    public static func all(under zone: String, _ found: [Source: [String]]) -> [Hostname] {
        let zone = hostName(zone)
        var sources: [String: Set<Source>] = [:]
        for (source, names) in found {
            for name in names.lazy.map(hostName) where name == zone || name.hasSuffix("." + zone) {
                if sources[name] != nil || isHost(name) { sources[name, default: []].insert(source) }
            }
        }
        // A byte below any in a label keeps a domain and all under it together, in the certificate index's order.
        return sources.map { name, s in (key: name.split(separator: ".").reversed().joined(separator: "\u{1}"), name, s) }
            .sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
            .map { _, name, s in Hostname(name: name, sources: Source.allCases.filter(s.contains)) }
    }

    private static func isHost(_ name: String) -> Bool {
        guard name.utf8.count <= 253 else { return false }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        return labels.enumerated().allSatisfy { i, label in
            if i == 0, label == "*", labels.count > 1 { return true }
            return (1...63).contains(label.utf8.count) && label.utf8.allSatisfy { b in
                (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(b) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(b) || b == UInt8(ascii: "-") || b == UInt8(ascii: "_")
            }
        }
    }
}

/// Whether public DNS still has a name.
public enum Liveness: Equatable, Sendable {
    case live
    case noAddress
    case absent
    /// Made-up names under this parent get the same answer.
    case everyName(parent: String)
    case unanswered

    /// What DNS said of a name, whatever that makes of it.
    public struct Answer: Equatable, Sendable {
        public let state: Liveness
        /// The name its CNAME record points to.
        public let alias: String?
        /// IPv4 before IPv6, each by its number: resolvers turn the order round from one answer to the next.
        public let addresses: [String]

        public init(_ state: Liveness, alias: String? = nil, addresses: [String] = []) { self.state = state; self.alias = alias; self.addresses = addresses }
    }

    /// The spec's `hostnames` in lookups/checks.json.
    public static let atATime = 50
    public static let madeUp = 2
    private static let atOnce = 10

    /// Says of each of `names` as soon as it is known. `nonsense`: new random labels.
    public static func read(_ names: [String], zone: String, nonsense: @escaping @Sendable () -> [String], exchange: @escaping Exchange,
                            found: @escaping @Sendable (String, Answer) async -> Void) async {
        let zone = hostName(zone)
        // One that is silent would cost its whole timeout at every name.
        let resolvers = await withTaskGroup(of: (Int, Bool).self) { group in
            for (i, r) in PublicResolver.all.enumerated() {
                group.addTask { (i, await exchange(r.address, Question(zone, .soa, recursive: true)) != nil) }
            }
            var up: [Int] = []
            for await (i, answers) in group where answers { up.append(i) }
            return up.sorted().map { PublicResolver.all[$0].address }
        }
        let parents = Parents { parent in
            await withTaskGroup(of: Look.self) { group in
                for label in nonsense() { group.addTask { await look("\(label).\(parent)", resolvers, exchange) } }
                return await group.reduce(into: []) { $0.append($1) }
            }
        }
        await withTaskGroup(of: Void.self) { group in
            var rest = names[...]
            func next() {
                guard let name = rest.popFirst() else { return }
                group.addTask {
                    guard !Task.isCancelled else { return }
                    let look = await look(hostName(name), resolvers, exchange)
                    let state = await state(look, of: hostName(name), zone: zone, parents: parents)
                    if !Task.isCancelled { await found(name, Answer(state, alias: look.alias, addresses: look.addresses)) }
                }
            }
            for _ in 0..<atOnce { next() }
            while await group.next() != nil { next() }
        }
    }

    private static func state(_ look: Look, of name: String, zone: String, parents: Parents) async -> Liveness {
        switch look.found {
        case .silence: return .unanswered
        case .noName: return .absent
        case .noAddress: return .noAddress
        case .address:
            // No wildcard covers the domain itself.
            guard name != zone, let dot = name.firstIndex(of: ".") else { return .live }
            let parent = String(name[name.index(after: dot)...]), others = await parents.looks(parent)
            guard others.contains(where: { $0.found != .silence }) else { return .unanswered }
            return isSame(look, as: others.filter { $0.found == .address }) ? .everyName(parent: parent) : .live
        }
    }

    private static func isSame(_ look: Look, as made: [Look]) -> Bool {
        if let alias = look.alias, made.contains(where: { $0.alias == alias }) { return true }
        let all = made.reduce(into: Set<String>()) { $0.formUnion($1.addresses) }
        if !all.isDisjoint(with: look.addresses) { return true }
        // They differ from each other, so each question gets a few of a pool.
        guard let first = made.first, made.contains(where: { $0.addresses != first.addresses }) else { return false }
        return !Set(all.compactMap(addressNetwork)).isDisjoint(with: look.addresses.compactMap(addressNetwork))
    }

    private struct Look: Sendable {
        /// `noAddress`: the name is there without one. `silence`: at least half the answer is missing, and the rest has no address.
        enum Found { case address, noAddress, noName, silence }

        let found: Found
        let alias: String?
        let addresses: [String]
    }

    private static func look(_ name: String, _ resolvers: [String], _ exchange: Exchange) async -> Look {
        @Sendable func ask(_ type: RecordType) async -> DNSReply? {
            for r in resolvers { if let reply = await exchange(r, Question(name, type, recursive: true)), reply.isAnswer { return reply } }
            return nil
        }
        async let v4 = ask(.a)
        async let v6 = ask(.aaaa)
        let replies = await [v4, v6], records = replies.compactMap { $0?.answers }.flatMap { $0 }
        let forward = Forward(name, records)
        let found: Look.Found = if !forward.addresses.isEmpty { .address }
            else if replies.contains(nil) { .silence }
            // The code of an alias's answer is that of the name it leads to.
            else if replies.contains(where: { $0?.code == 3 }), !records.contains(where: { $0.name == name }) { .noName }
            else { .noAddress }
        let ordered = forward.addresses.map { (text: $0, bytes: addressBytes($0) ?? []) }
            .sorted { $0.bytes.count != $1.bytes.count ? $0.bytes.count < $1.bytes.count : $0.bytes.lexicographicallyPrecedes($1.bytes) }
        return Look(found: found, alias: forward.chain.dropFirst().first, addresses: ordered.map(\.text))
    }

    /// What made-up names under each parent get, asked once however many names need it.
    private actor Parents {
        private let ask: @Sendable (String) async -> [Look]
        private var asked: [String: Task<[Look], Never>] = [:]

        init(_ ask: @escaping @Sendable (String) async -> [Look]) { self.ask = ask }

        func looks(_ parent: String) async -> [Look] {
            let task = asked[parent] ?? Task { await ask(parent) }
            asked[parent] = task
            return await task.value
        }
    }
}

/// Its first 24 bits for IPv4 and 48 for IPv6, about the smallest network the internet routes.
func addressNetwork(_ address: String) -> [UInt8]? {
    addressBytes(address).map { Array($0.prefix($0.count == 4 ? 3 : 6)) }
}
