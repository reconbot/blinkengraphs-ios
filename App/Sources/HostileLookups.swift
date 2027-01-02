#if DEBUG && os(iOS)
import CertificateNames
import Foundation
import Lookups
import Target

/// Screenshots only: a domain whose owner answers every question badly.
extension Hostile {
    /// The parts of a DNS name, each as long as one may be and of any bytes.
    private static func name(_ i: Int) -> [UInt8] {
        let labels = [Array("\(i)".utf8), Array(texts[i % texts.count].utf8.prefix(63)), Array(repeating: 0x6D, count: 63), Array("example".utf8), Array("com".utf8)]
        return labels.flatMap { [UInt8($0.count)] + $0 } + [0]
    }

    private static func strings(_ text: String) -> [UInt8] {
        let bytes = Array(text.utf8)
        return stride(from: 0, to: bytes.count, by: 255).flatMap { i in
            let part = bytes[i..<min(i + 255, bytes.count)]
            return [UInt8(part.count)] + part
        }
    }

    /// `count` records from their bytes, as `dnssd` hands them over.
    private static func records(_ type: RecordType, _ count: Int) -> DNSAnswer {
        .records((0..<count).compactMap { i in
            let data: [UInt8] = switch type {
            case .a: [192, 0, 2, UInt8(i % 256)]
            case .aaaa: [0x20, 1, 0xD, 0xB8] + [UInt8](repeating: 0xAB, count: 11) + [UInt8(i % 256)]
            case .mx: [0xFF, 0xFF] + name(i)
            case .txt: strings(texts[i % texts.count])
            case .soa: name(i) + name(i) + [UInt8](repeating: 0xFF, count: 20)
            case .caa: [0, 5] + Array("issue".utf8) + Array(texts[i % texts.count].utf8)
            default: name(i)
            }
            return Record(name: host, type: type.rawValue, ttl: .max, data: data)
        })
    }

    private static func hosts(_ answer: DNSAnswer) -> [String] {
        answer.records.compactMap {
            switch $0.value {
            case .host(let h), .mail(_, let h): h
            default: nil
            }
        }
    }

    private static func owner(_ text: String) -> OwnerReading {
        NetworkOwner(rdap: json([
            "objectClassName": "ip network", "name": text, "country": text, "startAddress": text, "endAddress": text,
            "entities": [["roles": ["registrant"], "vcardArray": card(text)]],
        ])).map(OwnerReading.found) ?? .unanswered
    }

    private static func certificate(_ now: Date) -> CertificateReading {
        .found(Certificate(subject: texts[5] + texts[2], issuer: texts[1] + texts[0], starts: now, expires: .distantFuture,
                           trusted: false, named: false, now: now), ms: 999_999)
    }

    private static let mail = records(.mx, 32).records.compactMap { r -> MailRoute.Server? in
        if case .mail(let preference, let host) = r.value { MailRoute.Server(host: host, preference: preference) } else { nil }
    }

    static func address(_ now: Date) -> LookupStore.Address {
        let chain = hosts(records(.cname, 8))
        let addresses = records(.a, 200).records + records(.aaaa, 200).records
        let links = zip([host] + chain, chain).map { Record(name: $0, type: .cname, ttl: .max, value: .host($1)) }
        let ends = addresses.map { Record(name: chain.last ?? host, type: $0.type, ttl: .max, value: $0.value) }
        let forward = Forward(host, links + ends)
        return .init(forward: .read(forward), names: Dictionary(uniqueKeysWithValues: forward.addresses.prefix(8).enumerated().map { ($1, hopName($0) ?? "") }), owner: owner(texts[1]))
    }

    static func domain(_ now: Date) -> LookupStore.Domain {
        let servers = hosts(records(.ns, 32))
        let registration = Registration(rdap: json([
            "objectClassName": "domain", "status": texts + texts + texts,
            "nameservers": (0..<1000).map { ["ldhName": "\($0)." + texts[$0 % texts.count]] },
            "events": [["eventAction": "expiration", "eventDate": "9999-12-31"], ["eventAction": "registration", "eventDate": "1901-01-01"]],
            "entities": [["roles": ["registrar"], "vcardArray": card(texts[6] + texts[2])]] + (0..<200).map { ["roles": ["registrant"], "vcardArray": card("\($0) " + texts[$0 % texts.count])] },
        ]))
        let rows = [RecordType.a, .aaaa, .mx, .caa, .soa].map { LookupStore.Domain.Row(type: $0, answer: records($0, 3000)) }
        var domain = LookupStore.Domain(
            zone: .zone(host), registration: registration.map(RegistrationReading.found) ?? .unanswered,
            contacts: .read(registration?.contacts ?? []),
            servers: .read(servers.enumerated().map { i, h in
                NameServerReading(host: h, outcome: i % 3 == 0 ? .silent : .answered(ms: 999_999, serial: .max))
            }),
            records: rows, texts: records(.txt, 400), certificate: certificate(now), dnssec: .broken,
            spread: PublicResolver.all.map { resolver in
                Spread(resolver: resolver, outcome: .different([RecordType.a, .mx, .txt].map { type in
                    .init(type: type, resolver: records(type, 1000).records.map(\.value.shown), servers: texts, ttl: .max)
                }))
            })
        let found = owner(texts[2])
        let network: NetworkOwner? = if case .found(let o) = found { o } else { nil }
        domain.backers = .init(addresses: .read([host]), owner: found, web: WebHost(chain: servers, headers: ["server": texts[1], "x-powered-by": texts[2]], owner: network),
                               route: .servers(mail), mail: MailHost(servers: mail.map(\.host), zone: host, spf: spf, autodiscover: servers.last))
        domain.names = .read(CertificateNames(names: (0..<5000).map { i in
            .init(name: i % 3 == 0 ? host : "\(i)." + String(repeating: "xn--", count: 12) + ".example.com", organization: texts[i % texts.count], issuer: texts[(i + 1) % texts.count], created: 65_535, expires: .max)
        }, more: true))
        domain.services = .init(services: ServiceRecord.common.map { ServiceRecord(title: $0.title, name: $0.name, servers: (0..<32).map { .init(host: "\($0)." + host, port: .max) }) }, unanswered: 28)
        let all = Hostname.all(under: "example.com", [.certificate: domain.names?.value?.names.map(\.name) ?? [], .service: servers])
        domain.hostnames = all
        for (i, h) in all.prefix(domain.shown).enumerated() {
            domain.answers[h.name] = .init([.live, .absent, .everyName(parent: h.name), .unanswered][i % 4], alias: host, addresses: (0..<4000).map { "2001:db8:ffff:ffff:ffff:ffff:ffff:\(String($0, radix: 16))" })
        }
        let tags = texts.map { "<meta name=\"generator\" content=\"\($0)\">" }.joined()
        let plugins = (0..<3000).map { "<script src=\"/wp-content/plugins/\($0)-\(texts[$0 % 3].prefix(200))/a.js?ver=\($0)\"></script>" }.joined()
        domain.page = .read(BuiltWith(html: Data((tags + plugins).utf8), headers: ["x-powered-by": texts[2], "server": texts[1]], cookies: texts, host: host), host: String(hosts(records(.cname, 2)).last ?? host))
        return domain
    }

    /// The longest record that means something: a hundred others may send, each by a name as long as can be.
    private static let spf = "v=spf1 " + (0..<100).map { "include:\($0)." + host.dropFirst(10) }.joined(separator: " ") + " +all"

    /// Without what `answers` finds.
    static func email() -> LookupStore.Email {
        var email = LookupStore.Email(domain: host, route: .servers(mail))
        email.received = .init(servers: mail.enumerated().map { i, s in
            .init(server: s, reading: [.greeted(ms: 999_999, encrypts: false), .noAddress, .silent, .turnedAway(ms: 1)][i % 4])
        }, reach: .some(down: 16))
        email.sending = .badCertificate(SendingServer(host: mail.first?.host ?? host, port: 465, security: .tls, source: .published))
        email.missed = ["selector-" + String(repeating: "s", count: 54)]
        return email
    }

    /// The same table a real domain's answers come from, every one of them absurd.
    static let ask: Ask = { name, _ in
        let text: String? = if name.contains("_dmarc.") {
            "v=DMARC1; p=none; rua=" + (0..<100).map { "mailto:\($0)@\(host)" }.joined(separator: ",") + "; x=" + texts[1] + texts[3]
        } else if name.contains("_mta-sts.") {
            "v=STSv1; id=1"
        } else if name.contains("_smtp._tls.") {
            "v=TLSRPTv1; rua=" + (0..<100).map { "mailto:\($0)@\(host)\(texts[0])" }.joined(separator: ",")
        } else if name.contains("_domainkey.") {
            name.hasPrefix("zz.") ? nil : "v=DKIM1; k=rsa; p=MIGf"
        } else if name.contains("_bimi.") {
            "v=BIMI1; l=https://\(host)/\(texts[2]).svg; a=https://\(host)/\(texts[1])"
        } else {
            spf
        }
        return text.map { .records([Record(name: name, type: .txt, ttl: 300, value: .text($0))]) } ?? .none
    }

    static func answers(_ email: LookupStore.Email) async -> LookupStore.Email {
        var email = email
        email.spf = .init(await SPF.read(host, ask: ask))
        email.senders = await SPFSenders.read(host, record: spf, ask: ask)
        email.policy = await MTASTS.read(host, mail: mail.map(\.host), ask: ask) { _ in
            .text("version: STSv1\nmode: enforce\nmx: \(host)\nmax_age: 86400")
        }
        email.reports = await TLSReports.read(host, ask: ask)
        let dmarc = await DMARC.read(host, ask: ask)
        email.dmarc = dmarc
        email.bimi = await BIMI.read(host, dmarc: dmarc, now: Date(), ask: ask, tools: .init(
            fetch: { _ in .data(Data(texts[2].utf8)) }, revocationList: { _ in nil }, unzip: { _ in nil }, holds: { _, _ in false }, signed: { _, _ in false }))
        email.keys = .init(await DKIMKey.find(host, nonsense: "zz", ask: ask))
        return email
    }

    /// Every port open, and each says something else.
    static func services(_ ports: [ServicePort]) -> ServiceSweep {
        var sweep = ServiceSweep(total: ports.count)
        for (i, port) in ports.enumerated() {
            let text = texts[i % texts.count]
            let reply = switch i % 4 {
            case 0: "HTTP/1.1 200 OK\r\nServer: \(text)\r\nLocation: https://\(host)/\(text)\r\n\r\n<title>\(text)</title>"
            case 1: "SSH-2.0-\(text)\r\n"
            case 2: "220 \(host) ESMTP \(text)\r\n"
            default: text
            }
            sweep.set(port.port, .open(Service(port, reply: Array(reply.utf8))))
        }
        return sweep
    }
}
#endif
