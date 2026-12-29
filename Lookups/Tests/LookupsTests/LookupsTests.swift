import Foundation
import Testing
@testable import Lookups

/// A resolver that knows only these TXT and MX records; `down` names never answer.
private func table(_ txt: [String: [String]] = [:], mx: [String: [(UInt16, String)]] = [:], down: Set<String> = []) -> Ask {
    { name, type in
        if down.contains(name) { return .failed }
        let records: [Record] = switch type {
        case .txt: (txt[name] ?? []).map { Record(name: name, type: .txt, ttl: 60, value: .text($0)) }
        case .mx: (mx[name] ?? []).map { Record(name: name, type: .mx, ttl: 60, value: .mail(preference: $0.0, host: $0.1)) }
        default: []
        }
        return records.isEmpty ? .none : .records(records)
    }
}

@Suite struct DNSMessageTests {
    /// A reply to `www.example.com A`: a CNAME to `a.example.com` through a pointer, then its address.
    private let reply: [UInt8] = {
        let header: [UInt8] = [0x12, 0x34, 0x84, 0, 0, 1, 0, 2, 0, 0, 0, 0]
        let question = DNSReply.query(id: 0, name: "www.example.com", type: .a)!.dropFirst(12)
        let alias: [UInt8] = [0xC0, 12, 0, 5, 0, 1, 0, 0, 0, 60, 0, 4, 1, 0x61, 0xC0, 16]
        let address: [UInt8] = [0xC0, 45, 0, 1, 0, 1, 0, 0, 0, 30, 0, 4, 192, 0, 2, 10]
        return header + question + alias + address
    }()

    @Test func readsCompressedNames() throws {
        let r = try #require(DNSReply(reply, id: 0x1234))
        #expect(r.authoritative && !r.truncated && r.code == 0)
        #expect(r.answers.map(\.value) == [.host("a.example.com"), .address("192.0.2.10")])
        let forward = Forward("WWW.example.com.", r.answers)
        #expect(forward.chain == ["www.example.com", "a.example.com"])
        #expect(forward.addresses == ["192.0.2.10"] && forward.ttl == 30)
    }

    @Test func refusesWhatIsNotAWholeReply() {
        #expect(DNSReply(reply, id: 1) == nil)
        for n in 0..<reply.count { #expect(DNSReply(Array(reply.prefix(n)), id: 0x1234) == nil) }
        // A name that points at itself.
        #expect(DNSReply([0, 1, 0x80, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0xC0, 12, 0, 1, 0, 1], id: 1) == nil)
    }

    @Test func readsRecordData() {
        func value(_ type: RecordType, _ d: [UInt8]) -> Record.Value? { Record(name: "x", type: type.rawValue, ttl: 1, data: d)?.value }
        #expect(value(.txt, [2, 0x61, 0x62, 1, 0x63]) == .text("abc"))
        #expect(value(.txt, [5, 0x61]) == nil)
        #expect(value(.mx, [0, 0, 0]) == .mail(preference: 0, host: ""))
        #expect(value(.caa, [0, 5] + Array("issueca.org".utf8)) == .issuer(tag: "issue", value: "ca.org"))
        #expect(value(.soa, [1, 0x61, 0, 1, 0x62, 0, 0, 0, 1, 0]) == .authority(primary: "a", serial: 256))
        #expect(value(.aaaa, [0x20, 1, 0xd, 0xb8] + [UInt8](repeating: 0, count: 11) + [1]) == .address("2001:db8::1"))
        #expect(value(.aaaa, [UInt8](repeating: 0, count: 16)) == .address("::"))
        // One zero group alone isn't shortened.
        #expect(value(.aaaa, [0, 1, 0, 0, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1]) == .address("1:0:1:1:1:1:1:1"))
    }

    @Test func writesAQuery() {
        #expect(DNSReply.query(id: 1, name: "a.b", type: .caa) == [0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0x61, 1, 0x62, 0, 1, 1, 0, 1])
        #expect(DNSReply.query(id: 1, name: "a..b", type: .a) == nil)
    }
}

@Suite struct SPFTests {
    @Test func countsLookupsThroughIncludes() async {
        let spf = await SPF.read("example.com", ask: table([
            "example.com": ["other", "v=spf1 a mx include:_spf.one.test ip4:192.0.2.0/24 ~all"],
            "_spf.one.test": ["v=spf1 include:two.test -all"], "two.test": ["v=spf1 ip4:198.51.100.1 -all"],
        ]))
        #expect(spf?.lookups == 4)
        #expect(spf?.includes == ["_spf.one.test"])
        #expect(spf?.rest == .softFail)
        #expect(spf?.problems == [])
    }

    @Test func theRestIsReadPastTheLookupLimit() async {
        let chain = Dictionary(uniqueKeysWithValues: (0...11).map { ("h\($0).test", ["v=spf1 include:h\($0 + 1).test -all"]) })
        let spf = await SPF.read("h0.test", ask: table(chain))
        #expect(spf?.problems == [.tooManyLookups])
        #expect(spf?.rest == .fail)
    }

    @Test func aRedirectDecidesTheRest() async {
        let spf = await SPF.read("a.test", ask: table(["a.test": ["v=spf1 redirect=b.test"], "b.test": ["v=spf1 mx -all"]]))
        #expect(spf?.rest == .fail)
        #expect(spf?.lookups == 2)
        let ignored = await SPF.read("a.test", ask: table(["a.test": ["v=spf1 redirect=b.test ?all"]]))
        #expect(ignored?.lookups == 0 && ignored?.rest == .neutral)
    }

    @Test func findsWhatBreaksIt() async {
        let many = "v=spf1 " + (0..<11).map { "exists:%{i}.h\($0).test " }.joined() + "-all"
        #expect(await SPF.read("a.test", ask: table(["a.test": [many]]))?.problems == [.tooManyLookups])
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 -all", "v=spf1 ~all"]]))?.problems == [.severalRecords])
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 include:gone.test -all"]]))?.problems == [.broken(include: "gone.test")])
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 include:a.test -all"]]))?.problems == [.broken(include: "a.test")])
    }

    @Test func syntaxVoidsTheRecord() async {
        // Section 4.6: an error anywhere, even after `all`.
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 -all ip4:192.0.2.300"]]))?.problems == [.syntax(term: "ip4:192.0.2.300", domain: "a.test")])
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 include:b.test -all"], "b.test": ["v=spf1 inlcude:c.test"]]))?.problems
            == [.syntax(term: "inlcude:c.test", domain: "b.test")])
        for good in ["a/24//64", "mx:b.test/24", "a:%{d}//64", "ip6:2001:db8::/32", "exists:%{ir}.%{l1r-}.b.test", "~ALL", "note=anything/%_", "a:b.test."] {
            #expect(SPFTerm(Substring(good)) != nil, "\(good)")
        }
        for bad in ["a/33", "a//129", "a/024", "ip4:192.0.2.0/33", "ip4:192.0.2", "ip6:192.0.2.1", "include", "include:", "include:test", "all:b.test", "%all", "exists:%{z}.test", "+a=b", "a:b.test/", ":", "-"] {
            #expect(SPFTerm(Substring(bad)) == nil, "\(bad)")
        }
    }

    @Test func limitsOnWhatLookupsFind() async {
        // Section 4.6.4: two that find nothing are allowed, a third isn't.
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 a:x.test exists:y.test -all"]]))?.problems == [])
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 a:x.test exists:y.test mx:z.test -all"]]))?.problems
            == [.tooManyVoidLookups(["x.test", "y.test", "z.test"])])
        let servers = (0..<11).map { (UInt16($0), "mx\($0).test") }
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 mx -all"]], mx: ["a.test": servers]))?.problems == [.tooManyMailServers("a.test")])
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf1 mx -all"]], mx: ["a.test": Array(servers.prefix(10))]))?.problems == [])
    }

    @Test func saysWhatWorksButMisleads() async {
        let spf = await SPF.read("a.test", ask: table([
            "a.test": ["v=spf1 ptr include:b.test include:b.test ~all ip4:192.0.2.1 exp=why.a.test redirect=c.test"], "b.test": ["v=spf1 ptr -all"],
        ]))
        #expect(spf?.problems == [.usesPTR, .ignored(["ip4:192.0.2.1", "redirect=c.test"]), .repeated(include: "b.test")])
        #expect(spf?.problems.contains(where: \.isFatal) == false && spf?.rest == .softFail)
        let old: Ask = { name, type in
            type == .txt || type == .spf ? .records([Record(name: name, type: type, ttl: 1, value: .text("v=spf1 -all"))]) : .none
        }
        #expect(await SPF.read("a.test", ask: old)?.problems == [.oldType])
    }

    @Test func silenceIsNotAbsence() async {
        #expect(await SPF.read("a.test", ask: table(down: ["a.test"])) == nil)
        #expect(await SPF.read("a.test", ask: table(["a.test": ["v=spf10 -all"]]))?.record == nil)
        let half = await SPF.read("a.test", ask: table(["a.test": ["v=spf1 include:b.test -all"]], down: ["b.test"]))
        #expect(half?.problems == [.unanswered(name: "b.test")])
    }
}

@Suite struct DMARCTests {
    private func found(_ r: DMARC.Reading) -> DMARC? { if case .found(let d) = r { d } else { nil } }

    @Test func readsItsOwnRecord() async {
        let d = found(await DMARC.read("Example.com", ask: table(["_dmarc.example.com": ["v=DMARC1; p=Reject; t=y; rua=mailto:a@example.com"]])))
        #expect(d?.policy == .reject && d?.testing == true && d?.reports == true && d?.from == "example.com")
        // Without a policy it counts as none.
        #expect(found(await DMARC.read("a.test", ask: table(["_dmarc.a.test": ["v=DMARC1; rua=mailto:a@a.test"]])))?.policy == DMARC.Policy.none)
    }

    @Test func aSubdomainInherits() async {
        let d = found(await DMARC.read("mail.example.com", ask: table(["_dmarc.example.com": ["v=DMARC1; p=reject; sp=quarantine"]])))
        #expect(d?.policy == .quarantine && d?.from == "example.com")
        // The Organizational Domain's record goes before its public suffix's.
        let bank = found(await DMARC.read("www.my.bank", ask: table(["_dmarc.my.bank": ["v=DMARC1; p=none"], "_dmarc.bank": ["v=DMARC1; p=reject; psd=y"]])))
        #expect(bank?.from == "my.bank")
        let bare = found(await DMARC.read("my.bank", ask: table(["_dmarc.bank": ["v=DMARC1; p=reject; psd=y"]])))
        #expect(bare?.from == "bank" && bare?.policy == .reject)
    }

    @Test func missingSeveralAndSilent() async {
        #expect(await DMARC.read("a.test", ask: table()) == .missing)
        #expect(await DMARC.read("a.test", ask: table(["_dmarc.a.test": ["v=DMARC1; p=none", "v=DMARC1; p=reject"]])) == .several(at: "a.test"))
        #expect(await DMARC.read("a.test", ask: table(down: ["_dmarc.a.test"])) == .unanswered)
    }

    @Test func asksAtMostEightNames() {
        #expect(DMARC.treeWalk("mail.example.com") == ["mail.example.com", "example.com", "com"])
        let long = DMARC.treeWalk("a.b.c.d.e.f.g.h.i.j.mail.example.com")
        #expect(long.count == 8 && long[1] == "g.h.i.j.mail.example.com" && long.last == "com")
    }
}

@Suite struct DKIMTests {
    @Test func findsCommonKeys() async throws {
        let keys = await DKIMKey.find("a.test", nonsense: "zz", ask: table([
            "google._domainkey.a.test": ["v=DKIM1; k=rsa; p=MIGf"], "k1._domainkey.a.test": ["k=rsa; t=y:s; p="],
            "s1._domainkey.a.test": ["hello"],
        ]))
        #expect(keys == [try #require(DKIMKey("google", "p=MIGf")), try #require(DKIMKey("k1", "t=y; p="))])
        #expect(keys?.last?.revoked == true && keys?.last?.testing == true)
    }

    @Test func aWildcardIsNoKey() async {
        let ask: Ask = { name, _ in .records([Record(name: name, type: .txt, ttl: 1, value: .text("v=DKIM1; p="))]) }
        #expect(await DKIMKey.find("a.test", nonsense: "zz", ask: ask) == [])
        #expect(await DKIMKey.find("a.test", nonsense: "zz") { _, _ in .failed } == nil)
    }

    @Test func selectorNames() {
        #expect(DKIMKey.isSelector("mail-2026.eu"))
        #expect(!DKIMKey.isSelector("") && !DKIMKey.isSelector("a b") && !DKIMKey.isSelector("a."))
    }
}

@Suite struct MailServerTests {
    @Test func routes() async {
        #expect(await MailRoute.read("a.test", ask: table(mx: ["a.test": [(20, "b.a.test"), (10, "c.a.test")]]))
            == .servers([.init(host: "c.a.test", preference: 10), .init(host: "b.a.test", preference: 20)]))
        #expect(await MailRoute.read("a.test", ask: table(mx: ["a.test": [(0, "")]])) == .refused)
        #expect(await MailRoute.read("a.test", ask: table()) == .itself)
        #expect(await MailRoute.read("a.test", ask: table(down: ["a.test"])) == .unanswered)
    }

    @Test func aBlockedPortIsNotTheirFault() {
        let up = MailServerReading.greeted(ms: 1, encrypts: true)
        #expect(MailReach.judge([.silent, .silent], control: false) == .networkBlocks)
        #expect(MailReach.judge([.silent, .refused], control: true) == .noneAnswer)
        #expect(MailReach.judge([.noAddress], control: false) == .noneAnswer)
        #expect(MailReach.judge([up, .silent], control: false) == .some(down: 1))
        #expect(MailReach.judge([up, .turnedAway(ms: 2)], control: false) == .allAnswer)
    }

    @Test func smtpReplies() {
        #expect(SMTPReply("220 mx.test ESMTP\r\n")?.code == 220)
        #expect(SMTPReply("250-mx.test\r\n250-SIZE 1\r\n") == nil)
        #expect(SMTPReply("250 mx.te") == nil)
        #expect(SMTPReply("250-mx.test\r\n250-STARTTLS\r\n250 SIZE 1\r\n")?.offersSTARTTLS == true)
        #expect(SMTPReply("250 STARTTLS.test\r\n")?.offersSTARTTLS == false)
        #expect(SMTPReply("HTTP/1.1 400\r\n") == nil)
    }
}

@Suite struct NameServerTests {
    @Test func registryAgainstRecords() {
        #expect(RegistryMismatch(registry: ["B.test.", "a.test"], domain: ["a.test", "b.test"]) == nil)
        let m = RegistryMismatch(registry: ["a.test", "old.test"], domain: ["a.test", "new.test"])
        #expect(m?.onlyRegistry == ["old.test"] && m?.onlyDomain == ["new.test"])
        // Nothing to compare is no mismatch.
        #expect(RegistryMismatch(registry: [], domain: ["a.test"]) == nil)
        #expect(RegistryMismatch(registry: ["a.test"], domain: []) == nil)
    }
}

@Suite struct RegistrationTests {
    private let day = Registration.date("2033-02-17T22:07:54Z")

    @Test func rdap() throws {
        let json = #"""
        {"objectClassName":"domain","status":["client transfer prohibited"],
         "entities":[{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","A Person"]]]},
          {"roles":["registrar"],"vcardArray":["vcard",[["version",{},"text","4.0"],["adr",{},"text",["",""]],["fn",{},"text","Cloudflare, Inc."]]]}],
         "events":[{"eventAction":"registration","eventDate":"2009-02-17T22:07:54Z"},{"eventAction":"expiration","eventDate":"2033-02-17T22:07:54Z"}],
         "nameservers":[{"ldhName":"NS4.EXAMPLE.COM."},{"ldhName":"ns3.example.com"}]}
        """#
        let r = try #require(Registration(rdap: Data(json.utf8)))
        #expect(r.registrar == "Cloudflare, Inc." && r.expires == day && r.registered != nil)
        #expect(r.nameServers == ["ns3.example.com", "ns4.example.com"])
        #expect(Registration(rdap: Data(#"{"objectClassName":"error"}"#.utf8)) == nil)
    }

    @Test func bootstrap() throws {
        let s = try #require(RDAPServers(Data(#"{"services":[[["com"],["https://r.test/com/v1/"]],[["kg"],["http://k.test/"]]]}"#.utf8)))
        #expect(s.url(for: "Example.com")?.absoluteString == "https://r.test/com/v1/domain/example.com")
        #expect(s.url(for: "a.io") == nil && s.url(for: "a.kg") == nil && s.url(for: "com") == nil)
    }
}

@Suite struct HeadlineTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let up = [NameServerReading(host: "ns.test", outcome: .answered(ms: 1, serial: 1))]

    private func registration(days: Double) -> RegistrationReading {
        .found(Registration(expires: now + days * 86400))
    }

    @Test func domains() {
        func title(_ r: RegistrationReading, _ s: [NameServerReading]) -> Headline { .domain("a.test", registration: r, servers: s, certificate: .none, dnssec: .unsigned, host: "a.test", now: now) }
        #expect(title(registration(days: 90), up).level == .fine)
        #expect(title(registration(days: 90), up).note == "1 of 1 name server answered")
        #expect(title(registration(days: 12), up).title == "The registration ends in 12 days")
        #expect(title(registration(days: -3), up).level == .bad)
        // A silent server is shown, not warned of.
        #expect(title(.notOffered, up + [.init(host: "b", outcome: .silent)]) == Headline(.fine, "The domain is working", "1 of 2 name servers answered"))
        #expect(title(.found(Registration(nameServers: ["other.test"])), up).title == "The registry lists other name servers")
        #expect(title(.found(Registration(nameServers: ["NS.test."])), up).level == .fine)
    }

    @Test func email() async {
        let spf = await SPF.read("a.test", ask: table(["a.test": ["v=spf1 -all"]]))
        let reject = await DMARC.read("a.test", ask: table(["_dmarc.a.test": ["v=DMARC1; p=reject"]]))
        let none = await DMARC.read("a.test", ask: table(["_dmarc.a.test": ["v=DMARC1; p=none"]]))
        let route = MailRoute.servers([.init(host: "mx.a.test", preference: 1)])
        func line(_ route: MailRoute, _ reach: MailReach?, _ spf: SPF?, _ dmarc: DMARC.Reading, _ sending: SendingReading = .notFound, _ policy: MTASTS.Reading = .none, _ bimi: BIMI.Reading = .none) -> Headline {
            .email("a.test", route: route, reach: reach, sending: sending, spf: spf, dmarc: dmarc, policy: policy, bimi: bimi)
        }
        #expect(line(route, .allAnswer, spf, reject) == Headline(.fine, "Email is set up well", "a.test"))
        #expect(line(route, .noneAnswer, spf, none).level == .bad)
        #expect(line(route, .allAnswer, spf, none).title == "The From address can be forged")
        #expect(line(route, .networkBlocks, spf, reject).level == .unknown)
        let smtp = SendingServer(host: "smtp.a.test", port: 465, security: .tls, source: .published)
        #expect(line(route, .networkBlocks, spf, reject, .secure(smtp, ms: 9)).level == .fine)
        #expect(line(route, .allAnswer, spf, reject, .badCertificate(smtp)).level == .warn)
        #expect(line(route, .allAnswer, spf, reject, .silent(smtp)).title == "The sending server isn't answering")
        let skips = await SPF.read("a.test", ask: table(["a.test": ["v=spf1 -all ip4:192.0.2.1"]]))
        #expect(line(route, .allAnswer, skips, reject).title == "Part of the SPF record is ignored")
        let typo = await SPF.read("a.test", ask: table(["a.test": ["v=spf1 ipv4:192.0.2.1 -all"]]))
        #expect(line(route, .allAnswer, typo, reject) == Headline(.warn, "SPF is broken", "ipv4:192.0.2.1 in the record isn't valid, so receivers reject all of it"))
        #expect(line(.refused, nil, spf, reject).title == "Takes no email, on purpose")
        #expect(line(route, .allAnswer, nil, reject).level == .unknown)
        #expect(line(route, .some(down: 1), spf, reject).title == "One mail server isn't answering")
        #expect(line(route, .allAnswer, spf, reject, .notFound, .none, .badRecord("")).title == "The brand logo won't show")
        #expect(line(route, .allAnswer, spf, reject, .notFound, .none, .declined(record: "", perSender: false)).level == .fine)
    }

    @Test func zones() async {
        let ask: Ask = { name, type in
            switch name {
            // An alias into another zone.
            case "www.a.test": .records([Record(name: "cdn.test", type: .soa, ttl: 1, value: .authority(primary: "x", serial: 1))])
            case "a.test": .records([Record(name: "a.test", type: .soa, ttl: 1, value: .authority(primary: "x", serial: 1))])
            case "down.b.test": .failed
            default: .none
            }
        }
        #expect(await Zone.find("WWW.a.test", ask: ask) == .zone("a.test"))
        #expect(await Zone.find("c.test", ask: ask) == .missing)
        #expect(await Zone.find("down.b.test", ask: ask) == .unanswered)
        #expect(Zone.canHaveAbove("www.example.co.uk") && !Zone.canHaveAbove("example.co.uk") && !Zone.canHaveAbove("example.com"))
    }
}

@Suite struct SendingServerTests {
    private func ask(_ srv: [String: [(UInt16, UInt16, String)]] = [:]) -> Ask {
        { name, _ in
            guard let found = srv[name] else { return .none }
            return .records(found.map { Record(name: name, type: .srv, ttl: 1, value: .service(priority: $0.0, port: $0.1, host: $0.2)) })
        }
    }

    private func names(_ servers: [SendingServer]) -> [String] { servers.map { "\($0.host):\($0.port)" } }

    @Test func whatTheDomainPublishesComesFirst() async {
        let route = MailRoute.servers([.init(host: "aspmx.l.google.com", preference: 1)])
        let found = await SendingServer.candidates("a.test", route: route, ask: ask([
            "_submission._tcp.a.test": [(1, 587, "out.a.test")], "_submissions._tcp.a.test": [(5, 465, "b.a.test"), (1, 465, "a.a.test")],
        ]))
        #expect(names(found) == ["a.a.test:465", "b.a.test:465", "out.a.test:587"])
        #expect(await SendingServer.candidates("a.test", route: route, ask: ask(["_submission._tcp.a.test": [(0, 0, "")]])).isEmpty)
    }

    @Test func thenTheProvidersThenGuesses() async {
        func found(_ mx: String) async -> [String] {
            names(await SendingServer.candidates("a.test", route: .servers([.init(host: mx, preference: 1)]), ask: ask()))
        }
        #expect(await found("a-test.mail.protection.outlook.com") == ["smtp.office365.com:587"])
        #expect(await found("aspmx.l.google.com") == ["smtp.gmail.com:465", "smtp.gmail.com:587"])
        #expect(await found("mx.notgoogle.test").first == "smtp.a.test:465")
        #expect(await found("mx.a.test").suffix(2) == ["mx.a.test:465", "mx.a.test:587"])
    }

    @Test func aGuessIsNeverBlamed() async {
        let guess = SendingServer(host: "g", port: 465, security: .tls, source: .guess)
        let known = SendingServer(host: "k", port: 465, security: .tls, source: .provider)
        let other = SendingServer(host: "k", port: 587, security: .startTLS, source: .provider)
        #expect(await SendingReading.first(of: [guess]) { .badCertificate($0) } == .notFound)
        #expect(await SendingReading.first(of: [known, other]) { .silent($0) } == .silent(known))
        #expect(await SendingReading.first(of: [known, other]) { $0 == known ? .silent($0) : .secure($0, ms: 1) } == .secure(other, ms: 1))
        #expect(await SendingReading.first(of: [known, other]) { $0 == known ? .silent($0) : .noTLS($0) } == .noTLS(other))
        #expect(await SendingReading.first(of: []) { .silent($0) } == SendingReading.none)
    }

    @Test func readsSRV() {
        #expect(Record(name: "x", type: 33, ttl: 1, data: [0, 1, 0, 2, 1, 0xD1, 1, 0x61, 0])?.value == .service(priority: 1, port: 465, host: "a"))
    }
}

@Suite struct WholeTextsTests {
    /// Fourteen records, SPF last: a resolver on a real network handed over the first seven.
    private static let texts = (1...13).map { "service\($0)-site-verification=\(String(repeating: "x", count: 32))" } + ["v=spf1 include:_spf.example.net -all"]

    /// What a name server sends: the message a real one would, so the parser is in the test too.
    private static func reply(_ name: String, _ texts: [String], authoritative: Bool = true) -> DNSReply? {
        var m = DNSReply.query(id: 7, name: name, type: .txt)!
        m[2] = authoritative ? 0x84 : 0x80
        m[7] = UInt8(texts.count)
        for t in texts { m += [0xC0, 12, 0, 16, 0, 1, 0, 0, 0, 60, 0, UInt8(t.utf8.count + 1), UInt8(t.utf8.count)] + Array(t.utf8) }
        return DNSReply(m, id: 7)
    }

    private static func resolver(_ texts: [String]?) -> Ask {
        { name, type in
            switch type {
            case .ns where name == "example.com":
                .records(["b.ns.example", "a.ns.example"].map { Record(name: name, type: .ns, ttl: 60, value: .host($0)) })
            case .txt where texts == nil: .failed
            case .txt where !texts!.isEmpty && name == "example.com": .records(texts!.map { Record(name: name, type: .txt, ttl: 60, value: .text($0)) })
            default: .none
            }
        }
    }

    @Test func aCutListIsReadWhole() async {
        let whole = WholeTexts(ask: Self.resolver(Array(Self.texts.prefix(7)))) { _, q in Self.reply(q.name, Self.texts) }
        #expect(await whole.answer("example.com", .txt).texts == Self.texts)
        let spf = await SPF.read("example.com", ask: whole.answer)
        #expect(spf?.record == Self.texts.last && spf?.rest == .fail)
    }

    @Test func aSilentOrEmptyResolverIsMadeUpFor() async {
        for system in [nil, [String]()] {
            let whole = WholeTexts(ask: Self.resolver(system)) { _, q in Self.reply(q.name, Self.texts) }
            #expect(await whole.answer("example.com", .txt).texts == Self.texts)
        }
    }

    @Test func aResolverThatSaysNothingIsNotWaitedFor() async {
        let slow: Ask = { name, type in
            if type == .txt { try? await Task.sleep(for: .seconds(20)) }
            return await Self.resolver(nil)(name, type)
        }
        let whole = WholeTexts(ask: slow, patience: .milliseconds(20)) { _, q in Self.reply(q.name, Self.texts) }
        let start = ContinuousClock.now
        #expect(await whole.answer("example.com", .txt).texts == Self.texts)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func theNextServerIsTried() async {
        let whole = WholeTexts(ask: Self.resolver(["one"])) { server, q in
            server == "a.ns.example" ? nil : Self.reply(q.name, ["one", "two"])
        }
        #expect(await whole.answer("example.com", .txt).texts == ["one", "two"])
    }

    @Test func theResolverStandsWhereTheServersCannotHelp() async {
        // Port 53 blocked, a server that doesn't speak for the zone, and a network with its own answer.
        let exchanges: [Exchange] = [
            { _, _ in nil },
            { _, q in Self.reply(q.name, Self.texts, authoritative: false) },
            { _, q in Self.reply(q.name, ["outside"]) },
        ]
        for exchange in exchanges {
            #expect(await WholeTexts(ask: Self.resolver(["inside"]), exchange: exchange).answer("example.com", .txt).texts == ["inside"])
        }
    }

    @Test func aNameBelowTheZoneAsksTheZonesServers() async {
        let whole = WholeTexts(ask: Self.resolver([])) { _, q in Self.reply(q.name, [q.name]) }
        #expect(await whole.answer("_spf.example.com", .txt).texts == ["_spf.example.com"])
        // One record each, so the resolver is enough.
        #expect(await whole.answer("_dmarc.example.com", .txt) == .none)
        #expect(await whole.answer("s1._domainkey.example.com", .txt) == .none)
    }
}

@Suite struct CertificateTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func made(_ from: Double, _ to: Double, trusted: Bool = true, named: Bool = true) -> Certificate {
        Certificate(subject: "a.test", issuer: "R1", starts: now + from * 86400, expires: now + to * 86400, trusted: trusted, named: named, now: now)
    }

    @Test func theFirstFaultIsNamed() {
        #expect(made(-10, 80).fault == nil)
        // An expired chain is never trusted either; its date is what to say.
        #expect(made(-100, -1, trusted: false, named: false).fault == .expired)
        #expect(made(1, 90, trusted: false).fault == .notYetValid)
        #expect(made(-10, 80, trusted: false, named: false).fault == .untrusted)
        #expect(made(-10, 80, named: false).fault == .wrongName)
    }

    @Test func soonDependsOnItsLife() {
        #expect(made(-80, 10).endsSoon(now) && !made(-60, 30).endsSoon(now))
        // Six-day certificates are renewed about every four days.
        #expect(!made(-4, 2).endsSoon(now) && made(-5.5, 0.5).endsSoon(now))
        #expect(!made(-100, -1).endsSoon(now))
    }

    @Test func headlines() {
        func line(_ c: Certificate) -> Headline {
            .domain("a.test", registration: .notOffered, servers: [], certificate: .found(c, ms: 1), dnssec: .signed, host: "www.a.test", now: now)
        }
        #expect(line(made(-100, -3)) == Headline(.bad, "The web certificate has expired", "It ran out 3 days ago, so browsers refuse www.a.test"))
        #expect(line(made(-85, 5)).title == "The web certificate ends in 5 days")
        #expect(line(made(-10, 80)).level == .fine)
        // Named for a site, reached by address: normal.
        let owner = NetworkOwner(rdap: Data(#"{"objectClassName":"ip network","startAddress":"192.0.2.0","endAddress":"192.0.2.255","name":"TEST-NET"}"#.utf8))!
        #expect(Headline.address("192.0.2.1", owner: .found(owner), certificate: .found(made(-10, 80, named: false), ms: 1), now: now)
            == Headline(.fine, "Run by TEST-NET", "192.0.2.1"))
    }
}

@Suite struct NetworkOwnerTests {
    @Test func readsTheOrganization() throws {
        // As RIPE answers: the maintainer is a registrant too, and comes in any order.
        let json = #"""
        {"objectClassName":"ip network","name":"EXAMPLE-NET","country":"NL","startAddress":"192.0.2.0","endAddress":"192.0.2.255",
         "entities":[{"roles":["registrant"],"vcardArray":["vcard",[["version",{},"text","4.0"],["fn",{},"text","EXAMPLE-MNT"],["kind",{},"text","individual"]]]},
          {"roles":["registrant"],"vcardArray":["vcard",[["version",{},"text","4.0"],["fn",{},"text","Example Networks"],["kind",{},"text","org"]]]}]}
        """#
        let o = try #require(NetworkOwner(rdap: Data(json.utf8)))
        #expect(o.name == "Example Networks" && o.network == "EXAMPLE-NET" && o.country == "NL" && o.last == "192.0.2.255")
        #expect(NetworkOwner(rdap: Data(#"{"objectClassName":"domain"}"#.utf8)) == nil)
    }

    @Test func theLongestBlockWins() throws {
        let list = try #require(RDAPNetworks(Data(#"""
        {"services":[[["192.0.0.0/8"],["https://a.test/","http://a.test/"]],[["192.0.2.0/23"],["https://b.test/rdap"]],[["10.0.0.0/8"],["http://plain.test/"]]]}
        """#.utf8)))
        #expect(list.url(for: "192.0.3.9")?.absoluteString == "https://b.test/rdap/ip/192.0.3.9")
        #expect(list.url(for: "192.0.4.9")?.absoluteString == "https://a.test/ip/192.0.4.9")
        #expect(list.url(for: "10.0.0.1") == nil && list.url(for: "2001:db8::1") == nil && list.url(for: "a.test") == nil)
        let six = try #require(RDAPNetworks(Data(#"{"services":[[["2001:db8::/32"],["https://a.test/"]]]}"#.utf8)))
        #expect(six.url(for: "2001:db8::1")?.absoluteString == "https://a.test/ip/2001:db8::1")
        #expect(six.url(for: "2001:db9::1") == nil)
    }
}

@Suite struct MailPolicyTests {
    private static let file = "version: STSv1\r\nmode: enforce\r\nmx: mail.a.test\r\nmx: *.b.test\r\nmax_age: 604800\r\n"
    private static let record = ["_mta-sts.a.test": ["v=STSv1; id=20160831085700Z;"]]

    private func read(_ txt: [String: [String]] = record, _ file: MTASTS.File = .text(file), mail: [String] = ["mail.a.test"], down: Set<String> = []) async -> MTASTS.Reading {
        await MTASTS.read("a.test", mail: mail, ask: table(txt, down: down)) { url in
            url == "https://mta-sts.a.test/.well-known/mta-sts.txt" ? file : .failed(.unreachable)
        }
    }

    @Test func theServersItLeavesOut() async {
        guard case .found(let p) = await read(mail: ["Mail.a.test.", "x.b.test", "b.test", "y.x.b.test", "c.test"]) else { Issue.record("no policy"); return }
        // Section 4.1: a wildcard is one label.
        #expect(p.mode == .enforce && p.missing == ["b.test", "y.x.b.test", "c.test"])
        let headline = Headline.email("a.test", route: .itself, reach: .allAnswer, sending: .notFound, spf: nil, dmarc: .missing, policy: .found(p), bimi: .none)
        #expect(headline.level == .bad && headline.title == "Some senders can't deliver")
    }

    @Test func records() async {
        #expect(await read([:]) == .none)
        #expect(await read(down: ["_mta-sts.a.test"]) == .unanswered)
        for bad in [["v=STSv1;"], ["v=STSv1; id=no-dashes"], ["v=STSv1; id=1", "v=STSv1; id=2"]] {
            #expect(await read(["_mta-sts.a.test": bad]) == .badRecord, "\(bad)")
        }
        // Another TXT record beside it changes nothing.
        guard case .found = await read(["_mta-sts.a.test": ["other", "v=STSv1; id=1"]]) else { Issue.record("no policy"); return }
    }

    @Test func files() async {
        #expect(await read(Self.record, .failed(.status(301))) == .noPolicy(.status(301)))
        for bad in ["", "<html>", "version: STSv1\nmode: enforce\nmax_age: 1", "version: STSv1\nmode: strict\nmx: a\nmax_age: 1",
                    "version: STSv1\nmode: enforce\nmx: a", "version: STSv1\nmode: enforce\nmx: a\nmax_age: 31557601"] {
            #expect(await read(Self.record, .text(bad)) == .noPolicy(.invalid), "\(bad)")
        }
        guard case .found(let off) = await read(Self.record, .text("version: STSv1\nmode: none\nmax_age: 86400\nmode: enforce")) else { Issue.record("no policy"); return }
        #expect(off.mode == MTASTS.Mode.none && off.missing.isEmpty)
    }

    @Test func reports() async {
        func read(_ records: [String]) async -> TLSReports { await .read("a.test", ask: table(["_smtp._tls.a.test": records])) }
        #expect(await read(["v=TLSRPTv1; rua=mailto:tls@a.test,https://r.test/v1"]) == .found(to: ["mailto:tls@a.test", "https://r.test/v1"]))
        #expect(await read([]) == .none)
        #expect(await read(["v=TLSRPTv1;"]) == .badRecord)
        #expect(await read(["v=TLSRPTv1; rua=mailto:a@a.test", "v=TLSRPTv1; rua=mailto:b@a.test"]) == .badRecord)
    }
}

@Suite struct PublicResolverTests {
    /// A reply with `texts` at the name asked, and these flags: AA 0x0400, AD 0x0020, and the code.
    private static func reply(_ q: Question, _ texts: [String], flags: UInt16, ttl: UInt8 = 60, type: RecordType = .txt) -> DNSReply? {
        var m = DNSReply.query(id: 7, q)!
        m[2] = 0x80 | UInt8(flags >> 8); m[3] = UInt8(flags & 0xFF); m[7] = UInt8(texts.count)
        for t in texts { m += [0xC0, 12, 0, UInt8(type.rawValue), 0, 1, 0, 0, 0, ttl, 0, UInt8(t.utf8.count + 1), UInt8(t.utf8.count)] + Array(t.utf8) }
        return DNSReply(m, id: 7)
    }

    @Test func asksAsAResolverExpects() throws {
        let plain = try #require(DNSReply.query(id: 1, Question("a.test", .a)))
        let checked = try #require(DNSReply.query(id: 1, Question("a.test", .a, recursive: true)))
        let unchecked = try #require(DNSReply.query(id: 1, Question("a.test", .a, recursive: true, unchecked: true)))
        #expect(plain[2...3] == [0, 0] && checked[2...3] == [0x01, 0x20] && unchecked[2...3] == [0x01, 0x30])
    }

    @Test func aChangeThatHasNotSpread() async {
        let spread = await Spread.read("a.test", servers: ["ns.a.test"]) { server, q in
            guard q.type == .txt else { return Self.reply(q, [], flags: 0x0400) }
            return switch server {
            case "ns.a.test": Self.reply(q, ["new", "other"], flags: 0x0400)
            // The order means nothing.
            case "1.1.1.1": Self.reply(q, ["other", "new"], flags: 0)
            default: Self.reply(q, ["old", "other"], flags: 0, ttl: 42)
            }
        }
        #expect(spread?.map(\.outcome) == [.same, .different([.init(type: .txt, resolver: ["old", "other"], servers: ["new", "other"], ttl: 42)])])
    }

    @Test func aDifferenceIsToldShort() {
        func told(_ resolver: [String], _ servers: [String], ttl: UInt32? = nil) -> String { Spread.Difference(type: .a, resolver: resolver, servers: servers, ttl: ttl).told }
        #expect(told(["4", "3", "2", "1", "same"], ["9", "same"], ttl: 60) == "A: says 1, 2 and 2 more, the name servers say 9. It may keep that for 60 s")
        #expect(told(["1", "2"], ["1"]) == "A: also says 2")
        #expect(told(["1"], ["1", "2"]) == "A: leaves out 2")
        #expect(told([], ["1"]) == "A: says nothing, the name servers say 1")
        #expect(told(["1"], []) == "A: says 1, the name servers say nothing")
    }

    @Test func silenceIsNotADifference() async {
        #expect(await Spread.read("a.test", servers: ["ns.a.test"]) { _, _ in nil } == nil)
        // A name server that doesn't speak for the zone proves nothing.
        #expect(await Spread.read("a.test", servers: ["ns.a.test"]) { _, q in Self.reply(q, ["x"], flags: 0) } == nil)
        let quiet = await Spread.read("a.test", servers: ["ns.a.test"]) { server, q in server == "ns.a.test" ? Self.reply(q, ["x"], flags: 0x0400) : nil }
        #expect(quiet?.map(\.outcome) == [.unanswered, .unanswered])
    }

    @Test func dnssec() async {
        #expect(await DNSSEC.read("a.test") { _, q in Self.reply(q, [], flags: 0x0020) } == .signed)
        #expect(await DNSSEC.read("a.test") { _, q in Self.reply(q, [], flags: 0) } == .unsigned)
        #expect(await DNSSEC.read("a.test") { _, q in q.type == .dnskey ? Self.reply(q, ["key"], flags: 0, type: .dnskey) : Self.reply(q, [], flags: 0) } == .incomplete)
        #expect(await DNSSEC.read("a.test") { _, q in Self.reply(q, [], flags: q.unchecked ? 0 : 2) } == .broken)
        // Down whether checked or not: its servers are the trouble, not its signatures.
        #expect(await DNSSEC.read("a.test") { _, q in Self.reply(q, [], flags: 2) } == .unanswered)
        #expect(await DNSSEC.read("a.test") { _, _ in nil } == .unanswered)
        #expect(await DNSSEC.read("a.test") { server, q in server == "8.8.8.8" ? Self.reply(q, [], flags: 0x0020) : nil } == .signed)
        #expect(Headline.domain("a.test", registration: .notOffered, servers: [], certificate: .none, dnssec: .broken, host: "a.test", now: Date()).title == "DNSSEC is broken")
    }
}
