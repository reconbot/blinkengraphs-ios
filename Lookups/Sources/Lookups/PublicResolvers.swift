/// A resolver anybody can use, asked what the rest of the internet sees.
public struct PublicResolver: Equatable, Sendable {
    public let name: String
    public let address: String

    public static let all = [PublicResolver(name: "Cloudflare", address: "1.1.1.1"), PublicResolver(name: "Google", address: "8.8.8.8")]
}

/// Sends one query to a server, over TCP so that nothing is cut; nil when no whole reply came.
public typealias Exchange = @Sendable (_ server: String, _ question: Question) async -> DNSReply?

public struct Question: Equatable, Sendable {
    public let name: String
    public let type: RecordType
    /// For a resolver, which finds the answer; a zone's own server is to answer for itself.
    public let recursive: Bool
    /// Answer even what fails DNSSEC (RFC 4035 section 3.2.2).
    public let unchecked: Bool

    public init(_ name: String, _ type: RecordType, recursive: Bool = false, unchecked: Bool = false) {
        self.name = name; self.type = type; self.recursive = recursive; self.unchecked = unchecked
    }
}

/// Whether a public resolver gives what a domain's own name servers do. After a change it won't
/// until its copy expires. Some domains answer each place differently on purpose, so a difference
/// isn't a fault.
public struct Spread: Equatable, Sendable {
    public struct Difference: Equatable, Sendable {
        public let type: RecordType
        public let resolver: [String]
        public let servers: [String]
        /// Seconds the resolver may keep its copy; nil when it has none.
        public let ttl: UInt32?

        public init(type: RecordType, resolver: [String], servers: [String], ttl: UInt32?) {
            self.type = type; self.resolver = resolver; self.servers = servers; self.ttl = ttl
        }

        /// Only the values one side has and the other lacks: a site can have dozens in common.
        public var told: String {
            let extra = Set(resolver).subtracting(servers).sorted(), missing = Set(servers).subtracting(resolver).sorted()
            let says = if resolver.isEmpty { "says nothing, the name servers say \(missing.listed(2))" }
            else if servers.isEmpty { "says \(extra.listed(2)), the name servers say nothing" }
            else if missing.isEmpty { "also says \(extra.listed(2))" }
            else if extra.isEmpty { "leaves out \(missing.listed(2))" }
            else { "says \(extra.listed(2)), the name servers say \(missing.listed(2))" }
            return "\("\(type)".uppercased()): \(says)" + (ttl.map { ". It may keep that for \($0) s" } ?? "")
        }
    }

    /// `pool` is `same` but for A or AAAA sets that are each a few addresses of one large pool.
    public enum Outcome: Equatable, Sendable { case same, pool, different([Difference]), unanswered }

    public let resolver: PublicResolver
    public let outcome: Outcome

    public init(resolver: PublicResolver, outcome: Outcome) { self.resolver = resolver; self.outcome = outcome }

    static let types: [RecordType] = [.a, .aaaa, .mx, .txt]

    /// Nil when none of `servers`, the zone's own, answers.
    public static func read(_ name: String, servers: [String], exchange: Exchange) async -> [Spread]? {
        var truth: [RecordType: DNSReply] = [:]
        for type in types {
            for server in servers.prefix(2) {
                guard let reply = await exchange(server, Question(name, type)), reply.authoritative, reply.isAnswer else { continue }
                truth[type] = reply
                break
            }
        }
        guard !truth.isEmpty else { return nil }
        var out: [Spread] = []
        for resolver in PublicResolver.all {
            var differences: [Difference] = [], heard = false, pool = false
            for type in types {
                guard let own = truth[type], let reply = await exchange(resolver.address, Question(name, type, recursive: true)), reply.isAnswer else { continue }
                heard = true
                guard let d = difference(name, type, servers: own, resolver: reply) else { continue }
                if isPool(d) { pool = true } else { differences.append(d) }
            }
            // An alias is answered with for every type, so it would be told of four times.
            var told: [[String]] = []
            differences = differences.filter { d in
                guard !told.contains(d.resolver + d.servers) else { return false }
                told.append(d.resolver + d.servers)
                return true
            }
            out.append(Spread(resolver: resolver, outcome: !heard ? .unanswered : !differences.isEmpty ? .different(differences) : pool ? .pool : .same))
        }
        return out
    }

    /// A large network gives each question a few of a site's addresses, all in the same networks: a /24 or
    /// a /48, about the smallest the internet routes.
    static func isPool(_ d: Difference) -> Bool {
        guard d.type == .a || d.type == .aaaa, d.resolver.count > 1, d.servers.count > 1 else { return false }
        func networks(_ addresses: [String]) -> Set<[UInt8]?> { Set(addresses.map { addressBytes($0).map { Array($0.prefix($0.count == 4 ? 3 : 6)) } }) }
        let theirs = networks(d.resolver)
        return !theirs.contains(nil) && theirs == networks(d.servers)
    }

    /// Only of records at the name itself: where an alias leads is another zone's to say.
    static func difference(_ name: String, _ type: RecordType, servers: DNSReply, resolver: DNSReply) -> Difference? {
        func own(_ reply: DNSReply) -> [Record] { reply.answers.filter { $0.name == hostName(name) } }
        let ours = own(servers), theirs = own(resolver)
        guard Set(ours.map(\.value)) != Set(theirs.map(\.value)) else { return nil }
        return Difference(type: type, resolver: theirs.map(\.value.shown), servers: ours.map(\.value.shown), ttl: theirs.map(\.ttl).min())
    }
}

/// Whether a domain's answers are signed, and whether the signatures hold, as judged by a resolver
/// that checks them (RFC 4035).
public enum DNSSEC: Equatable, Sendable {
    case signed
    case unsigned
    /// It has keys, but the zone above doesn't vouch for them, so nobody checks.
    case incomplete
    /// Resolvers that check refuse to answer for it.
    case broken
    case unanswered

    public static func read(_ zone: String, exchange: Exchange) async -> DNSSEC {
        for resolver in PublicResolver.all {
            guard let reply = await exchange(resolver.address, Question(zone, .soa, recursive: true)) else { continue }
            if reply.code == serverFailure {
                // It answers once told not to check, so the check is what failed.
                guard let unchecked = await exchange(resolver.address, Question(zone, .soa, recursive: true, unchecked: true)) else { continue }
                if unchecked.code == 0 { return .broken }
                continue
            }
            guard reply.code == 0 else { continue }
            if reply.authentic { return .signed }
            guard let keys = await exchange(resolver.address, Question(zone, .dnskey, recursive: true)), keys.code == 0 else { return .unsigned }
            return keys.answers.contains { $0.type == .dnskey } ? .incomplete : .unsigned
        }
        return .unanswered
    }

    private static let serverFailure: UInt8 = 2
}

extension DNSReply {
    /// It says what there is, or that there is nothing (RFC 2308).
    var isAnswer: Bool { !truncated && (code == 0 || code == 3) }
}
