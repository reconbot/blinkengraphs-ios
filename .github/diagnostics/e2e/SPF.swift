/// Which servers may send mail as a domain (RFC 7208).
public struct SPF: Equatable, Sendable {
    public enum Rest: Equatable, Sendable { case fail, softFail, neutral, pass }

    public enum Problem: Equatable, Sendable {
        /// Receivers then treat the domain as having a broken record (section 4.5).
        case severalRecords
        /// Section 4.6.4: past ten, receivers stop and return an error.
        case tooManyLookups
        case broken(include: String)
        case unanswered(name: String)
    }

    public static let lookupLimit = 10

    public internal(set) var record: String?
    /// The domains it includes, in order, at the top level only: these are the services in use.
    public internal(set) var includes: [String] = []
    /// Terms that make the receiver ask DNS, its includes' own counted.
    public internal(set) var lookups = 0
    /// What becomes of every other sender; nil when the record doesn't say, which means neutral.
    public internal(set) var rest: Rest?
    public internal(set) var problems: [Problem] = []

    /// Nil when the question itself went unanswered.
    public static func read(_ domain: String, ask: Ask) async -> SPF? {
        var spf = SPF()
        let answer = await ask(domain, .txt)
        guard answer != .failed else { return nil }
        let records = answer.texts.filter(isRecord)
        if records.count > 1 { spf.problems.append(.severalRecords) }
        guard let record = records.first else { return spf }
        spf.record = record
        if records.count == 1 { await spf.walk(record, seen: [hostName(domain)], top: true, ask: ask) }
        return spf
    }

    private static func isRecord(_ text: String) -> Bool {
        let text = text.lowercased()
        return text == "v=spf1" || text.hasPrefix("v=spf1 ")
    }

    private mutating func walk(_ record: String, seen: Set<String>, top: Bool, ask: Ask) async {
        let terms = record.split(separator: " ").dropFirst().map { $0.lowercased() }
        let hasAll = terms.contains { Self.mechanism($0).name == "all" }
        for term in terms {
            let (sign, name, argument) = Self.mechanism(term)
            switch name {
            case "all":
                if top || rest == nil { rest = sign }
                // Nothing after it is ever read.
                return
            case "a", "mx", "ptr", "exists":
                guard count() else { return }
            case "include":
                guard count() else { return }
                if top { includes.append(argument) }
                await follow(argument, seen: seen, redirect: false, ask: ask)
            // Read only where the record has no `all` (section 6.1).
            case "redirect" where !hasAll:
                guard count() else { return }
                await follow(argument, seen: seen, redirect: true, ask: ask)
            default: break
            }
            if problems.contains(.tooManyLookups) { return }
        }
    }

    private mutating func count() -> Bool {
        lookups += 1
        if lookups > Self.lookupLimit { problems.append(.tooManyLookups) }
        return lookups <= Self.lookupLimit
    }

    private mutating func follow(_ name: String, seen: Set<String>, redirect: Bool, ask: Ask) async {
        // A macro stands for the sender's address, which only a receiver has.
        guard !name.contains("%") else { return }
        guard !name.isEmpty, !seen.contains(name) else { return problems.append(.broken(include: name)) }
        let answer = await ask(name, .txt)
        guard answer != .failed else { return problems.append(.unanswered(name: name)) }
        let records = answer.texts.filter(Self.isRecord)
        guard records.count == 1 else { return problems.append(.broken(include: name)) }
        // An include's own `all` decides nothing for the domain; a redirect's does.
        let mine = rest
        await walk(records[0], seen: seen.union([name]), top: redirect, ask: ask)
        if !redirect { rest = mine }
    }

    private static func mechanism(_ term: String) -> (sign: Rest, name: String, argument: String) {
        let signs: [Character: Rest] = ["+": .pass, "-": .fail, "~": .softFail, "?": .neutral]
        let sign = term.first.flatMap { signs[$0] }
        let body = sign == nil ? Substring(term) : term.dropFirst()
        let end = body.firstIndex { ":=/".contains($0) } ?? body.endIndex
        let argument = end == body.endIndex || body[end] == "/" ? "" : hostName(String(body[body.index(after: end)...]))
        return (sign ?? .pass, String(body[..<end]), argument)
    }
}
