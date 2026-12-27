/// A domain's demand that mail to it be encrypted (MTA-STS, RFC 8461).
public struct MTASTS: Equatable, Sendable {
    public enum Mode: String, Sendable { case enforce, testing, none }

    public let mode: Mode
    /// Mail server names, `*.` standing for one label.
    public let servers: [String]
    /// The domain's mail servers the policy leaves out. Senders that enforce it skip them.
    public let missing: [String]

    public enum Reading: Equatable, Sendable {
        case found(MTASTS)
        case none
        /// The DNS record breaks section 3.1, or there are two; senders act as if there were none.
        case badRecord
        /// The record is there, but its policy can't be used.
        case noPolicy(Failure)
        case unanswered
    }

    public enum Failure: Equatable, Sendable {
        case unreachable, badCertificate
        /// Redirects aren't followed (section 3.3), so they land here too.
        case status(Int)
        case invalid
    }

    /// What came of fetching the policy file.
    public enum File: Equatable, Sendable { case text(String), failed(Failure) }

    /// Where the policy of a domain is, always.
    public static func url(_ domain: String) -> String { "https://mta-sts.\(domain)/.well-known/mta-sts.txt" }

    /// `mail`: the domain's mail servers.
    public static func read(_ domain: String, mail: [String], ask: Ask, fetch: @Sendable (String) async -> File) async -> Reading {
        let answer = await ask("_mta-sts.\(domain)", .txt)
        guard answer != .failed else { return .unanswered }
        // Others are discarded; if one record isn't left, there is no policy (section 3.1).
        let records = answer.texts.filter { $0.hasPrefix("v=STSv1") }
        guard !records.isEmpty else { return .none }
        guard records.count == 1, isRecord(records[0]) else { return .badRecord }
        switch await fetch(url(domain)) {
        case .failed(let failure): return .noPolicy(failure)
        case .text(let text): return MTASTS(text, mail: mail).map(Reading.found) ?? .noPolicy(.invalid)
        }
    }

    private static func isRecord(_ record: String) -> Bool {
        let tags = tags(record)
        guard tags.first?.name == "v", tags.first?.value == "STSv1", let id = tags.first(where: { $0.name == "id" })?.value else { return false }
        return (1...32).contains(id.count) && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// The policy file (section 3.2); nil when senders would reject it.
    init?(_ text: String, mail: [String]) {
        var fields: [String: String] = [:], servers: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = String(line[..<colon]), value = trim(line[line.index(after: colon)...])
            // Of a repeated field only the first counts, except `mx`.
            if name == "mx" { servers.append(hostName(value)) } else if fields[name] == nil { fields[name] = value }
        }
        guard fields["version"] == "STSv1", let mode = fields["mode"].flatMap(Mode.init), let age = fields["max_age"].flatMap(Int.init),
              (0...31_557_600).contains(age), mode == .none || !servers.isEmpty else { return nil }
        self.mode = mode
        self.servers = servers
        missing = mode == .none ? [] : mail.map(hostName).filter { host in !servers.contains { Self.matches($0, host) } }
    }

    /// Section 4.1: a wildcard stands for the whole leftmost label and nothing more.
    static func matches(_ pattern: String, _ host: String) -> Bool {
        guard pattern.hasPrefix("*.") else { return pattern == host }
        return host.split(separator: ".", maxSplits: 1).dropFirst().first.map { $0 == pattern.dropFirst(2) } ?? false
    }
}

/// Where senders report encryption that failed (TLS-RPT, RFC 8460).
public enum TLSReports: Equatable, Sendable {
    case found(to: [String])
    case none
    /// The record names nowhere to report to, or there are two, which count as none (section 3).
    case badRecord
    case unanswered

    public static func read(_ domain: String, ask: Ask) async -> TLSReports {
        let answer = await ask("_smtp._tls.\(domain)", .txt)
        guard answer != .failed else { return .unanswered }
        let records = answer.texts.filter { $0.hasPrefix("v=TLSRPTv1") }
        guard !records.isEmpty else { return .none }
        let to = tags(records[0]).first { $0.name == "rua" }?.value.split(separator: ",").map(trim)
            .filter { $0.lowercased().hasPrefix("mailto:") || $0.lowercased().hasPrefix("https:") } ?? []
        return records.count == 1 && !to.isEmpty ? .found(to: to) : .badRecord
    }
}
