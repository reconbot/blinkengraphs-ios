/// What one of a domain's name servers said when asked directly for the zone's SOA record.
public struct NameServerReading: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case answered(ms: Double, serial: UInt32)
        /// It answers, but doesn't speak for this domain.
        case lame(ms: Double)
        case silent
        case noAddress
    }

    public let host: String
    public let outcome: Outcome
    public init(host: String, outcome: Outcome) { self.host = host; self.outcome = outcome }

    /// Of a reply to an SOA question about `zone`.
    public static func outcome(_ reply: DNSReply, zone: String, ms: Double) -> Outcome {
        for r in reply.answers where r.name == hostName(zone) {
            if reply.authoritative, reply.code == 0, case .authority(_, let serial) = r.value { return .answered(ms: ms, serial: serial) }
        }
        return .lame(ms: ms)
    }
}

public enum NameServerProblem: Equatable, Sendable {
    case noneAnswer
    case silent([String])
    case lame([String])
    /// The registry sends the world to servers the domain doesn't list, or misses ones it does.
    case registryDiffers(onlyRegistry: [String], onlyDomain: [String])
    /// Copies of the zone differ. It passes on its own in minutes after an edit, so it is only a note.
    case versionsDiffer

    /// Worst first. `registry` is nil where the registration didn't say.
    public static func find(_ readings: [NameServerReading], registry: [String]?) -> [NameServerProblem] {
        var out: [NameServerProblem] = []
        let silent = readings.filter { $0.outcome == .silent || $0.outcome == .noAddress }.map(\.host)
        let lame = readings.filter { if case .lame = $0.outcome { true } else { false } }.map(\.host)
        let serials = Set(readings.compactMap { if case .answered(_, let s) = $0.outcome { s } else { nil } })
        if !readings.isEmpty, serials.isEmpty, lame.isEmpty { return [.noneAnswer] }
        if !silent.isEmpty { out.append(.silent(silent)) }
        if !lame.isEmpty { out.append(.lame(lame)) }
        if let registry, !registry.isEmpty {
            let a = Set(registry.map(hostName)), b = Set(readings.map { hostName($0.host) })
            if a != b { out.append(.registryDiffers(onlyRegistry: a.subtracting(b).sorted(), onlyDomain: b.subtracting(a).sorted())) }
        }
        if serials.count > 1 { out.append(.versionsDiffer) }
        return out
    }
}

/// How a name leads to addresses.
public struct Forward: Equatable, Sendable {
    /// The aliases followed, the name asked first; one entry when it isn't an alias.
    public let chain: [String]
    public let addresses: [String]
    /// Seconds until the first of these records has to be asked for again.
    public let ttl: UInt32?

    public init(_ name: String, _ records: [Record]) {
        var chain = [hostName(name)]
        while let next = records.lazy.compactMap({ r -> String? in
            if r.type == .cname, r.name == chain.last, case .host(let h) = r.value { h } else { nil }
        }).first, !chain.contains(next) { chain.append(next) }
        self.chain = chain
        var seen = Set<String>()
        addresses = records.compactMap { if case .address(let a) = $0.value, seen.insert(a).inserted { a } else { nil } }
        ttl = records.map(\.ttl).min()
    }
}
