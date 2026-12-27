/// A question's outcome. Silence is kept apart from "there is none": a bad network must not read
/// as a domain without SPF.
public enum DNSAnswer: Equatable, Sendable {
    case records([Record])
    case none
    case failed

    public var records: [Record] { if case .records(let r) = self { r } else { [] } }

    public var texts: [String] {
        records.compactMap { if case .text(let t) = $0.value { t } else { nil } }
    }
}

/// Asks the system's resolver. The app passes dnssd; the tests pass a table.
public typealias Ask = @Sendable (_ name: String, _ type: RecordType) async -> DNSAnswer
