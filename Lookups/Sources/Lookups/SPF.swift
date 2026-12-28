/// Which servers may send mail as a domain (RFC 7208).
public struct SPF: Equatable, Sendable {
    public enum Rest: Equatable, Sendable { case fail, softFail, neutral, pass }

    public enum Problem: Equatable, Sendable {
        /// Receivers then treat the domain as having a broken record (section 4.5).
        case severalRecords
        /// A term outside the grammar voids the whole record (section 4.6). `domain` is whose record.
        case syntax(term: String, domain: String)
        /// Section 4.6.4: past ten, receivers stop and return an error.
        case tooManyLookups
        /// Section 4.6.4: so do more than two that find nothing.
        case tooManyVoidLookups([String])
        /// Section 4.6.4: so does an `mx` term that leads to more than ten servers.
        case tooManyMailServers(String)
        case broken(include: String)
        case unanswered(name: String)
        /// Section 5.5: "SHOULD NOT be published".
        case usesPTR
        /// Section 5.1: ignored, so a server listed there isn't allowed. A redirect beside `all` is
        /// ignored wherever it stands (section 6.1).
        case ignored([String])
        case repeated(include: String)
        /// The SPF record type, which section 3.1 retired.
        case oldType

        /// Receivers get an error instead of an answer, so the record protects nothing.
        public var isFatal: Bool {
            switch self {
            case .severalRecords, .syntax, .tooManyLookups, .tooManyVoidLookups, .tooManyMailServers, .broken: true
            case .unanswered, .usesPTR, .ignored, .repeated, .oldType: false
            }
        }

        var isUnanswered: Bool { if case .unanswered = self { true } else { false } }
    }

    public static let lookupLimit = 10
    public static let voidLimit = 2
    static let mailServerLimit = 10

    public internal(set) var record: String?
    /// The domains it includes, in order, at the top level only: these are the services in use.
    public internal(set) var includes: [String] = []
    /// Terms that make the receiver ask DNS, its includes' own counted.
    public internal(set) var lookups = 0
    /// What becomes of every other sender; nil when the record doesn't say, which means neutral.
    public internal(set) var rest: Rest?
    public internal(set) var problems: [Problem] = []
    /// Names it looks up that lead nowhere.
    public internal(set) var voids: [String] = []

    /// Nil when the question itself went unanswered.
    public static func read(_ domain: String, ask: Ask) async -> SPF? {
        var spf = SPF()
        async let old = ask(domain, .spf)
        let answer = await ask(domain, .txt)
        guard answer != .failed else { return nil }
        let records = answer.texts.filter(isRecord)
        if records.count > 1 { spf.problems.append(.severalRecords) }
        if let record = records.first {
            spf.record = record
            if records.count == 1 { await spf.walk(record, of: hostName(domain), seen: [hostName(domain)], top: true, own: true, ask: ask) }
            if spf.voids.count > voidLimit { spf.problems.append(.tooManyVoidLookups(spf.voids)) }
        }
        if await old.records.contains(where: { $0.type == .spf }) { spf.problems.append(.oldType) }
        return spf
    }

    static func isRecord(_ text: String) -> Bool {
        let text = text.lowercased()
        return text == "v=spf1" || text.hasPrefix("v=spf1 ")
    }

    /// `top`: its `all` decides for the domain, as a redirect's does too. `own`: the domain's owner wrote it.
    private mutating func walk(_ record: String, of domain: String, seen: Set<String>, top: Bool, own: Bool, ask: Ask) async {
        guard let terms = parse(record, of: domain) else { return }
        let all = terms.firstIndex { if case .all = $0.term { true } else { false } }
        if own { advise(terms, all: all) }
        // Said before the lookups, which may stop short of it.
        if top || rest == nil, let all, case .all(let sign) = terms[all].term { rest = sign }
        for (_, term) in terms {
            switch term {
            // Nothing after it is ever read.
            case .all: return
            case .ip, .explanation, .unknownModifier: continue
            // Read last, wherever it stands, and only where the record has no `all` (section 6.1).
            case .redirect: continue
            case .include(let name):
                guard count() else { return }
                if own { includes.append(name) }
                await follow(name, seen: seen, redirect: false, ask: ask)
            case .a(let name, _):
                guard count() else { return }
                await look(name ?? domain, [.a, .aaaa], ask: ask)
            case .exists(let name):
                guard count() else { return }
                await look(name, [.a], ask: ask)
            case .mx(let name, _):
                guard count() else { return }
                if await look(name ?? domain, [.mx], ask: ask) > Self.mailServerLimit { problems.append(.tooManyMailServers(name ?? domain)) }
            case .ptr:
                guard count() else { return }
            }
            if problems.contains(.tooManyLookups) { return }
        }
        for case (_, .redirect(let name)) in terms where all == nil {
            guard count() else { return }
            await follow(name, seen: seen, redirect: true, ask: ask)
        }
    }

    private mutating func parse(_ record: String, of domain: String) -> [(text: String, term: SPFTerm)]? {
        var terms: [(String, SPFTerm)] = [], once = Set<String>()
        // Only a space separates terms.
        for text in record.split(separator: " ").dropFirst() {
            let term = SPFTerm(text)
            // Each may appear once (section 6).
            let modifier: String? = switch term { case .redirect: "redirect"; case .explanation: "exp"; default: nil }
            guard let term, modifier.map({ once.insert($0).inserted }) ?? true else {
                problems.append(.syntax(term: String(text), domain: domain))
                return nil
            }
            terms.append((String(text), term))
        }
        return terms
    }

    /// What works, but not as its author may think.
    private mutating func advise(_ terms: [(text: String, term: SPFTerm)], all: Int?) {
        if terms.contains(where: { if case .ptr = $0.term { true } else { false } }) { problems.append(.usesPTR) }
        if let all {
            let ignored = terms.enumerated().filter { i, t in
                switch t.term {
                case .redirect: true
                case .explanation, .unknownModifier: false
                default: i > all
                }
            }
            if !ignored.isEmpty { problems.append(.ignored(ignored.map(\.element.text))) }
        }
        var seen = Set<String>(), told = Set<String>()
        for case (_, .include(let name)) in terms where !seen.insert(name).inserted && told.insert(name).inserted {
            problems.append(.repeated(include: name))
        }
    }

    private mutating func count() -> Bool {
        lookups += 1
        if lookups > Self.lookupLimit { problems.append(.tooManyLookups) }
        return lookups <= Self.lookupLimit
    }

    /// Notes a name that leads nowhere, and returns how many records it has. A receiver asks for
    /// one IP version, the sender's, so a name with either kind of address counts as found.
    @discardableResult
    private mutating func look(_ name: String, _ types: [RecordType], ask: Ask) async -> Int {
        // A macro stands for the sender's address, which only a receiver has.
        guard !name.contains("%") else { return 0 }
        var found = 0
        for type in types where found == 0 {
            let answer = await ask(name, type)
            guard answer != .failed else {
                problems.append(.unanswered(name: name))
                return 0
            }
            found = answer.records.count { $0.type == type }
        }
        if found == 0 { voids.append(name) }
        return found
    }

    private mutating func follow(_ name: String, seen: Set<String>, redirect: Bool, ask: Ask) async {
        guard !name.contains("%") else { return }
        guard !seen.contains(name) else { return problems.append(.broken(include: name)) }
        let answer = await ask(name, .txt)
        guard answer != .failed else { return problems.append(.unanswered(name: name)) }
        let records = answer.texts.filter(Self.isRecord)
        guard records.count == 1 else { return problems.append(.broken(include: name)) }
        // An include's own `all` decides nothing for the domain; a redirect's does.
        let mine = rest
        await walk(records[0], of: name, seen: seen.union([name]), top: redirect, own: false, ask: ask)
        if !redirect { rest = mine }
    }
}
