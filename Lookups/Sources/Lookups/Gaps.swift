/// An answer that may be missing some of itself.
public protocol Gapped {
    /// How many of the questions behind it went unanswered. A server whose silence is the finding isn't one.
    var gaps: Int { get }
}

extension Array: Gapped where Element: Gapped {
    public var gaps: Int { reduce(0) { $0 + $1.gaps } }
}

extension DNSAnswer: Gapped { public var gaps: Int { self == .failed ? 1 : 0 } }
extension Zone.Found: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension RegistrationReading: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension OwnerReading: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension CertificateReading: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension PageReading: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension DNSSEC: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension NameServerReading: Gapped { public var gaps: Int { outcome == .silent ? 1 : 0 } }
extension Spread: Gapped { public var gaps: Int { outcome == .unanswered ? 1 : 0 } }
extension ServiceRecord.Reading: Gapped { public var gaps: Int { unanswered } }
extension Liveness.Answer: Gapped { public var gaps: Int { state == .unanswered ? 1 : 0 } }
extension MailRoute: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension DMARC.Reading: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension TLSReports: Gapped { public var gaps: Int { self == .unanswered ? 1 : 0 } }
extension MTASTS.Reading: Gapped { public var gaps: Int { self == .unanswered || self == .noPolicy(.unreachable) ? 1 : 0 } }
extension SPF: Gapped { public var gaps: Int { problems.count(where: \.isUnanswered) } }

extension SPFSenders: Gapped {
    public var gaps: Int {
        sources.reduce(0) { sum, source in
            switch source.outcome {
            case .unanswered: sum + 1
            case .read(let senders): sum + senders.count { if case .unanswered = $0.who { true } else { false } }
            case .unusable, .notAsked: sum
            }
        }
    }
}

extension BIMI.Reading: Gapped {
    public var gaps: Int {
        switch self {
        case .unanswered: 1
        case .found(let b): (b.logo == .failed(.unreachable) ? 1 : 0) + (b.evidence == .failed(.unreachable) ? 1 : 0)
        case .none, .declined, .several, .badRecord: 0
        }
    }
}
