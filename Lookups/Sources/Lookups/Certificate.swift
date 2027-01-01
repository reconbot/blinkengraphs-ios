import Foundation

/// The certificate a web server shows, and whether a browser would accept it.
public struct Certificate: Equatable, Sendable {
    public enum Fault: Equatable, Sendable {
        case expired
        case notYetValid
        /// Nobody the phone trusts vouches for it, as with one a router or NAS signs itself.
        case untrusted
        case wrongName
    }

    /// Whom it is for, in its own words: usually one of its names.
    public let subject: String
    /// Who signed it; nil when the server sent no more than its own certificate.
    public let issuer: String?
    /// The host names it is for, as whoever made it wrote them.
    public let names: [String]
    public let starts: Date
    public let expires: Date
    public let fault: Fault?

    /// Read from a certificate's encoding, since iOS has no public API for them.
    public static func names(_ der: Data) -> [String] { DER(der)?.certificateFields.map(DER.hostNames) ?? [] }

    /// `trusted`: the chain holds; `named`: it holds for this host too.
    public init(subject: String, issuer: String?, names: [String] = [], starts: Date, expires: Date, trusted: Bool, named: Bool, now: Date) {
        self.names = names
        self.subject = subject.tidy; self.issuer = issuer?.tidy; self.starts = starts; self.expires = expires
        fault = now > expires ? .expired : now < starts ? .notYetValid : !trusted ? .untrusted : !named ? .wrongName : nil
    }

    /// Time left when a renewal is overdue: two weeks, or less for one that never lasts long.
    /// They are renewed with about a third of their life left, and lives run from six days to 200.
    public func endsSoon(_ now: Date) -> Bool {
        fault == nil && expires.timeIntervalSince(now) < min(14 * 86400, expires.timeIntervalSince(starts) * 0.15)
    }
}

public enum CertificateReading: Equatable, Sendable {
    case found(Certificate, ms: Double)
    /// Nothing there speaks TLS on the port.
    case none
    case unanswered
}
