/// `tag=value; tag=value`, as DMARC and DKIM records are written (RFC 6376 section 3.2).
func tags(_ record: String) -> [(name: String, value: String)] {
    record.split(separator: ";").compactMap { part in
        let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2 else { return nil }
        return (trim(pair[0]).lowercased(), trim(pair[1]))
    }
}

func trim(_ s: Substring) -> String {
    var s = s
    while s.first?.isWhitespace == true { s.removeFirst() }
    while s.last?.isWhitespace == true { s.removeLast() }
    return String(s)
}

/// The first of them, which says what kind of record it is, without reading the rest.
func firstTag(_ record: String) -> (name: String, value: String)? { tags(String(record.prefix { $0 != ";" })).first }

/// What a domain asks receivers to do with mail that fails SPF and DKIM (RFC 9989, which replaced
/// RFC 7489 in May 2026).
public struct DMARC: Equatable, Sendable {
    public enum Policy: String, Sendable { case none, quarantine, reject }

    public let record: String
    /// Where the record was found: the domain, or one above it.
    public let from: String
    /// What applies to the domain asked about.
    public let policy: Policy
    /// `t=y`: the domain asks receivers not to enforce the policy fully yet.
    public let testing: Bool
    /// Somebody gets the reports.
    public let reports: Bool

    public enum Reading: Equatable, Sendable {
        case found(DMARC)
        case missing
        /// Two records at one name are all discarded (section 4.10).
        case several(at: String)
        case unanswered
    }

    public static func read(_ domain: String, ask: Ask) async -> Reading {
        let domain = hostName(domain)
        var found: [(name: String, record: String, psd: String?)] = []
        var several: String?
        for name in treeWalk(domain) {
            let answer = await ask("_dmarc.\(name)", .txt)
            // A record nearer the domain could be the one that failed to answer.
            guard answer != .failed else { return .unanswered }
            let records = answer.texts.filter { let t = firstTag($0); return t?.name == "v" && t?.value == "DMARC1" }
            if records.count > 1 { several = several ?? name }
            guard records.count == 1 else { continue }
            if name == domain { return .found(DMARC(records[0], from: name, inherited: false)) }
            let psd = tags(records[0]).first { $0.name == "psd" }?.value.lowercased()
            found.append((name, records[0], psd))
            if psd == "y" || psd == "n" { break }
        }
        // The Organizational Domain's record, else its public suffix's (sections 4.10.1, 4.10.2).
        guard let last = found.last else { return several.map { .several(at: $0) } ?? .missing }
        var chosen = last
        if last.psd == "y", let below = found.dropLast().last, below.name.split(separator: ".").count == last.name.split(separator: ".").count + 1 {
            chosen = below
        }
        return .found(DMARC(chosen.record, from: chosen.name, inherited: true))
    }

    /// The names asked, longest first: at most eight (section 4.10).
    static func treeWalk(_ domain: String) -> [String] {
        let labels = domain.split(separator: ".")
        let above = labels.count > 8 ? labels.suffix(7) : labels.dropFirst()
        return [domain] + above.indices.map { above[$0...].joined(separator: ".") }
    }

    private init(_ record: String, from: String, inherited: Bool) {
        let tags = tags(record)
        func policy(_ name: String) -> Policy? { tags.first { $0.name == name }.flatMap { Policy(rawValue: $0.value.lowercased()) } }
        self.record = record
        self.from = from
        // Without a valid `p` it counts as `none` (section 4.7).
        self.policy = (inherited ? policy("sp") : nil) ?? policy("p") ?? .none
        testing = tags.first { $0.name == "t" }?.value.lowercased() == "y"
        reports = tags.contains { $0.name == "rua" && !$0.value.isEmpty }
    }
}
