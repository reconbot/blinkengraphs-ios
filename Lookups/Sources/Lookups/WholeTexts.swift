/// Reads a name's TXT records whole. A resolver on the way may cut a long set to fit one datagram
/// without marking it cut, and the system then hands over the part as if it were everything
/// (ADR 0038). The zone's own name servers, asked over TCP, send all of it.
public struct WholeTexts: Sendable {
    static let serversTried = 2

    private let ask: Ask
    private let exchange: Exchange
    /// How long the resolver may lag behind the name servers. Some drop a long set, and the system
    /// then says nothing for as long as it is given.
    private let patience: Duration

    public init(ask: @escaping Ask, patience: Duration = .seconds(1), exchange: @escaping Exchange) {
        self.ask = ask; self.patience = patience; self.exchange = exchange
    }

    /// Everything but a TXT question goes to the system's resolver alone.
    public func answer(_ name: String, _ type: RecordType) async -> DNSAnswer {
        guard type == .txt, !Self.holdsOneRecord(name) else { return await ask(name, type) }
        // Tasks of their own, since a system lookup can't be cancelled and a task group would wait for it.
        let (events, sender) = AsyncStream.makeStream(of: Event.self)
        Task { sender.yield(.system(await ask(name, .txt))) }
        Task {
            let whole = await authoritative(name)
            sender.yield(.whole(whole))
            guard whole?.isEmpty == false else { return }
            try? await Task.sleep(for: patience)
            sender.yield(.late)
        }
        var system: DNSAnswer?, whole: [Record]??
        for await event in events {
            switch event {
            case .system(let s): system = s
            case .whole(let w): whole = w
            case .late: system = system ?? .failed
            }
            if let system, let whole { return Self.choose(system: system, whole: whole) }
        }
        return .failed
    }

    private enum Event { case system(DNSAnswer), whole([Record]?), late }

    /// These names hold one record each, and most DKIM names tried are guesses.
    static func holdsOneRecord(_ name: String) -> Bool {
        ["_dmarc.", "_mta-sts.", "_smtp._tls."].contains(where: name.hasPrefix) || name.contains("._domainkey.")
    }

    /// The resolver's answer stands where it holds something the name servers don't: a network can
    /// answer for a domain differently inside.
    static func choose(system: DNSAnswer, whole: [Record]?) -> DNSAnswer {
        guard let whole, !whole.isEmpty else { return system }
        return Set(system.texts).isSubset(of: DNSAnswer.records(whole).texts) ? .records(whole) : system
    }

    private func authoritative(_ name: String) async -> [Record]? {
        for server in await servers(for: name).prefix(Self.serversTried) {
            guard let reply = await exchange(server, Question(name, .txt)), reply.authoritative, reply.code == 0, !reply.truncated else { continue }
            return reply.answers.filter { $0.type == .txt }
        }
        return nil
    }

    /// Of the closest zone above the name, or the name's own.
    private func servers(for name: String) async -> [String] {
        let labels = hostName(name).split(separator: ".")
        for i in labels.indices.dropLast() {
            let zone = labels[i...].joined(separator: ".")
            let found = await ask(zone, .ns).records.compactMap { r -> String? in
                if r.name == zone, case .host(let host) = r.value, r.type == .ns, !host.isEmpty { host } else { nil }
            }
            if !found.isEmpty { return found.sorted() }
        }
        return []
    }
}
