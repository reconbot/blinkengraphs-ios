import Foundation
import Synchronization
import Testing
@testable import Lookups

/// The spec's lookup vectors against this code. With GEN=1, writes `expected` instead.
private typealias J = [String: Any]
private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../spec/vectors/lookups").standardized
private let gen = ProcessInfo.processInfo.environment["GEN"] != nil

private func file(_ name: String, _ lists: [(String, (J) async throws -> Any?)]) async throws {
    let url = root.appendingPathComponent("\(name).json")
    var j = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! J
    for (key, f) in lists {
        var out: [J] = []
        for c in try #require(j[key] as? [J], "\(name) \(key)") {
            let got = try await f(c) ?? NSNull()
            if !gen { #expect(NSDictionary(dictionary: ["e": c["expected"] ?? "absent"]).isEqual(to: ["e": got]), "\(name): \(c["name"] ?? c)\n got \(got)") }
            var c = c; c["expected"] = got; out.append(c)
        }
        #expect(!out.isEmpty)
        j[key] = out
    }
    guard gen else { return }
    var d = try JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]); d.append(10)
    try d.write(to: url)
}
private func file(_ name: String, _ f: @escaping (J) async throws -> Any?) async throws { try await file(name, [("cases", f)]) }

private func or(_ x: Any?) -> Any { x ?? NSNull() }
private func str(_ j: J, _ k: String) -> String? { j[k] as? String }
private func ymd(_ d: Date?) -> Any {
    guard let d else { return NSNull() }
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}
private func day(_ s: String?) -> Date? { s.flatMap(Registration.date) }
private func level(_ h: Headline?) -> Any {
    guard let h else { return NSNull() }
    return ["level": "\(h.level)", "title": h.title, "note": h.note]
}
private func data(_ j: Any) throws -> Data { try JSONSerialization.data(withJSONObject: j) }

private let types: [RecordType: String] = [.a: "A", .aaaa: "AAAA", .ns: "NS", .cname: "CNAME", .soa: "SOA", .mx: "MX", .txt: "TXT", .srv: "SRV", .spf: "SPF", .dnskey: "DNSKEY"]
private func record(_ owner: String, _ type: RecordType, _ text: String, ttl: UInt32 = 60) -> Record {
    let w = text.split(separator: " ").map(String.init)
    func host(_ s: String) -> String { s == "." ? "" : s }
    let value: Record.Value = switch type {
    case .a, .aaaa: .address(text)
    case .ns, .cname, .ptr: .host(text)
    case .mx: .mail(preference: UInt16(w[0])!, host: host(w[1]))
    case .srv: .service(priority: UInt16(w[0])!, port: UInt16(w[1])!, host: host(w[2]))
    case .soa: .authority(primary: w[0], serial: UInt32(w[1])!)
    case .dnskey: .key
    default: .text(text)
    }
    return Record(name: owner, type: type, ttl: ttl, value: value)
}
/// `dns` and `silent`.
private func ask(_ c: J) -> Ask {
    var table: [String: DNSAnswer] = [:]
    for (name, byType) in c["dns"] as! [String: [String: [Any]]] {
        for (type, values) in byType {
            let t = types.first { $0.value == type }!.key
            table["\(name) \(t)"] = values.isEmpty ? DNSAnswer.none : .records(values.map { v in
                if let v = v as? J { record(v["name"] as! String, t, v["value"] as! String) } else { record(name, t, v as! String) }
            })
        }
    }
    let silent = Set(c["silent"] as? [String] ?? [])
    return { [table] name, type in silent.contains(name) ? .failed : table["\(name) \(type)"] ?? .none }
}

private func problem(_ p: SPF.Problem) -> J {
    switch p {
    case .severalRecords: ["kind": "several-records"]
    case .syntax(let term, let domain): ["kind": "syntax", "term": term, "domain": domain]
    case .tooManyLookups: ["kind": "too-many-lookups"]
    case .tooManyVoidLookups(let n): ["kind": "too-many-void-lookups", "names": n]
    case .tooManyMailServers(let n): ["kind": "too-many-mail-servers", "name": n]
    case .broken(let n): ["kind": "broken-include", "name": n]
    case .unanswered(let n): ["kind": "unanswered", "name": n]
    case .usesPTR: ["kind": "uses-ptr"]
    case .ignored(let t): ["kind": "ignored", "terms": t]
    case .repeated(let n): ["kind": "repeated-include", "name": n]
    case .oldType: ["kind": "old-type"]
    }
}
private func failure(_ f: MTASTS.Failure) -> String {
    switch f { case .unreachable: "unreachable"; case .badCertificate: "bad-certificate"; case .status(let n): "status \(n)"; case .invalid: "invalid" }
}
private func failure(_ j: J) -> MTASTS.Failure? {
    if let s = j["status"] as? Int { return .status(s) }
    return (j["failed"] as? String).map { $0 == "bad-certificate" ? .badCertificate : .unreachable }
}
private func policyFile(_ j: J) -> MTASTS.File { failure(j).map(MTASTS.File.failed) ?? .text(j["text"] as! String) }
private func server(_ s: SendingServer) -> J {
    ["host": s.host, "port": Int(s.port), "security": s.security == .tls ? "tls" : "starttls", "source": "\(s.source)"]
}
private func server(_ j: J) -> SendingServer {
    SendingServer(host: j["host"] as! String, port: UInt16(j["port"] as! Int), security: j["security"] as! String == "tls" ? .tls : .startTLS,
                  source: ["published": .published, "provider": .provider, "guess": .guess][j["source"] as! String]!)
}
private func sending(_ outcome: String, _ s: J?) -> SendingReading {
    switch outcome {
    case "secure": .secure(server(s!), ms: 1)
    case "bad-certificate": .badCertificate(server(s!))
    case "no-tls": .noTLS(server(s!))
    case "silent": .silent(server(s!))
    case "not-found": .notFound
    default: .none
    }
}
private func certificate(_ j: Any?, _ now: Date) -> Certificate? {
    guard let c = j as? J else { return nil }
    return Certificate(subject: c["subject"] as! String, issuer: str(c, "issuer"), starts: day(str(c, "starts"))!, expires: day(str(c, "expires"))!,
                       trusted: c["trusted"] as! Bool, named: c["named"] as! Bool, now: now)
}
private func party(_ p: Party?) -> Any { p.map { ["name": $0.name, "evidence": $0.evidence, "sure": $0.sure] as J } ?? NSNull() }
private func bytes(_ j: J) -> [UInt8] {
    guard let h = j["hex"] as? String else { return Array((j["text"] as! String).utf8) }
    let c = Array(h); return stride(from: 0, to: c.count, by: 2).map { UInt8(String(c[$0...$0 + 1]), radix: 16)! }
}
private func service(_ j: J) -> Service {
    let port = j["port"] as! Int
    return Service(ServicePort.list(typed: port).first { Int($0.port) == port }!, reply: bytes(j))
}
private func fixture(_ name: String) -> Data { try! Data(contentsOf: root.appendingPathComponent("bimi/\(name)")) }

private func bimi(_ c: J) async -> BIMI.Reading {
    let ask = ask(c), lists = c["lists"] as? [String], holds = c["chain_holds"] as? Bool ?? true, signed = c["lists_signed"] as? Bool ?? true
    @Sendable func fetched(_ j: J) -> BIMI.Tools.File {
        if let f = failure(j) { return .failed(f) }
        return .data((j["file"] as? String).map(fixture) ?? Data((j["text"] as! String).utf8))
    }
    let logo = fetched(c["logo"] as? J ?? ["failed": "unreachable"]), proof = fetched(c["certificate"] as? J ?? ["failed": "unreachable"])
    let domain = c["domain"] as! String
    return await BIMI.read(domain, dmarc: DMARC.read(domain, ask: ask), now: Date(timeIntervalSince1970: 1_780_272_000), ask: ask, tools: BIMI.Tools(
        fetch: { $0.hasSuffix(".pem") ? proof : logo },
        revocationList: { url in let n = String(url.split(separator: "/").last!); return lists?.contains(n) ?? true ? fixture(n) : nil },
        unzip: { $0 == fixture("logo.svgz") ? fixture("logo.svg") : nil },
        holds: { chain, _ in holds && chain.count == 3 }, signed: { _, _ in signed }))
}
private func problems(_ l: BrandLogo) -> [J] {
    l.problems.map { p in
        switch p {
        case .notSVG: ["kind": "not-svg"]
        case .profile: ["kind": "profile"]
        case .noTitle: ["kind": "no-title"]
        case .forbidden(let n): ["kind": "forbidden", "elements": n]
        case .large(let n): ["kind": "large", "bytes": n]
        }
    }
}
private func reply(_ q: Question, _ j: J) -> DNSReply? {
    let records = j["records"] as! [J]
    var m = DNSReply.query(id: 7, q)!
    m[2] = 0x80 | (j["authoritative"] as! Bool ? 4 : 0); m[3] = (j["authentic"] as! Bool ? 0x20 : 0) | UInt8(j["code"] as! Int); m[7] = UInt8(records.count)
    func encoded(_ name: String) -> [UInt8] { name.split(separator: ".").flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) } + [0] }
    for r in records {
        let v = r["value"] as! String, t = types.first { $0.value == r["type"] as! String }!.key
        let data = t == .a || t == .aaaa ? addressBytes(v)! : t == .cname ? encoded(v) : [UInt8(v.utf8.count)] + Array(v.utf8)
        m += (str(r, "name").map(encoded) ?? [0xC0, 12]) + [0, UInt8(t.rawValue), 0, 1, 0, 0, 0, UInt8(r["ttl"] as! Int), 0, UInt8(data.count)] + data
    }
    return DNSReply(m, id: 7)
}
private struct Box: @unchecked Sendable { let j: [String: J] }

@Suite struct SpecVectorTests {
    @Test func text() async throws {
        try await file("text") { c in
            let t = c["text"] as! String
            return c["fit"] as! String == "line" ? t.tidy : t.printable(c["limit"] as! Int, lines: c["lines"] as! Int)
        }
        try await file("zone") { c in
            switch await Zone.find(c["host"] as! String, ask: ask(c)) { case .zone(let z): ["reading": "zone", "zone": z]; case .missing: ["reading": "missing"]; case .unanswered: ["reading": "unanswered"] }
        }
        try await file("domain-above") { c in await Zone.above(c["host"] as! String, ask: ask(c)) }
    }

    @Test func spf() async throws {
        try await file("spf") { c in
            guard let s = await SPF.read(c["domain"] as! String, ask: ask(c)) else { return nil }
            return ["record": or(s.record), "includes": s.includes, "lookups": s.lookups, "problems": s.problems.map(problem),
                    "rest": or(s.rest.map { $0 == .softFail ? "softfail" : "\($0)" }), "broken": s.problems.contains(where: \.isFatal)] as J
        }
        try await file("spf-terms") { c in SPFTerm(Substring(c["term"] as! String)) != nil }
        try await file("spf-senders") { c in
            let s = await SPFSenders.read(c["domain"] as! String, record: c["record"] as! String, ask: ask(c))
            return ["addresses": s.addresses, "everyone": s.letsEveryoneSend, "cut": s.isCut, "sources": s.sources.map { ["name": $0.name, "via": or($0.via), "lines": $0.lines] as J }] as J
        }
    }

    @Test func dmarcAndDkim() async throws {
        try await file("dmarc", [("cases", { c in
            switch await DMARC.read(c["domain"] as! String, ask: ask(c)) {
            case .found(let d): ["reading": "found", "from": d.from, "policy": d.policy.rawValue, "testing": d.testing, "reports": d.reports] as J
            case .missing: ["reading": "missing"]
            case .several(let at): ["reading": "several", "at": at]
            case .unanswered: ["reading": "unanswered"]
            }
        }), ("walks", { c in DMARC.treeWalk(c["domain"] as! String) })])
        try await file("dkim", [("cases", { c in
            await DKIMKey.find(c["domain"] as! String, selectors: c["selectors"] as! [String], nonsense: "zz", ask: ask(c))?.map { ["selector": $0.selector, "revoked": $0.revoked, "testing": $0.testing] as J }
        }), ("selectors", { c in DKIMKey.isSelector(c["text"] as! String) })])
    }

    @Test func policies() async throws {
        try await file("mta-sts") { c in
            let f = policyFile(c["file"] as! J)
            switch await MTASTS.read(c["domain"] as! String, mail: c["mail"] as! [String], ask: ask(c), fetch: { _ in f }) {
            case .found(let p): return ["reading": "found", "mode": p.mode.rawValue, "servers": p.servers, "missing": p.missing] as J
            case .none: return ["reading": "none"]
            case .badRecord: return ["reading": "bad-record"]
            case .noPolicy(let why): return ["reading": "no-policy", "why": failure(why)]
            case .unanswered: return ["reading": "unanswered"]
            }
        }
        try await file("tls-reports") { c in
            switch await TLSReports.read(c["domain"] as! String, ask: ask(c)) {
            case .found(let to): ["reading": "found", "to": to] as J
            case .none: ["reading": "none"]
            case .badRecord: ["reading": "bad-record"]
            case .unanswered: ["reading": "unanswered"]
            }
        }
    }

    @Test func mail() async throws {
        try await file("mail-route") { c in
            switch await MailRoute.read(c["domain"] as! String, ask: ask(c)) {
            case .servers(let s): ["reading": "servers", "servers": s.map { ["host": $0.host, "preference": Int($0.preference)] as J }] as J
            case .refused: ["reading": "refused"]
            case .itself: ["reading": "itself"]
            case .unanswered: ["reading": "unanswered"]
            }
        }
        try await file("mail-reach") { c in
            let r = (c["readings"] as! [String]).map { s -> MailServerReading in
                ["greeted": .greeted(ms: 1, encrypts: true), "turned-away": .turnedAway(ms: 1), "refused": .refused, "silent": .silent, "no-address": .noAddress][s]!
            }
            return switch MailReach.judge(r, control: c["control"] as! Bool) {
            case .allAnswer: ["reach": "all"]
            case .some(let n): ["reach": "some", "down": n] as J
            case .networkBlocks: ["reach": "network-blocks"]
            case .noneAnswer: ["reach": "none"]
            }
        }
        try await file("smtp-reply") { c in SMTPReply(c["text"] as! String).map { ["code": $0.code, "starttls": $0.offersSTARTTLS] as J } }
        try await file("sending-servers") { c in
            let ask = ask(c), d = c["domain"] as! String
            return await SendingServer.candidates(d, route: MailRoute.read(d, ask: ask), ask: ask).map(server)
        }
        try await file("sending-reading") { c in
            let tried = (c["tried"] as! [J]).map { (server($0["server"] as! J), sending($0["outcome"] as! String, $0["server"] as? J)) }
            let table = Dictionary(uniqueKeysWithValues: tried)
            return switch await SendingReading.first(of: tried.map(\.0), try: { table[$0]! }) {
            case .secure(let s, _): ["outcome": "secure", "server": server(s)] as J
            case .badCertificate(let s): ["outcome": "bad-certificate", "server": server(s)] as J
            case .noTLS(let s): ["outcome": "no-tls", "server": server(s)] as J
            case .silent(let s): ["outcome": "silent", "server": server(s)] as J
            case .notFound: ["outcome": "not-found"]
            case .none: ["outcome": "none"]
            }
        }
    }

    @Test func logos() async throws {
        try await file("bimi") { c in
            switch await bimi(c) {
            case .none: return ["reading": "none"]
            case .declined(_, let some): return ["reading": "declined", "per_sender": some] as J
            case .several(let at): return ["reading": "several", "at": at]
            case .badRecord: return ["reading": "bad-record"]
            case .unanswered: return ["reading": "unanswered"]
            case .found(let b):
                var out: J = ["reading": "found", "from": b.from, "gap": or(b.gap.map { ["\(BIMI.Gap.missing)": "missing", "\(BIMI.Gap.noAction)": "no-action", "\(BIMI.Gap.subdomains)": "subdomains", "\(BIMI.Gap.partial)": "partial"]["\($0)"]! }), "blocker": or(b.blocker)]
                switch b.logo { case .read(let l): out["logo"] = ["problems": problems(l)]; case .failed(let f): out["logo"] = ["failed": failure(f)] }
                switch b.evidence {
                case .none: out["certificate"] = NSNull()
                case .failed(let f): out["certificate"] = ["failed": failure(f)]
                case .read(let m, let faults, let r):
                    let names: [BIMI.Fault: String] = [:]; _ = names
                    out["certificate"] = ["kind": "\(m.kind)", "mark": or(m.mark), "organization": or(m.organization), "issuer": or(m.issuer), "names": m.names, "expires": ymd(m.expires), "revocation": "\(r)",
                                          "faults": faults.map { f in "\(f)".reduce("") { $1.isUppercase ? $0 + "-" + $1.lowercased() : $0 + String($1) } }] as J
                }
                return out
            }
        }
        try await file("brand-logo") { c in
            problems(BrandLogo(Data((c["svg"] as! String).replacingOccurrences(of: "{}", with: String(repeating: "a", count: c["fill"] as? Int ?? 0)).utf8)))
        }
    }

    @Test func names() async throws {
        try await file("registry-mismatch") { c in
            RegistryMismatch(registry: c["registry"] as! [String], domain: c["domain"] as! [String]).map { ["only_registry": $0.onlyRegistry, "only_domain": $0.onlyDomain] }
        }
        try await file("forward") { c in
            let f = Forward(c["host"] as! String, (c["records"] as! [J]).map { r in record(r["name"] as! String, types.first { $0.value == r["type"] as! String }!.key, r["value"] as! String, ttl: UInt32(r["ttl"] as! Int)) })
            return ["chain": f.chain, "addresses": f.addresses, "ttl": or(f.ttl.map { Int($0) })] as J
        }
        try await file("spread") { c in
            let box = Box(j: c["replies"] as! [String: J])
            return await Spread.read(c["host"] as! String, servers: c["servers"] as! [String], exchange: { s, q in (box.j[s]?[types[q.type]!] as? J).flatMap { reply(q, $0) } })?.map { s in
                var out: J = ["resolver": s.resolver.name]
                switch s.outcome {
                case .same: out["outcome"] = "same"
                case .pool: out["outcome"] = "pool"
                case .unanswered: out["outcome"] = "unanswered"
                case .different(let d):
                    out["outcome"] = "different"
                    out["differences"] = d.map { ["type": types[$0.type]!, "resolver": $0.resolver.sorted(), "servers": $0.servers.sorted(), "ttl": or($0.ttl.map { Int($0) })] as J }
                }
                return out
            }
        }
        try await file("dnssec") { c in
            let box = Box(j: c["replies"] as! [String: J])
            return "\(await DNSSEC.read(c["zone"] as! String, exchange: { s, q in (box.j[s]?[q.type == .dnskey ? "dnskey" : q.unchecked ? "soa_unchecked" : "soa"] as? J).flatMap { reply(q, $0) } }))"
        }
        try await file("whole-texts") { c in
            func answer(_ k: String) -> DNSAnswer { (c[k] as? [String]).map { $0.isEmpty ? DNSAnswer.none : .records($0.map { record("a.test", .txt, $0) }) } ?? .failed }
            let whole = c["servers"] is NSNull ? nil : answer("servers").records
            let a = WholeTexts.choose(system: answer("system"), whole: whole)
            return a == .failed ? nil : a.texts
        }
    }

    @Test func hostnames() async throws {
        try await file("hostnames") { c in
            let found = (c["found"] as! [String: [String]]).map { (Hostname.Source(rawValue: $0.key)!, $0.value) }
            return Hostname.all(under: c["zone"] as! String, Dictionary(uniqueKeysWithValues: found)).map { ["name": $0.name, "sources": $0.sources.map(\.rawValue)] as J }
        }
        try await file("liveness") { c in
            let box = Box(j: c["replies"] as! [String: J]), answers = Mutex<[String: Liveness.Answer]>([:])
            await Liveness.read(c["names"] as! [String], zone: c["zone"] as! String, nonsense: { ["made-up-1", "made-up-2"] },
                                exchange: { s, q in ((box.j[s]?[q.name] as? J)?[types[q.type]!] as? J).flatMap { reply(q, $0) } }) { name, answer in answers.withLock { $0[name] = answer } }
            return (c["names"] as! [String]).map { name -> J in
                guard let answer = answers.withLock({ $0[name] }) else { return ["name": name] }
                let state: J = switch answer.state {
                case .live: ["state": "live"]
                case .noAddress: ["state": "no-address"]
                case .absent: ["state": "absent"]
                case .everyName(let parent): ["state": "every-name", "parent": parent]
                case .unanswered: ["state": "unanswered"]
                }
                return state.merging(["name": name, "alias": or(answer.alias), "addresses": answer.addresses]) { $1 }
            }
        }
        try await file("service-records") { c in
            let r = await ServiceRecord.read(c["zone"] as! String, nonsense: "made-up", ask: ask(c))
            return ["unanswered": r.unanswered, "services": r.services.map { ["name": $0.name, "title": $0.title, "servers": $0.servers.map { ["host": $0.host, "port": Int($0.port)] as J }] as J }] as J
        }
        let table = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("../../lookups/service-records.json"))) as! J
        #expect((table["services"] as! [J]).map { [str($0, "name")!, str($0, "title")!] } == ServiceRecord.common.map { [$0.name, $0.title] })
    }

    @Test func companies() async throws {
        try await file("web-host") { c in
            let owner = (c["owner"] as? String).flatMap { NetworkOwner(rdap: try! data(["objectClassName": "ip network", "startAddress": "192.0.2.0", "endAddress": "192.0.2.255", "entities": [["roles": ["registrant"], "vcardArray": ["vcard", [["fn", J(), "text", $0], ["kind", J(), "text", "org"]]]]]] as J)) }
            let w = WebHost(chain: c["chain"] as! [String], headers: c["headers"] as! [String: String], owner: owner)
            return ["front": party(w.front), "host": party(w.host)]
        }
        try await file("dns-host") { c in DNSHost.read(servers: c["servers"] as! [String], zone: c["zone"] as! String).map { party($0) } }
        try await file("mail-host") { c in
            let m = MailHost(servers: c["servers"] as! [String], zone: c["zone"] as! String, spf: str(c, "spf"), autodiscover: str(c, "autodiscover"))
            return ["filter": party(m.filter), "boxes": party(m.boxes), "senders": m.senders] as J
        }
        try await file("verified") { c in VerifiedServices.read(c["texts"] as! [String]) }
        try await file("internet-provider") { c in
            try InternetProvider.known(c["asn"] as! String) ?? c["rdap"].flatMap { InternetProvider.name(rdap: try data($0)) }
        }
        try await file("network-owner") { c in
            try NetworkOwner(rdap: data(c["rdap"]!)).map { ["name": $0.name, "organization": or($0.organization), "network": or($0.network), "country": or($0.country), "first": $0.first, "last": $0.last] as J }
        }
    }

    @Test func registration() async throws {
        func shown(_ r: Registration) -> J {
            ["registrar": or(r.registrar), "registered": ymd(r.registered), "expires": ymd(r.expires), "name_servers": r.nameServers, "status": r.status]
        }
        try await file("registry-server") { c in
            let d = try data(c["list"]!), kind = c["kind"] as! String
            return (c["ask"] as! [String]).map { a in
                or((kind == "domain" ? RDAPServers(d)?.url(for: a) : kind == "ip" ? RDAPNetworks(d)?.url(for: a) : RDAPNumbers(d)?.url(for: a))?.absoluteString)
            }
        }
        try await file("registration-rdap") { c in try Registration(rdap: data(c["rdap"]!)).map(shown) }
        func contacts(_ all: [Contact]) -> [J] {
            all.map { ["roles": $0.roles.map(\.rawValue), "name": or($0.name), "organization": or($0.organization), "email": or($0.email), "phone": or($0.phone), "address": or($0.address), "form": or($0.form)] }
        }
        try await file("registration-contacts", [
            ("rdap", { c in try contacts(Registration(rdap: data(c["rdap"]!))!.contacts) }),
            ("registrar", { c in try or(Registration(rdap: data(c["rdap"]!))!.registrarRecord?.absoluteString) }),
            ("whois", { c in if case .found(let r) = Whois.read(c["reply"] as! String, for: "example.io") { contacts(r.contacts) } else { "not found" } }),
        ])
        try await file("registration-whois", [("cases", { c in
            switch Whois.read(c["reply"] as! String, for: c["domain"] as! String) {
            case .found(let r): shown(r).merging(["reading": "found"]) { $1 }
            case .missing: ["reading": "missing"]
            case .withheld: ["reading": "withheld"]
            default: ["reading": "?"]
            }
        }), ("dates", { c in ymd(Whois.date(c["text"] as! String)) }), ("servers", { c in
            switch Whois.server(c["reply"] as! String) { case .at(let h): ["reading": "at", "host": h]; case .none: ["reading": "none"]; case .unanswered: ["reading": "unanswered"] }
        }), ("queries", { c in Whois.query(c["domain"] as! String, at: c["server"] as! String).map { String(decoding: $0, as: UTF8.self) } })])
    }

    @Test func headlines() async throws {
        func reading(_ c: J, _ now: Date) -> CertificateReading { certificate(c["certificate"], now).map { .found($0, ms: 1) } ?? .none }
        try await file("certificate") { c in
            let now = day(str(c, "today"))!, x = certificate(c["certificate"], now)!
            let names: [String: String] = ["expired": "expired", "notYetValid": "not-yet-valid", "untrusted": "untrusted", "wrongName": "wrong-name"]
            return ["fault": or(x.fault.map { names["\($0)"]! }), "ends_soon": x.endsSoon(now)] as J
        }
        try await file("domain-headline") { c in
            let now = day(str(c, "today"))!, r = c["registration"] as! J
            let registration: RegistrationReading = r["reading"] as! String == "found" ? .found(Registration(expires: day(str(r, "expires")), nameServers: r["name_servers"] as? [String] ?? [])) : .notOffered
            let servers = (c["servers"] as! [J]).map { NameServerReading(host: $0["host"] as! String, outcome: $0["outcome"] as! String == "answered" ? .answered(ms: 1, serial: 1) : .silent) }
            let sec: [String: DNSSEC] = ["signed": .signed, "unsigned": .unsigned, "incomplete": .incomplete, "broken": .broken]
            return level(.domain(c["zone"] as! String, registration: registration, servers: servers, certificate: reading(c, now), dnssec: sec[c["dnssec"] as! String]!, host: c["host"] as! String, now: now))
        }
        try await file("address-headline") { c in
            let now = day(str(c, "today"))!, o = c["owner"] as! J
            let owner: OwnerReading = switch o["reading"] as! String {
            case "found": .found(NetworkOwner(rdap: try data(["objectClassName": "ip network", "name": o["name"]!, "startAddress": "192.0.2.0", "endAddress": "192.0.2.255"] as J))!)
            case "unlisted": .unlisted
            default: .unanswered
            }
            return level(.address(c["address"] as! String, owner: owner, certificate: reading(c, now), now: now))
        }
        try await file("email-headline") { c in
            let ask = ask(c), d = c["domain"] as! String, s = c["sending"] as! J
            let route = await MailRoute.read(d, ask: ask)
            let hosts: [String] = if case .servers(let s) = route { s.map(\.host) } else { [d] }
            let policy = str(c, "policy_file").map(MTASTS.File.text) ?? .failed(.unreachable)
            let reach: MailReach? = switch c["reach"] { case let n as Int: .some(down: n); case let s as String: ["all": .allAnswer, "none": .noneAnswer, "network-blocks": .networkBlocks][s]!; default: nil }
            return level(await .email(d, route: route, reach: reach, sending: sending(s["outcome"] as! String, s["server"] as? J), spf: SPF.read(d, ask: ask), dmarc: DMARC.read(d, ask: ask),
                                      policy: MTASTS.read(d, mail: hosts, ask: ask) { _ in policy }, bimi: bimi(c)))
        }
    }

    @Test func services() async throws {
        try await file("services", [("cases", { c in
            let s = service(c)
            return ["name": s.name, "details": s.details, "warning": or(s.warning), "identified": s.identified] as J
        }), ("wants_tls", { c in Service.wantsTLS(bytes(c)) }), ("openings", { c in
            let port = c["port"] as! Int
            return ServicePort.common.first { Int($0.port) == port }!.opening(host: c["host"] as! String).map { String(decoding: $0, as: UTF8.self) }
        }), ("lists", { c in ServicePort.list(typed: c["typed"] as? Int).map { Int($0.port) } })])
        try await file("service-sweep") { c in
            var s = ServiceSweep(total: c["total"] as! Int)
            for (i, r) in (c["readings"] as! [Any]).enumerated() {
                s.set(UInt16(i + 1), (r as? String).map { ["closed": .closed, "silent": .silent, "denied": .denied, "no-address": .noAddress][$0]! } ?? .open(service(r as! J)))
            }
            return level(s.headline("example.com"))
        }
    }

    @Test func web() async throws {
        try await file("web-reply") { c in
            var whole = WebReply(limit: c["limit"] as? Int ?? 1000, bodiless: c["head"] as? Bool ?? false), slow = whole
            let b = Array((c["text"] as! String).utf8)
            do {
                try whole.append(b); for x in b { try slow.append([x]) }
                if c["closed"] as? Bool == true { try whole.close(); try slow.close() }
            } catch { return nil }
            #expect(whole.body == slow.body)
            return ["status": whole.status, "headers": whole.headers, "cookies": whole.cookies, "body": String(decoding: whole.body, as: UTF8.self), "complete": whole.isComplete, "cut": whole.isCut] as J
        }
        try await file("built-with") { c in
            BuiltWith(html: (c["html"] as! String).utf8, headers: c["headers"] as! [String: String], cookies: c["cookies"] as! [String], host: c["host"] as! String).tools.map {
                ["name": $0.name, "version": or($0.version), "kind": $0.kind.rawValue, "evidence": $0.evidence, "sure": $0.sure] as J
            }
        }
    }
}
