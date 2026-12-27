/// Where a domain's people hand in the mail they send. It is tested over TLS, on ports networks
/// leave open. It is seldom the MX, which takes other servers' mail and only on port 25: an MX
/// record can't name a port (RFC 8314 section 7.3).
public struct SendingServer: Hashable, Sendable {
    public enum Security: Hashable, Sendable {
        /// TLS from the first byte: `submissions`, port 465.
        case tls
        /// TLS after a STARTTLS command: `submission`, port 587.
        case startTLS
    }

    /// How sure the app is that this is the server.
    public enum Source: Hashable, Sendable { case published, provider, guess }

    public let host: String
    public let port: UInt16
    public let security: Security
    public let source: Source

    public init(host: String, port: UInt16, security: Security, source: Source) {
        self.host = host; self.port = port; self.security = security; self.source = source
    }

    /// Of each kind; all are tried at once.
    private static let mostPublished = 8

    /// What Microsoft and Google tell their customers to use, by the end of the MX name.
    /// Microsoft doesn't support 465: https://learn.microsoft.com/en-us/exchange/mail-flow-best-practices/how-to-set-up-a-multifunction-device-or-application-to-send-email-using-microsoft-365-or-office-365
    private static let providers: [(mx: [String], host: String, tls: Bool)] = [
        ([".mail.protection.outlook.com", ".mx.microsoft"], "smtp.office365.com", false),
        ([".google.com", ".googlemail.com"], "smtp.gmail.com", true),
    ]

    /// The servers to try, best first; the first that answers is the one shown. Empty only where
    /// the domain says it offers none.
    public static func candidates(_ domain: String, route: MailRoute, ask: Ask) async -> [SendingServer] {
        var out: [SendingServer] = [], declined = false
        // RFC 8314 section 5.1 and RFC 6186, implicit TLS preferred.
        for (service, security) in [("_submissions._tcp", Security.tls), ("_submission._tcp", .startTLS)] {
            let found = await ask("\(service).\(domain)", .srv).records.compactMap { r -> (UInt16, SendingServer)? in
                guard case .service(let priority, let port, let host) = r.value else { return nil }
                return (priority, SendingServer(host: host, port: port, security: security, source: .published))
            }
            // A target of "." means the service isn't offered (RFC 2782).
            if !found.isEmpty, found.allSatisfy({ $0.1.host.isEmpty }) { declined = true }
            out += found.filter { !$0.1.host.isEmpty && $0.1.port > 0 }.sorted { ($0.0, $0.1.host) < ($1.0, $1.1.host) }.prefix(mostPublished).map(\.1)
        }
        if !out.isEmpty || declined { return out }

        var servers: [String] = []
        if case .servers(let s) = route { servers = s.map(\.host) }
        for p in providers where servers.contains(where: { mx in p.mx.contains { mx.hasSuffix($0) } }) {
            return pair(p.host, tls: p.tls, .provider)
        }
        return (["smtp.\(domain)", "mail.\(domain)"] + servers.prefix(1)).flatMap { pair($0, tls: true, .guess) }
    }

    private static func pair(_ host: String, tls: Bool, _ source: Source) -> [SendingServer] {
        (tls ? [SendingServer(host: host, port: 465, security: .tls, source: source)] : [])
            + [SendingServer(host: host, port: 587, security: .startTLS, source: source)]
    }
}

/// What came of trying to send through one.
public enum SendingReading: Equatable, Sendable {
    case secure(SendingServer, ms: Double)
    /// It answers, but its certificate isn't one this device trusts for that name.
    case badCertificate(SendingServer)
    /// It answers on 587 without offering TLS, so a password would travel in the clear.
    case noTLS(SendingServer)
    case silent(SendingServer)
    /// Only guesses were left, and none answered: that is no fault of the domain's.
    case notFound
    /// The domain says it offers none.
    case none

    /// Tries `candidates` together, since silent ones each take their whole timeout. The best that
    /// works is the one reported; else the best that answered at all, since silence elsewhere says less.
    public static func first(of candidates: [SendingServer], try attempt: @escaping @Sendable (SendingServer) async -> SendingReading) async -> SendingReading {
        guard let first = candidates.first else { return .none }
        let readings = await withTaskGroup(of: (Int, SendingReading).self) { group in
            for (i, server) in candidates.enumerated() { group.addTask { (i, await attempt(server)) } }
            var out = [SendingReading](repeating: .none, count: candidates.count)
            for await (i, reading) in group { out[i] = reading }
            return out
        }
        var answered: SendingReading?
        for (server, reading) in zip(candidates, readings) {
            switch reading {
            case .secure: return reading
            // Any host may answer a guessed name, so only a known server is blamed.
            case .badCertificate, .noTLS: if server.source != .guess { answered = answered ?? reading }
            case .silent, .notFound, .none: break
            }
        }
        return answered ?? (first.source == .guess ? .notFound : .silent(first))
    }
}
