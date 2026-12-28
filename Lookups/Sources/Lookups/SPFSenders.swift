/// Every server a domain's SPF record lets send, its includes followed to the addresses they name.
/// `SPF` stops where a receiver does; this goes on, to show what the owner meant to allow.
public struct SPFSenders: Equatable, Sendable {
    public struct Sender: Equatable, Sendable {
        public enum Who: Equatable, Sendable {
            /// Addresses or blocks; `host` where the record names a server instead.
            case addresses([String], host: String?)
            /// A term only a receiver can judge, as the record has it: it depends on the sender.
            case rule(String)
            case everyone
            case noAddress(host: String)
            case unanswered(host: String)
            /// Past `nameLimit`.
            case notAsked(host: String)
        }

        public let who: Who
        /// False where the term, or the include that led to it, has a sign other than `+`.
        public let allowed: Bool
    }

    /// One SPF record on the way.
    public struct Source: Equatable, Sendable {
        public enum Outcome: Equatable, Sendable {
            case read([Sender])
            /// None, several, or one that breaks the grammar: receivers use none of it.
            case unusable
            case unanswered
            case notAsked
        }

        public let name: String
        /// The record that includes it; nil for the domain's own.
        public let via: String?
        public internal(set) var outcome: Outcome
    }

    /// Names asked about for one domain, includes first. Receivers stop at ten, so few records that
    /// work come near it, and a stranger's record can name thousands.
    public static let nameLimit = 50
    static let sendersPerRecord = 500
    static let addressesPerHost = 16

    /// The domain's own first, then what it includes, then what those do.
    public internal(set) var sources: [Source] = []

    /// Every address and block that may send, once each.
    public var addresses: [String] {
        var seen = Set<String>()
        return sources.flatMap(\.senders).filter(\.allowed).flatMap(\.addresses).filter { seen.insert($0).inserted }
    }

    public var letsEveryoneSend: Bool { sources.contains { $0.senders.contains { $0.allowed && $0.who == .everyone } } }

    /// Some of it was left out, for size.
    public internal(set) var isCut = false

    /// `record`: the domain's own, as `SPF.read` found it.
    public static func read(_ domain: String, record: String, ask: @escaping Ask) async -> SPFSenders {
        var out = SPFSenders()
        let domain = hostName(domain)
        var names = nameLimit, seen: Set<String> = [domain]
        var drafts: [[Draft]?] = []
        var level = [(source: Source(name: domain, via: nil, outcome: .read([])), allowed: true)]
        var answers: [DNSAnswer] = [.records([Record(name: domain, type: .txt, ttl: 0, value: .text(record))])]
        while !level.isEmpty {
            var next: [(source: Source, allowed: Bool)] = []
            for ((source, allowed), answer) in zip(level, answers) {
                var source = source
                let records = answer.texts.filter(SPF.isRecord)
                guard answer != .failed, records.count == 1, let terms = terms(records[0]) else {
                    source.outcome = answer == .failed ? .unanswered : .unusable
                    out.sources.append(source)
                    drafts.append(nil)
                    continue
                }
                out.sources.append(source)
                var found: [Draft] = []
                for (text, term) in terms {
                    let passes = allowed && SPFTerm.sign(of: text) == .pass
                    func follow(_ name: String) {
                        guard !name.contains("%") else { return found.append(.init(term: .sender(.rule(text)), allowed: passes)) }
                        guard seen.insert(name).inserted else { return }
                        guard names > 0 else {
                            // The first of them says so for all.
                            if !out.isCut { next.append((Source(name: name, via: source.name, outcome: .notAsked), passes)) }
                            out.isCut = true
                            return
                        }
                        names -= 1
                        next.append((Source(name: name, via: source.name, outcome: .read([])), passes))
                    }
                    switch term {
                    case .include(let name), .redirect(let name): follow(name)
                    case .ip(let address): found.append(.init(term: .sender(.addresses([address], host: nil)), allowed: passes))
                    case .a(let name, let lengths): found.append(.init(term: .host(name ?? source.name, lengths, text), allowed: passes))
                    case .mx(let name, let lengths): found.append(.init(term: .mail(name ?? source.name, lengths, text), allowed: passes))
                    case .exists, .ptr: found.append(.init(term: .sender(.rule(text)), allowed: passes))
                    case .all(let sign): if sign == .pass { found.append(.init(term: .sender(.everyone), allowed: passes)) }
                    case .explanation, .unknownModifier: break
                    }
                }
                if found.count > sendersPerRecord { out.isCut = true }
                drafts.append(Array(found.prefix(sendersPerRecord)))
            }
            out.sources += next.filter { $0.source.outcome == .notAsked }.map(\.source)
            drafts += next.filter { $0.source.outcome == .notAsked }.map { _ in nil }
            level = next.filter { $0.source.outcome != .notAsked }
            answers = await each(level.map(\.source.name)) { await ask($0, .txt) }
        }
        await out.resolve(drafts, names: names, ask: ask)
        return out
    }

    /// A term, before the servers it names are looked up.
    private struct Draft {
        enum Term { case sender(Sender.Who), host(String, SPFTerm.Lengths, String), mail(String, SPFTerm.Lengths, String) }
        let term: Term
        let allowed: Bool
    }

    /// The terms a receiver would reach, or nil where one breaks the grammar.
    private static func terms(_ record: String) -> [(text: String, term: SPFTerm)]? {
        var terms: [(text: String, term: SPFTerm)] = []
        for text in record.split(separator: " ").dropFirst() {
            guard let term = SPFTerm(text) else { return nil }
            terms.append((String(text), term))
        }
        guard let all = terms.firstIndex(where: { if case .all = $0.term { true } else { false } }) else {
            // Read last, wherever it stands (section 6.1).
            func leads(_ t: SPFTerm) -> Bool { if case .redirect = t { true } else { false } }
            return terms.filter { !leads($0.term) } + terms.filter { leads($0.term) }
        }
        return terms[...all].filter { if case .redirect = $0.term { false } else { true } }
    }

    private mutating func resolve(_ drafts: [[Draft]?], names: Int, ask: @escaping Ask) async {
        var names = names
        /// As many as the limit leaves room for, once each. A macro stands for the sender, which only a receiver has.
        func take(_ wanted: [String]) -> [String] {
            var seen = Set<String>()
            let taken = Array(wanted.filter { !$0.contains("%") && seen.insert($0).inserted }.prefix(names))
            if taken.count < seen.count { isCut = true }
            names -= taken.count
            return taken
        }
        let all = drafts.compactMap { $0 }.flatMap { $0 }
        let mailNames = take(all.compactMap { if case .mail(let name, _, _) = $0.term { name } else { nil } })
        let mail = Dictionary(uniqueKeysWithValues: zip(mailNames, await Self.each(mailNames) { await ask($0, .mx) }))
        func servers(_ name: String) -> [String] {
            (mail[name]?.records ?? []).compactMap { if case .mail(_, let host) = $0.value { hostName(host) } else { nil } }
                .prefix(SPF.mailServerLimit).map { $0 }
        }
        let hosts = take(all.flatMap { draft -> [String] in
            switch draft.term {
            case .host(let name, _, _): [name]
            case .mail(let name, _, _): servers(name)
            case .sender: []
            }
        })
        let addresses = Dictionary(uniqueKeysWithValues: zip(hosts, await Self.each(hosts) { host in
            async let four = ask(host, .a)
            async let six = ask(host, .aaaa)
            return await (four: four, six: six)
        }))
        func who(_ host: String, _ lengths: SPFTerm.Lengths) -> Sender.Who {
            guard let answer = addresses[host] else { return .notAsked(host: host) }
            func list(_ answer: DNSAnswer, _ type: RecordType, _ length: String?) -> [String] {
                answer.records.compactMap { r in
                    guard r.type == type, case .address(let a) = r.value else { return nil }
                    return length.map { "\(a)/\($0)" } ?? a
                }
            }
            let found = list(answer.four, .a, lengths.four) + list(answer.six, .aaaa, lengths.six)
            if found.isEmpty { return answer.four == .failed || answer.six == .failed ? .unanswered(host: host) : .noAddress(host: host) }
            if found.count > Self.addressesPerHost { isCut = true }
            return .addresses(Array(found.prefix(Self.addressesPerHost)), host: host)
        }
        for (i, draft) in drafts.enumerated() {
            guard let draft else { continue }
            sources[i].outcome = .read(draft.flatMap { d -> [Sender] in
                let found: [Sender.Who] = switch d.term {
                case .sender(let w): [w]
                case .host(let name, _, let text) where name.contains("%"), .mail(let name, _, let text) where name.contains("%"): [.rule(text)]
                case .host(let name, let lengths, _): [who(name, lengths)]
                case .mail(let name, let lengths, _):
                    switch mail[name] {
                    case nil: [.notAsked(host: name)]
                    case .failed?: [.unanswered(host: name)]
                    default: servers(name).isEmpty ? [.noAddress(host: name)] : servers(name).map { who($0, lengths) }
                    }
                }
                return found.map { Sender(who: $0, allowed: d.allowed) }
            })
        }
    }

    /// `body` of every item at once, in the items' order.
    private static func each<R: Sendable>(_ items: [String], _ body: @escaping @Sendable (String) async -> R) async -> [R] {
        await withTaskGroup(of: (Int, R).self) { group in
            for (i, item) in items.enumerated() { group.addTask { (i, await body(item)) } }
            var out = [R?](repeating: nil, count: items.count)
            for await (i, r) in group { out[i] = r }
            return out.compactMap { $0 }
        }
    }
}

extension SPFSenders.Source {
    public var senders: [SPFSenders.Sender] { if case .read(let s) = outcome { s } else { [] } }
}

extension SPFSenders.Sender {
    public var addresses: [String] { if case .addresses(let a, _) = who { a } else { [] } }
}

extension SPFSenders.Source {
    /// What the record allows, as text: its addresses together on the first line, then a line for each server or rule.
    public var lines: [String] {
        switch outcome {
        case .unusable: return ["No usable SPF record"]
        case .unanswered: return ["The lookup went unanswered"]
        case .notAsked: return ["Not looked up, nor the rest: \(SPFSenders.nameLimit) names is this app's limit"]
        case .read(let senders):
            var plain: [String] = [], refused: [String] = [], others: [String] = []
            for s in senders {
                let text: String
                switch s.who {
                case .addresses(let a, host: nil):
                    if s.allowed { plain += a } else { refused += a }
                    continue
                case .addresses(let a, let host?): text = "\(host): \(a.joined(separator: ", "))"
                case .rule(let rule): text = "\(rule) (depends on the sender)"
                case .everyone: text = "Everyone"
                case .noAddress(let host): text = "\(host): no address"
                case .unanswered(let host): text = "\(host): no answer"
                case .notAsked(let host): text = "\(host): not looked up"
                }
                others.append(s.allowed ? text : "Not allowed: \(text)")
            }
            // Sixty of the longest blocks fit what a row draws; copying gives them all.
            let lines = [plain, refused].enumerated().filter { !$1.isEmpty }.map { ($0 == 0 ? "" : "Not allowed: ") + $1.listed(60) } + others
            return lines.isEmpty ? ["No servers of its own"] : lines
        }
    }
}
