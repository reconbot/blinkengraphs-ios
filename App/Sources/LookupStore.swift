#if os(iOS)
import Foundation
import Lookups
import Observation
import Target

/// What the app has looked up about the target's name. Each view asks when it is first opened for
/// a target, and again when pulled down.
@MainActor @Observable
final class LookupStore {
    static let shared = LookupStore()

    struct Address: Equatable {
        /// Nil when the lookup went unanswered.
        var forward: Forward?
        /// The name each address gives itself, once asked.
        var names: [String: String] = [:]
    }

    struct Domain: Equatable {
        var zone: Zone.Found
        var registration: RegistrationReading?
        var servers: [NameServerReading]?
        /// In the order shown; nil while asking.
        var records: [Row]?
        var texts: DNSAnswer?

        struct Row: Equatable { var type: RecordType; var answer: DNSAnswer }
    }

    struct Email: Equatable {
        var domain: String
        var route: MailRoute?
        var receiving: [Receiving]?
        var reach: MailReach?
        var sending: SendingReading?
        var spf: Read<SPF>?
        var dmarc: DMARC.Reading?
        var keys: Read<[DKIMKey]>?
        /// Selectors the person typed that no key was found under.
        var missed: [String] = []

        struct Receiving: Equatable { var server: MailRoute.Server; var reading: MailServerReading }
    }

    /// An answer, or that none came.
    enum Read<T: Equatable & Sendable>: Equatable, Sendable {
        case read(T), unanswered
        init(_ value: T?) { self = value.map(Read.read) ?? .unanswered }
        var value: T? { if case .read(let v) = self { v } else { nil } }
    }

    private(set) var address: Address?
    private(set) var domain: Domain?
    private(set) var email: Email?
    @ObservationIgnored private var hosts: (address: String?, domain: String?, email: String?)

    /// The name to look up; nil for an address or a host on the person's own network.
    static func name(_ target: PingTarget) -> String? {
        target.isLocal || !target.host.contains(where: \.isLetter) || target.host.contains(":") ? nil : target.host
    }

    /// Pulled down: the open view's lookups again.
    func reload(_ view: TargetView, _ target: PingTarget, address: String?) async {
        // Its own task: a refresh is cancelled when the view it is on redraws.
        await Task {
            switch view {
            case .connection: if !target.isLocal { await loadAddress(target.host, again: true) }
            case .domain: if let host = Self.name(target) { await loadDomain(host, again: true) }
            case .email: if let host = Self.name(target) { await loadEmail(host, again: true) }
            case .services: await ServiceStore.shared.again(target, address: address)
            }
        }.value
    }

    func loadAddress(_ host: String, again: Bool = false) async {
        guard again || hosts.address != host else { return }
        hosts.address = host
        address = nil
        let isName = host.contains(where: \.isLetter) && !host.contains(":")
        var found = Address()
        if isName {
            async let v4 = LookupSockets.ask(host, .a)
            async let v6 = LookupSockets.ask(host, .aaaa)
            let answers = await [v4, v6]
            guard hosts.address == host else { return }
            if answers.contains(where: { $0 != .failed }) { found.forward = Forward(host, answers.flatMap(\.records)) }
        } else {
            found.forward = Forward(host, [])
        }
        address = found
        for a in isName ? Array((found.forward?.addresses ?? []).prefix(8)) : [host] {
            let name = await LookupSockets.reverse(a)
            guard hosts.address == host else { return }
            address?.names[a] = name ?? ""
        }
    }

    func loadDomain(_ host: String, again: Bool = false) async {
        guard again || hosts.domain != host else { return }
        hosts.domain = host
        domain = nil
        let ask = LookupSockets.ask
        let zone = await Zone.find(host, ask: ask)
        guard hosts.domain == host else { return }
        domain = Domain(zone: zone)
        guard case .zone(let name) = zone else { return }
        func set(_ change: (inout Domain) -> Void) {
            guard hosts.domain == host, var d = domain else { return }
            change(&d)
            domain = d
        }
        let registration = Task {
            let r = await LookupSockets.registration(name)
            set { $0.registration = r }
        }
        let servers = Task {
            let names = await ask(name, .ns).records.compactMap { if case .host(let h) = $0.value, $0.type == .ns { h } else { nil } }
            let readings = await Self.each(names.sorted()) { await LookupSockets.nameServer($0, zone: name) }
            set { $0.servers = readings }
        }
        let records = Task {
            let types: [RecordType] = [.a, .aaaa, .mx, .caa, .soa]
            let rows = await Self.each(types) { Domain.Row(type: $0, answer: await ask(name, $0)) }
            set { $0.records = rows }
        }
        let texts = Task {
            let t = await ask(name, .txt)
            set { $0.texts = t }
        }
        for t in [registration, servers, records, texts] { await t.value }
    }

    func loadEmail(_ host: String, again: Bool = false) async {
        guard again || hosts.email != host else { return }
        hosts.email = host
        email = nil
        let ask = LookupSockets.ask
        // `www.example.com` takes no mail itself; its domain does.
        var name = host
        var route = await MailRoute.read(host, ask: ask)
        if route == .itself, case .zone(let zone) = await Zone.find(host, ask: ask), zone != host {
            name = zone
            route = await MailRoute.read(zone, ask: ask)
        }
        guard hosts.email == host else { return }
        email = Email(domain: name, route: route)
        func set(_ change: (inout Email) -> Void) {
            guard hosts.email == host, var e = email else { return }
            change(&e)
            email = e
        }
        let mailDomain = name, mailRoute = route
        let receiving = Task {
            let servers: [MailRoute.Server] = switch mailRoute {
            case .servers(let s): s
            case .itself: [MailRoute.Server(host: mailDomain, preference: 0)]
            case .refused, .unanswered: []
            }
            let read = await Self.each(servers) { Email.Receiving(server: $0, reading: await LookupSockets.receivingServer($0.host)) }
            let up = MailReach.judge(read.map(\.reading), control: false)
            let reach = read.isEmpty ? nil
                : up == .networkBlocks ? MailReach.judge(read.map(\.reading), control: await LookupSockets.port25Open()) : up
            set { $0.receiving = read; $0.reach = reach }
        }
        let sending = Task {
            var s = SendingReading.none
            if mailRoute != .refused {
                let candidates = await SendingServer.candidates(mailDomain, route: mailRoute, ask: ask)
                s = await SendingReading.first(of: candidates) { await LookupSockets.sendingServer($0) }
            }
            let result = s
            set { $0.sending = result }
        }
        let spf = Task {
            let s = await SPF.read(mailDomain, ask: ask)
            set { $0.spf = Read(s) }
        }
        let dmarc = Task {
            let d = await DMARC.read(mailDomain, ask: ask)
            set { $0.dmarc = d }
        }
        let keys = Task {
            let k = await DKIMKey.find(mailDomain, nonsense: Self.nonsense(), ask: ask)
            set { $0.keys = Read(k) }
        }
        for t in [receiving, sending, spf, dmarc, keys] { await t.value }
    }

    /// Looks for a DKIM key under a selector the person typed.
    func find(selector: String) async {
        guard DKIMKey.isSelector(selector), let name = email?.domain else { return }
        let found = await DKIMKey.find(name, selectors: [selector], nonsense: Self.nonsense(), ask: LookupSockets.ask)
        guard var e = email, e.domain == name, let found else { return }
        var keys = e.keys?.value ?? []
        if let key = found.first {
            if !keys.contains(key) { keys.append(key) }
            e.keys = .read(keys)
        } else if !e.missed.contains(selector) {
            e.missed.append(selector)
        }
        email = e
    }

    private static func nonsense() -> String { String((0..<12).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }) }

    /// `body` of every item at once, in the items' order.
    private nonisolated static func each<T: Sendable, R: Sendable>(_ items: [T], _ body: @escaping @Sendable (T) async -> R) async -> [R] {
        await withTaskGroup(of: (Int, R).self) { group in
            for (i, item) in items.enumerated() { group.addTask { (i, await body(item)) } }
            var out = [R?](repeating: nil, count: items.count)
            for await (i, r) in group { out[i] = r }
            return out.compactMap { $0 }
        }
    }

    /// Screenshots only: a domain whose registration lists an old name server, and email anyone can spoof.
    func preview() {
        func record(_ type: RecordType, _ value: Record.Value) -> Record { Record(name: "example.com", type: type, ttl: 300, value: value) }
        address = Address(forward: Forward("shop.example.com", [
            Record(name: "shop.example.com", type: .cname, ttl: 300, value: .host("shops.cdn.example.net")),
            Record(name: "shops.cdn.example.net", type: .a, ttl: 60, value: .address("192.0.2.10")),
            Record(name: "shops.cdn.example.net", type: .a, ttl: 60, value: .address("192.0.2.11")),
            Record(name: "shops.cdn.example.net", type: .aaaa, ttl: 60, value: .address("2001:db8::10")),
        ]), names: ["192.0.2.10": "edge-10.cdn.example.net", "192.0.2.11": "edge-11.cdn.example.net", "2001:db8::10": ""])
        let registration = Registration(
            registrar: "Example Registrar, Inc.", registered: Date(timeIntervalSince1970: 808_358_400),
            expires: Date(timeIntervalSince1970: 1_818_115_200),
            nameServers: ["ns1.example.net", "ns2.example.net", "ns-old.example.org"], status: ["client transfer prohibited"])
        let spf = "v=spf1 ptr include:_spf.google.com include:servers.mcsv.net ~all"
        domain = Domain(
            zone: .zone("example.com"), registration: .found(registration),
            servers: [.init(host: "ns1.example.net", outcome: .answered(ms: 12, serial: 2_026_121_401)),
                      .init(host: "ns2.example.net", outcome: .answered(ms: 19, serial: 2_026_121_401)),
                      .init(host: "ns3.example.net", outcome: .silent)],
            records: [.init(type: .a, answer: .records([record(.a, .address("192.0.2.80"))])), .init(type: .aaaa, answer: .none),
                      .init(type: .mx, answer: .records([record(.mx, .mail(preference: 10, host: "mx1.example.com")),
                                                        record(.mx, .mail(preference: 20, host: "mx2.example.com"))])),
                      .init(type: .caa, answer: .records([record(.caa, .issuer(tag: "issue", value: "letsencrypt.org"))])),
                      .init(type: .soa, answer: .records([record(.soa, .authority(primary: "ns1.example.net", serial: 2_026_121_401))]))],
            texts: .records([spf, "google-site-verification=4ibFUgB-wXLQ_S7vsXVomSTVamuOXBiVAzpR5IZ87D0", "MS=ms74839201"].map { record(.txt, .text($0)) }))
        let smtp = SendingServer(host: "smtp.example.com", port: 465, security: .tls, source: .published)
        var email = Email(domain: "example.com", route: .servers([.init(host: "mx1.example.com", preference: 10), .init(host: "mx2.example.com", preference: 20)]))
        email.receiving = [.init(server: .init(host: "mx1.example.com", preference: 10), reading: .greeted(ms: 31, encrypts: true)),
                           .init(server: .init(host: "mx2.example.com", preference: 20), reading: .greeted(ms: 44, encrypts: true))]
        email.reach = .allAnswer
        email.sending = .secure(smtp, ms: 86)
        self.email = email
        hosts = ("shop.example.com", "shop.example.com", "shop.example.com")
        Task {
            // The rules read these from a table, as in their tests, so the picture can't claim what they wouldn't.
            let ask: Ask = { name, _ in
                let text: String? = switch name {
                case "example.com": spf
                case "_spf.google.com", "servers.mcsv.net": "v=spf1 ip4:192.0.2.0/24 ~all"
                case "_dmarc.example.com": "v=DMARC1; p=none; rua=mailto:dmarc@example.com"
                case "google._domainkey.example.com", "k1._domainkey.example.com": "v=DKIM1; k=rsa; p=MIGf"
                default: nil
                }
                return text.map { .records([Record(name: name, type: .txt, ttl: 300, value: .text($0))]) } ?? .none
            }
            self.email?.spf = Read(await SPF.read("example.com", ask: ask))
            self.email?.dmarc = await DMARC.read("example.com", ask: ask)
            self.email?.keys = Read(await DKIMKey.find("example.com", nonsense: "zz", ask: ask))
        }
    }
}
#endif
