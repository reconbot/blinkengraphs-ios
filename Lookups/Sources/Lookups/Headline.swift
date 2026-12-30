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
    /// IANA lists neither an RDAP server nor a whois server for the registry.
    case notOffered
    /// Its whois server answered, but with nothing about the domain: some refuse, and send people to their website.
    case withheld
    case missing
    case unanswered
}

extension Headline {
    /// Days before a registration ends when it starts to matter: ICANN has registrars remind the
    /// owner about a month before.
    public static let expirySoon = 30

    /// `host` is the name typed, which the certificate is for; `zone` is the domain it is in.
    public static func domain(_ zone: String, registration: RegistrationReading, servers: [NameServerReading],
                              certificate: CertificateReading, dnssec: DNSSEC, host: String, now: Date) -> Headline {
        if case .found(let r) = registration {
            if let expires = r.expires {
                let days = daysLeft(expires, now)
                if days < 0 { return Headline(.bad, "The registration has expired", "\(zone) ran out \(count(-days, "day")) ago") }
                if days <= expirySoon {
                    return Headline(.warn, days == 0 ? "The registration ends today" : "The registration ends in \(count(days, "day"))", zone)
                }
            }
        }
        if dnssec == .broken { return Headline(.bad, "DNSSEC is broken", "Its signatures don't hold, so many networks can't find \(zone)") }
        if let h = Self.certificate(certificate, host: host, now: now) { return h }
        if case .found(let r) = registration, RegistryMismatch(registry: r.nameServers, domain: servers.map(\.host)) != nil {
            return Headline(.warn, "The registry lists other name servers", "\(zone)'s registration and its NS records don't match")
        }
        let up = servers.count { if case .answered = $0.outcome { true } else { false } }
        return Headline(.fine, "The domain is working", servers.isEmpty ? zone : "\(up) of \(count(servers.count, "name server")) answered")
    }

    /// Nil when there is nothing to warn of.
    private static func certificate(_ reading: CertificateReading, host: String, now: Date) -> Headline? {
        guard case .found(let c, _) = reading else { return nil }
        switch c.fault {
        case .expired: return Headline(.bad, "The web certificate has expired", "It ran out \(count(max(1, -daysLeft(c.expires, now)), "day")) ago, so browsers refuse \(host)")
        case .notYetValid: return Headline(.bad, "The web certificate isn't valid yet", "Browsers refuse \(host) until it is")
        case .untrusted: return Headline(.bad, "The web certificate isn't trusted", "Browsers warn before they open \(host)")
        case .wrongName: return Headline(.bad, "The web certificate is for another name", "Browsers warn before they open \(host)")
        case nil:
            guard c.endsSoon(now) else { return nil }
            let days = daysLeft(c.expires, now)
            return Headline(.warn, days <= 1 ? "The web certificate ends within a day" : "The web certificate ends in \(count(days, "day"))", "\(host)'s renewal looks overdue")
        }
    }

    /// Of an address: what a registry and its web server say of it.
    public static func address(_ address: String, owner: OwnerReading, certificate: CertificateReading, now: Date) -> Headline {
        // A certificate for names, not this address, is how shared servers work, so it isn't a fault here.
        if case .found(let c, _) = certificate, c.fault == .expired { return Headline(.warn, "Its web certificate has expired", c.subject) }
        switch owner {
        case .found(let o): return Headline(.fine, "Run by \(o.name)", address)
        case .unlisted: return Headline(.unknown, "No registry lists this address", address)
        case .unanswered: return Headline(.unknown, "The registry didn't answer", address)
        }
    }

    public static func email(_ domain: String, route: MailRoute, reach: MailReach?, sending: SendingReading, spf: SPF?, dmarc: DMARC.Reading,
                             policy: MTASTS.Reading, bimi: BIMI.Reading) -> Headline {
        if route == .unanswered { return Headline(.unknown, "Email couldn't be checked", "The lookup for \(domain) went unanswered") }
        if reach == .noneAnswer {
            return route == .itself
                ? Headline(.warn, "No mail servers are listed", "\(domain) has no MX record, and nothing answers mail there")
                : Headline(.bad, "No mail server is answering", "Mail to \(domain) is waiting or bouncing")
        }
        if case .found(let p) = policy, p.mode == .enforce, !p.missing.isEmpty {
            return Headline(.bad, "Some senders can't deliver", "The MTA-STS policy leaves out \(p.missing.joined(separator: ", "))")
        }
        switch sending {
        case .badCertificate(let s): return Headline(.warn, "The sending server's certificate isn't trusted", "\(s.host) on port \(s.port)")
        case .noTLS(let s): return Headline(.warn, "The sending server doesn't encrypt", "\(s.host) on port \(s.port) doesn't offer TLS")
        case .secure, .silent, .notFound, .none: break
        }
        if let broken = spf?.problems.first(where: \.isFatal) { return Headline(.warn, "SPF is broken", broken.explained(domain)) }
        let forged = "The From address can be forged"
        switch dmarc {
        case .missing: return Headline(.warn, forged, "There is no DMARC record")
        case .several(let at): return Headline(.warn, forged, "\(at) has more than one DMARC record, so receivers use none")
        case .found(let d) where d.policy == DMARC.Policy.none: return Headline(.warn, forged, "DMARC is set to take no action")
        case .found, .unanswered: break
        }
        if case .some(.some(let down)) = reach {
            return Headline(.warn, down == 1 ? "One mail server isn't answering" : "\(down) mail servers aren't answering", "Others are, so mail still arrives")
        }
        if case .silent(let s) = sending {
            return Headline(.warn, "The sending server isn't answering", "\(s.host) didn't answer on port \(s.port)")
        }
        if let spf, spf.record == nil { return Headline(.warn, "There is no SPF record", "Receivers can't tell which servers may send for \(domain)") }
        if spf == nil || dmarc == .unanswered || spf?.problems.contains(where: \.isUnanswered) == true {
            return Headline(.unknown, "Some of it couldn't be read", "A lookup went unanswered. Pull down to try again.")
        }
        for case .ignored(let terms) in spf?.problems ?? [] {
            return Headline(.warn, "Part of the SPF record is ignored", "Receivers skip \(terms.joined(separator: " "))")
        }
        // A logo is optional, so only one the domain asks for and won't get is worth a line.
        let noLogo = "The brand logo won't show"
        switch bimi {
        case .badRecord: return Headline(.warn, noLogo, "The BIMI record isn't valid")
        case .several(let at): return Headline(.warn, noLogo, "\(at) has more than one BIMI record, so inboxes use none")
        case .found(let b): if let why = b.blocker { return Headline(.warn, noLogo, why) }
        case .none, .declined, .unanswered: break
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

extension SPF.Problem {
    /// In plain words, for the headline and for the record's own list. `domain` is the one looked up.
    public func explained(_ domain: String) -> String {
        switch self {
        case .severalRecords: "\(domain) has more than one SPF record, so receivers use none"
        case .syntax(let term, let at): "\(term) in \(at == hostName(domain) ? "the record" : "\(at)'s record") isn't valid, so receivers reject all of it"
        case .tooManyLookups: "It needs more than \(SPF.lookupLimit) DNS lookups, where receivers stop"
        case .tooManyVoidLookups(let names): "\(Set(names).sorted().joined(separator: ", ")) lead nowhere, and receivers allow only \(SPF.voidLimit) such lookups"
        case .tooManyMailServers(let name): "\(name) has more than \(SPF.mailServerLimit) mail servers, where receivers stop"
        case .broken(let name): "It includes \(name), which has no usable SPF record"
        case .unanswered(let name): "The lookup for \(name) went unanswered"
        case .usesPTR: "It uses ptr, which the standard says not to: it is slow, and some receivers skip it"
        case .ignored(let terms): "Receivers skip \(terms.joined(separator: " ")), because the record has an all"
        case .repeated(let name): "\(name) is included twice, which wastes a lookup"
        case .oldType: "There is also a record of the old SPF type, which receivers no longer read"
        }
    }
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

    /// The domain a subdomain is in, also where the subdomain is a zone of its own. Nil when unanswered too.
    public static func above(_ host: String, ask: Ask) async -> String? {
        guard let start = start(above: host), case .zone(let name) = await find(start, ask: ask), !isRegistryEnding(name) else { return nil }
        return name
    }

    /// Whether there can be a domain above it, told without asking.
    public static func canHaveAbove(_ host: String) -> Bool { start(above: host) != nil }

    private static func start(above host: String) -> String? {
        let labels = hostName(host).split(separator: ".").dropFirst(), name = labels.joined(separator: ".")
        return labels.count > 1 && !isRegistryEnding(name) ? name : nil
    }
}
