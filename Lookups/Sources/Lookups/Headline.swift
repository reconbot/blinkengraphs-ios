import Foundation

/// The one line a view of lookups opens with: the worst thing found, in plain words.
public struct Headline: Equatable, Sendable {
    public enum Level: Int, Sendable { case fine, unknown, warn, bad }
    public let level: Level
    public let title: String
    public let note: String

    init(_ level: Level, _ title: String, _ note: String) { self.level = level; self.title = title; self.note = note }
}

/// What came of asking who registered a domain.
public enum RegistrationReading: Equatable, Sendable {
    case found(Registration)
    /// The registry has no RDAP server on IANA's list. Whois, its predecessor, isn't asked (ADR 0038).
    case noRDAP
    case missing
    case unanswered
}

extension Headline {
    /// Days before a registration ends when it starts to matter: ICANN has registrars remind the
    /// owner about a month before.
    public static let expirySoon = 30

    public static func domain(_ zone: String, registration: RegistrationReading, servers: [NameServerReading], now: Date) -> Headline {
        var registry: [String]?
        if case .found(let r) = registration {
            registry = r.nameServers
            if let expires = r.expires {
                let days = daysLeft(expires, now)
                if days < 0 { return Headline(.bad, "The registration has expired", "\(zone) ran out \(count(-days, "day")) ago") }
                if days <= expirySoon {
                    return Headline(.warn, days == 0 ? "The registration ends today" : "The registration ends in \(count(days, "day"))", zone)
                }
            }
        }
        switch NameServerProblem.find(servers, registry: registry).first {
        // The system's resolver found them, so somebody can reach them.
        case .noneAnswer:
            return Headline(.unknown, "Name servers couldn't be tested", "None answered this device directly. Some networks block that.")
        case .silent(let hosts):
            return Headline(.warn, hosts.count == 1 ? "One name server isn't answering" : "\(hosts.count) name servers aren't answering", hosts.joined(separator: ", "))
        case .lame(let hosts):
            return Headline(.warn, hosts.count == 1 ? "One name server doesn't know this domain" : "\(hosts.count) name servers don't know this domain",
                            hosts.joined(separator: ", "))
        case .registryDiffers:
            return Headline(.warn, "The registry lists other name servers", "\(zone) and its registry disagree on who answers for it")
        case .versionsDiffer:
            return Headline(.fine, "The domain is working", "Its name servers hold different versions, which is normal just after a change")
        case nil:
            if servers.isEmpty { return Headline(.unknown, "Name servers couldn't be found", zone) }
            return Headline(.fine, "The domain is working", "All \(count(servers.count, "name server")) of \(zone) answered")
        }
    }

    public static func email(_ domain: String, route: MailRoute, reach: MailReach?, sending: SendingReading, spf: SPF?, dmarc: DMARC.Reading) -> Headline {
        if route == .unanswered { return Headline(.unknown, "Email couldn't be checked", "The lookup for \(domain) went unanswered") }
        if reach == .noneAnswer {
            return route == .itself
                ? Headline(.warn, "No mail servers are listed", "\(domain) has no MX record, and nothing answers mail there")
                : Headline(.bad, "No mail server is answering", "Mail to \(domain) is waiting or bouncing")
        }
        switch sending {
        case .badCertificate(let s): return Headline(.warn, "The sending server's certificate isn't trusted", "\(s.host) on port \(s.port)")
        case .noTLS(let s): return Headline(.warn, "The sending server doesn't encrypt", "\(s.host) on port \(s.port) doesn't offer TLS")
        case .secure, .silent, .notFound, .none: break
        }
        if let spf {
            for problem in spf.problems {
                switch problem {
                case .severalRecords: return Headline(.warn, "SPF is broken", "\(domain) has more than one SPF record, so receivers use none")
                case .tooManyLookups: return Headline(.warn, "SPF is broken", "It needs more than \(SPF.lookupLimit) DNS lookups, where receivers stop")
                case .broken(let name): return Headline(.warn, "SPF is broken", name.isEmpty ? "An include names no domain" : "It includes \(name), which has no usable SPF record")
                case .unanswered: break
                }
            }
        }
        let spoof = "Anyone can send as this domain"
        switch dmarc {
        case .missing: return Headline(.warn, spoof, "There is no DMARC record")
        case .several(let at): return Headline(.warn, spoof, "\(at) has more than one DMARC record, so receivers use none")
        case .found(let d) where d.policy == DMARC.Policy.none: return Headline(.warn, spoof, "DMARC is set to take no action")
        case .found, .unanswered: break
        }
        if case .some(.some(let down)) = reach {
            return Headline(.warn, down == 1 ? "One mail server isn't answering" : "\(down) mail servers aren't answering", "Others are, so mail still arrives")
        }
        if case .silent(let s) = sending {
            return Headline(.warn, "The sending server isn't answering", "\(s.host) didn't answer on port \(s.port)")
        }
        if let spf, spf.record == nil { return Headline(.warn, "There is no SPF record", "Receivers can't tell which servers may send for \(domain)") }
        if spf == nil || dmarc == .unanswered || spf?.problems.isEmpty == false {
            return Headline(.unknown, "Some of it couldn't be read", "A lookup went unanswered. Pull down to try again.")
        }
        if route == .refused { return Headline(.fine, "Takes no email, on purpose", "\(domain) says so in its MX record") }
        if reach == .networkBlocks {
            if case .secure = sending { return Headline(.fine, "Email is set up well", "Receiving couldn't be tested: this network blocks port 25") }
            return Headline(.unknown, "The records are in order", "This network blocks port 25, so receiving wasn't tested")
        }
        return Headline(.fine, "Email is set up well", domain)
    }

    static func daysLeft(_ date: Date, _ now: Date) -> Int { Int((date.timeIntervalSince(now) / 86400).rounded(.up)) }

    static func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

/// The domain a name belongs to: the nearest name at or above it that is a DNS zone.
public enum Zone {
    public enum Found: Equatable, Sendable { case zone(String), missing, unanswered }

    public static func find(_ host: String, ask: Ask) async -> Found {
        let labels = hostName(host).split(separator: ".")
        // A TLD is a zone too, but not a domain anybody looks up.
        for i in labels.indices.dropLast() {
            let name = labels[i...].joined(separator: ".")
            switch await ask(name, .soa) {
            case .failed: return .unanswered
            // An alias answers with its destination's SOA, under that name.
            case .records(let r) where r.contains(where: { $0.type == .soa && $0.name == name }): return .zone(name)
            case .records, .none: continue
            }
        }
        return .missing
    }
}
