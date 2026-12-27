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

/// Where a domain's registration and its own NS records name different servers. It is the one
/// thing about name servers the app warns of: one that is silent may only be out of this
/// network's reach, and the others cover for it (ADR 0038).
public struct RegistryMismatch: Equatable, Sendable {
    public let onlyRegistry: [String]
    public let onlyDomain: [String]

    /// Nil where they agree, or where either side is unknown.
    public init?(registry: [String], domain: [String]) {
        let a = Set(registry.map(hostName)), b = Set(domain.map(hostName))
        guard !a.isEmpty, !b.isEmpty, a != b else { return nil }
        onlyRegistry = a.subtracting(b).sorted()
        onlyDomain = b.subtracting(a).sorted()
    }
}

/// How a name leads to addresses.
public struct Forward: Equatable, Sendable {
    /// The aliases followed, the name asked first; one entry when it isn't an alias.
    public let chain: [String]
    public let addresses: [String]
    /// Seconds until the first of these records has to be asked for again.
    public let ttl: UInt32?

    /// More than resolvers follow, which is around sixteen.
    private static let longest = 32

    public init(_ name: String, _ records: [Record]) {
        var chain = [hostName(name)]
        while let next = records.lazy.compactMap({ r -> String? in
            if r.type == .cname, r.name == chain.last, case .host(let h) = r.value { h } else { nil }
        }).first, !chain.contains(next), chain.count < Self.longest { chain.append(next) }
        self.chain = chain
        var seen = Set<String>()
        addresses = records.compactMap { if case .address(let a) = $0.value, seen.insert(a).inserted { a } else { nil } }
        ttl = records.map(\.ttl).min()
    }
}
