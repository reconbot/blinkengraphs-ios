/// Where a domain's mail goes.
public enum MailRoute: Equatable, Sendable {
    /// Most preferred first.
    case servers([Server])
    /// `MX 0 .` (RFC 7505): the domain takes no mail, on purpose.
    case refused
    /// No MX, so mail goes to the domain's own address (RFC 5321 section 5.1).
    case itself
    case unanswered

    public struct Server: Equatable, Sendable {
        public let host: String
        public let preference: UInt16
        public init(host: String, preference: UInt16) { self.host = host; self.preference = preference }
    }

    public static func read(_ domain: String, ask: Ask) async -> MailRoute {
        let answer = await ask(domain, .mx)
        guard answer != .failed else { return .unanswered }
        let servers = answer.records.compactMap { r -> Server? in
            if case .mail(let preference, let host) = r.value { Server(host: host, preference: preference) } else { nil }
        }
        if servers.isEmpty { return .itself }
        let real = servers.filter { !$0.host.isEmpty }
        return real.isEmpty ? .refused : .servers(Array(real.sorted { ($0.preference, $0.host) < ($1.preference, $1.host) }.prefix(mostServers)))
    }
}

/// What one mail server did on port 25.
public enum MailServerReading: Equatable, Sendable {
    case greeted(ms: Double, encrypts: Bool)
    /// It answered, but not as a mail server that would take mail from this address.
    case turnedAway(ms: Double)
    case refused
    case silent
    case noAddress
}

public enum MailReach: Equatable, Sendable {
    case allAnswer
    case some(down: Int)
    /// Nothing answered, and neither did a mail server known to be up: many networks block port 25.
    case networkBlocks
    case noneAnswer

    /// `control` is whether a mail server known to be up answered; it is asked only when none did.
    public static func judge(_ readings: [MailServerReading], control: Bool) -> MailReach {
        let up = readings.filter { switch $0 { case .greeted, .turnedAway: true; default: false } }.count
        if up == readings.count { return .allAnswer }
        if up > 0 { return .some(down: readings.count - up) }
        // A missing address is the domain's own fault, whatever the network does.
        if readings.allSatisfy({ $0 == .noAddress }) { return .noneAnswer }
        return control ? .noneAnswer : .networkBlocks
    }
}

/// A reply as SMTP frames it (RFC 5321 section 4.2.1): `250-more` lines, then `250 last`.
public struct SMTPReply: Equatable, Sendable {
    public let code: Int
    public let lines: [String]

    /// Nil until the whole reply is in.
    public init?(_ text: String) {
        var lines: [String] = []
        // Swift reads CRLF as one character, so a lone LF is accepted too.
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).dropLast() {
            guard let code = Int(line.prefix(3)), (100...999).contains(code) else { return nil }
            lines.append(String(line.dropFirst(4)))
            if line.dropFirst(3).first != "-" {
                self.code = code
                self.lines = lines
                return
            }
        }
        return nil
    }

    /// In the reply to EHLO (RFC 3207).
    public var offersSTARTTLS: Bool { lines.dropFirst().contains { $0.uppercased().hasPrefix("STARTTLS") } }
}
