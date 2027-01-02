#if os(iOS)
import CertificateNames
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
        /// Who holds the first address. The targets that come with the app are named already.
        var owner: OwnerReading?
    }

    /// A target that is an address, or a name on the person's own network: no domain, but a few of
    /// the same questions.
    struct Place: Equatable {
        /// Empty when it has none; nil while asking, and for a name.
        var reverse: String?
        /// Nil while asking, and on the person's own network.
        var owner: OwnerReading?
        var certificate: CertificateReading?
    }

    /// Whether the address itself takes mail.
    struct Mail: Equatable {
        var reading: MailServerReading
        /// Nothing answered, and neither did a mail server known to be up.
        var blocked: Bool
    }

    struct Domain: Equatable {
        var zone: Zone.Found
        var registration: RegistrationReading?
        /// Who to reach about it; empty when none is public.
        var contacts: Read<[Contact]>?
        var servers: [NameServerReading]?
        /// In the order shown; nil while asking.
        var records: [Row]?
        var texts: DNSAnswer?
        var certificate: CertificateReading?
        /// The typed name's own records, where it isn't the domain itself.
        var own: [Row]?
        var dnssec: DNSSEC?
        /// What public resolvers say; empty when the name servers didn't.
        var spread: [Spread]?
        var backers = Backers()
        /// Hostnames that public certificates name; nil while asking.
        var names: Read<CertificateNames>?
        /// The services it publishes.
        var services: ServiceRecord.Reading?
        /// Every name found at or under it; nil until each source has been read, so no row moves.
        var hostnames: [Hostname]?
        /// How many of them are shown, and so checked.
        var shown = Liveness.atATime
        /// Of those shown, by name; absent while asking.
        var answers: [String: Liveness.Answer] = [:]
        /// What its front page says it was made with.
        var page: PageReading?

        /// The companies behind it; each nil while asking.
        struct Backers: Equatable {
            /// Empty when the name has none.
            var addresses: [String]?
            /// Of the first address.
            var owner: OwnerReading?
            var web: WebHost?
            var route: MailRoute?
            var mail: MailHost?
        }

        struct Row: Equatable { var type: RecordType; var answer: DNSAnswer }

        /// Nil until all it speaks of is in. `host` is the name typed.
        func headline(host: String, now: Date) -> Headline? {
            guard case .zone(let name) = zone, let registration, let servers, let certificate, let dnssec else { return nil }
            return .domain(name, registration: registration, servers: servers, certificate: certificate, dnssec: dnssec, host: host, now: now)
        }
    }

    struct Email: Equatable {
        var domain: String
        var route: MailRoute?
        var receiving: [Receiving]?
        var reach: MailReach?
        var sending: SendingReading?
        var spf: Read<SPF>?
        /// Nil until its includes have been followed, which takes longer than judging the record.
        var senders: SPFSenders?
        var dmarc: DMARC.Reading?
        var keys: Read<[DKIMKey]>?
        /// Selectors the person typed that no key was found under.
        var missed: [String] = []
        var policy: MTASTS.Reading?
        var reports: TLSReports?
        var bimi: BIMI.Reading?

        var headline: Headline? {
            guard let route, receiving != nil, let sending, let spf, let dmarc, let policy, let bimi else { return nil }
            return .email(domain, route: route, reach: reach, sending: sending, spf: spf.value, dmarc: dmarc, policy: policy, bimi: bimi)
        }

        struct Receiving: Equatable { var server: MailRoute.Server; var reading: MailServerReading }
    }

    /// An answer, or that none came.
    enum Read<T: Equatable & Sendable>: Equatable, Sendable {
        case read(T), unanswered
        init(_ value: T?) { self = value.map(Read.read) ?? .unanswered }
        var value: T? { if case .read(let v) = self { v } else { nil } }
    }

    /// The domain a subdomain is in.
    struct Above: Equatable {
        let host: String
        /// Nil while asking, and when there is none.
        var domain: String?
        var asking = true
    }

    private(set) var above: Above?
    private(set) var address: Address?
    private(set) var domain: Domain?
    private(set) var email: Email?
    private(set) var place: Place?
    private(set) var mail: Mail?
    /// The names being asked about. Another target, or more names, ends it.
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var hosts: (address: String?, domain: String?, email: String?, place: String?, mail: String?)

    /// The name to look up; nil for an address or a host on the person's own network.
    static func name(_ target: PingTarget) -> String? {
        target.isLocal || !target.host.contains(where: \.isLetter) || target.host.contains(":") ? nil : target.host
    }

    /// Where its certificate is: the port of an `https` link, else 443.
    static func webPort(_ target: PingTarget) -> UInt16 {
        target.web == .https ? target.port.flatMap(UInt16.init(exactly:)) ?? 443 : 443
    }

    /// The router is known only as the way out, so there is no address to ask.
    static func isPlace(_ target: PingTarget) -> Bool { name(target) == nil && target != .router }

    /// Pulled down: the open view's lookups again.
    func reload(_ view: TargetView, _ target: PingTarget, address: String?) async {
        // Its own task: a refresh is cancelled when the view it is on redraws.
        await Task {
            async let above: Void = loadAbove(target, again: true)
            switch view {
            case .connection: if !target.isLocal { await loadAddress(target.host, again: true) }
            case .domain: if let host = Self.name(target) { await loadDomain(host, port: Self.webPort(target), again: true) } else { await loadPlace(target, again: true) }
            case .email: if let host = Self.name(target) { await loadEmail(host, again: true) } else { await loadMail(target, again: true) }
            case .services: await ServiceStore.shared.again(target, address: address)
            }
            await above
        }.value
    }

    func loadAbove(_ target: PingTarget, again: Bool = false) async {
        guard !target.isPreset, let host = Self.name(target), Zone.canHaveAbove(host), again || above?.host != host else { return }
        // Asked again, the last answer stays up meanwhile, so nothing on screen moves.
        if above?.host != host { above = Above(host: host) }
        let domain = await LookupLog.$scope.withValue(.init("Connection", host)) { await Zone.above(host, ask: LookupSockets.ask) }
        guard above?.host == host else { return }
        above = Above(host: host, domain: domain, asking: false)
    }

    func loadAddress(_ host: String, again: Bool = false) async {
        await LookupLog.$scope.withValue(.init("Connection", host)) { await lookUpAddress(host, again: again) }
    }

    private func lookUpAddress(_ host: String, again: Bool) async {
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
        let first = isName ? found.forward?.addresses.first : host
        let owner = Task {
            // Opening the app on a preset asks no registry (spec rules/domain.md).
            guard let first, !PingTarget.presets.contains(where: { $0.host == host }) else { return }
            let o = await LookupSockets.owner(first)
            if hosts.address == host { address?.owner = o }
        }
        for a in isName ? Array((found.forward?.addresses ?? []).prefix(8)) : [host] {
            let name = await LookupSockets.reverse(a)
            guard hosts.address == host else { return }
            address?.names[a] = name ?? ""
        }
        await owner.value
    }

    func loadPlace(_ target: PingTarget, again: Bool = false) async {
        await LookupLog.$scope.withValue(.init("Domain", target.host)) { await lookUpPlace(target, again: again) }
    }

    private func lookUpPlace(_ target: PingTarget, again: Bool) async {
        let key = target.text
        guard again || hosts.place != key else { return }
        hosts.place = key
        place = Place()
        func set(_ change: (inout Place) -> Void) {
            guard hosts.place == key, var p = place else { return }
            change(&p)
            place = p
        }
        let isAddress = !target.host.contains(where: \.isLetter) || target.host.contains(":")
        let reverse = Task {
            guard isAddress else { return }
            let name = await LookupSockets.reverse(target.host)
            set { $0.reverse = name ?? "" }
        }
        let owner = Task {
            guard !target.isLocal else { return }
            let o = await LookupSockets.owner(target.host)
            set { $0.owner = o }
        }
        let certificate = Task {
            let c = await LookupSockets.certificate(target.host, port: Self.webPort(target))
            set { $0.certificate = c }
        }
        for t in [reverse, owner, certificate] { await t.value }
    }

    func loadMail(_ target: PingTarget, again: Bool = false) async {
        await LookupLog.$scope.withValue(.init("Email", target.host)) { await lookUpMail(target, again: again) }
    }

    private func lookUpMail(_ target: PingTarget, again: Bool) async {
        guard again || hosts.mail != target.host else { return }
        hosts.mail = target.host
        mail = nil
        let reading = await LookupSockets.receivingServer(target.host)
        var blocked = false
        // A refusal came from the host, so the port isn't blocked on the way.
        if reading == .silent, !target.isLocal { blocked = await !LookupSockets.port25Open() }
        guard hosts.mail == target.host else { return }
        mail = Mail(reading: reading, blocked: blocked)
    }

    func loadDomain(_ host: String, port: UInt16, again: Bool = false) async {
        await LookupLog.$scope.withValue(.init("Domain", host)) { await lookUpDomain(host, port: port, again: again) }
    }

    private func lookUpDomain(_ host: String, port: UInt16, again: Bool) async {
        let key = "\(host):\(port)"
        guard again || hosts.domain != key else { return }
        hosts.domain = key
        checking?.cancel()
        domain = nil
        let ask = LookupSockets.ask
        let zone = await Zone.find(host, ask: ask)
        guard hosts.domain == key else { return }
        domain = Domain(zone: zone)
        guard case .zone(let name) = zone else { return }
        func set(_ change: (inout Domain) -> Void) {
            guard hosts.domain == key, var d = domain else { return }
            change(&d)
            domain = d
        }
        let registration = Task {
            let r = await LookupSockets.registration(name)
            set { $0.registration = r }
            guard case .found(let found) = r else { return }
            let c = await LookupSockets.contacts(found)
            set { $0.contacts = Read(c) }
        }
        let servers = Task {
            let names = Set(await ask(name, .ns).records.compactMap { if case .host(let h) = $0.value, $0.type == .ns, !h.isEmpty { h } else { nil } }).sorted().prefix(mostServers)
            let readings = await Self.each(Array(names)) { await LookupSockets.nameServer($0, zone: name) }
            set { $0.servers = readings }
            let spread = await Spread.read(host, servers: Array(names), exchange: LookupSockets.exchange)
            set { $0.spread = spread ?? [] }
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
        let certificate = Task {
            let c = await LookupSockets.certificate(host, port: port)
            set { $0.certificate = c }
        }
        let own = Task {
            guard host != name else { return }
            let rows = await Self.each([RecordType.cname, .a, .aaaa, .mx, .txt]) { Domain.Row(type: $0, answer: await ask(host, $0)) }
            // Every name is expected to have an address; the rest are shown where there are any.
            set { $0.own = rows.filter { row in row.type == .a || row.type == .aaaa || row.answer.records.contains { $0.type == row.type } } }
        }
        let dnssec = Task {
            let d = await DNSSEC.read(name, exchange: LookupSockets.exchange)
            set { $0.dnssec = d }
        }
        let web = Task {
            async let v4 = ask(host, .a)
            async let v6 = ask(host, .aaaa)
            async let headers = LookupSockets.headers(host, port: port)
            let forward = await Forward(host, v4.records + v6.records)
            set { $0.backers.addresses = forward.addresses }
            guard let first = forward.addresses.first else { return }
            let owner = await LookupSockets.owner(first)
            set { $0.backers.owner = owner }
            let network: NetworkOwner? = if case .found(let o) = owner { o } else { nil }
            let found = await WebHost(chain: forward.chain, headers: headers, owner: network)
            set { $0.backers.web = found }
        }
        let names = Task {
            let n = await CertificateIndex.names(under: name)
            set { $0.names = Read(n) }
        }
        let page = Task {
            let p = await LookupSockets.page(host, port: port)
            set { $0.page = p }
        }
        let mail = Task {
            var name = name
            var route = await MailRoute.read(name, ask: ask)
            // `www` can be a zone of its own, with the mail at the domain above it.
            if route == .itself, let dot = name.firstIndex(of: "."), case .zone(let above) = await Zone.find(String(name[name.index(after: dot)...]), ask: ask) {
                let higher = await MailRoute.read(above, ask: ask)
                if case .servers = higher { (name, route) = (above, higher) }
            }
            guard case .servers(let s) = route else {
                let none = route
                return set { $0.backers.route = none }
            }
            let settled = route
            let domain = name
            async let texts = ask(domain, .txt)
            async let discover = ask("autodiscover.\(domain)", .cname)
            let leads = await discover.records.lazy.compactMap { if case .host(let h) = $0.value { h } else { nil } }.first
            let host = await MailHost(servers: s.map(\.host), zone: domain, spf: texts.texts.first { $0.lowercased().hasPrefix("v=spf1 ") }, autodiscover: leads)
            set { $0.backers.route = settled; $0.backers.mail = host }
        }
        let services = Task {
            let s = await ServiceRecord.read(name, nonsense: Self.nonsense(), ask: ask)
            set { $0.services = s }
        }
        let hostnames = Task {
            async let mail = ask(host, .mx)
            async let servers = ask(name, .ns)
            async let v4 = ask(host, .a)
            async let v6 = ask(host, .aaaa)
            let chain = await Forward(host, v4.records + v6.records).chain.dropFirst()
            let mx = await mail.records, ns = await servers.records
            for t in [names, certificate, records, services] { await t.value }
            guard hosts.domain == key, let d = domain else { return }
            func named(_ records: [Record]) -> [String] {
                records.compactMap { r in
                    switch r.value {
                    case .host(let h) where r.type == .ns: h
                    case .mail(_, let h): h
                    default: nil
                    }
                }
            }
            let site: [String] = if case .found(let c, _)? = d.certificate { c.names } else { [] }
            let all = Hostname.all(under: name, [
                .siteCertificate: site, .certificate: d.names?.value?.names.map(\.name) ?? [],
                .mailServer: named(mx + (d.records ?? []).flatMap(\.answer.records)), .nameServer: named(ns),
                .alias: Array(chain), .service: d.services?.services.flatMap(\.servers).map(\.host) ?? [],
            ])
            set { $0.hostnames = all }
            await checkHostnames(key, zone: name)
        }
        for t in [registration, servers, records, texts, certificate, own, dnssec, names, web, page, mail, services, hostnames] { await t.value }
    }

    /// Shows the next names, and asks public DNS about them.
    func moreHostnames() async {
        guard let key = hosts.domain, case .zone(let zone)? = domain?.zone else { return }
        domain?.shown += Liveness.atATime
        await LookupLog.$scope.withValue(.init("Domain", zone)) { await checkHostnames(key, zone: zone) }
    }

    private func checkHostnames(_ key: String, zone: String) async {
        checking?.cancel()
        let task = Task {
            guard hosts.domain == key, let d = domain else { return }
            let names = (d.hostnames ?? []).prefix(d.shown).filter { !$0.isPattern && d.answers[$0.name] == nil }.map(\.name)
            guard !names.isEmpty else { return }
            let sent = LookupLog.send("\(names.count) hostnames under \(zone), asked of public resolvers")
            await Liveness.read(names, zone: zone, nonsense: { (0..<Liveness.madeUp).map { _ in LookupStore.nonsense() } }, exchange: LookupSockets.quick) { name, answer in
                await self.found(name, answer, key)
            }
            sent?.reply(hosts.domain == key ? names.map(said).joined(separator: "\n") : "Stopped")
        }
        checking = task
        await task.value
    }

    /// For the log: its state, alias and addresses.
    private func said(_ name: String) -> String {
        guard let answer = domain?.answers[name] else { return "\(name): -" }
        let alias = answer.alias.map { ["alias \($0)"] } ?? []
        return "\(name): " + (["\(answer.state)"] + alias + answer.addresses).joined(separator: " ")
    }

    private func found(_ name: String, _ answer: Liveness.Answer, _ key: String) {
        if hosts.domain == key { domain?.answers[name] = answer }
    }

    func loadEmail(_ host: String, again: Bool = false) async {
        await LookupLog.$scope.withValue(.init("Email", host)) { await lookUpEmail(host, again: again) }
    }

    private func lookUpEmail(_ host: String, again: Bool) async {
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
            guard let record = s?.record else { return }
            let all = await SPFSenders.read(mailDomain, record: record, ask: ask)
            set { $0.senders = all }
        }
        let dmarc = Task {
            let d = await DMARC.read(mailDomain, ask: ask)
            set { $0.dmarc = d }
            // Whether inboxes show a logo depends on DMARC.
            let b = await BIMI.read(mailDomain, dmarc: d, now: Date(), ask: ask, tools: LookupSockets.bimi)
            set { $0.bimi = b }
        }
        let keys = Task {
            let k = await DKIMKey.find(mailDomain, nonsense: Self.nonsense(), ask: ask)
            set { $0.keys = Read(k) }
        }
        let policy = Task {
            let hosts: [String] = if case .servers(let s) = mailRoute { s.map(\.host) } else { [mailDomain] }
            let p = await MTASTS.read(mailDomain, mail: hosts, ask: ask) { await LookupSockets.policy($0) }
            set { $0.policy = p }
        }
        let reports = Task {
            let r = await TLSReports.read(mailDomain, ask: ask)
            set { $0.reports = r }
        }
        for t in [receiving, sending, spf, dmarc, keys, policy, reports] { await t.value }
    }

    /// Looks for a DKIM key under a selector the person typed.
    func find(selector: String) async {
        guard DKIMKey.isSelector(selector), let name = email?.domain else { return }
        let found = await LookupLog.$scope.withValue(.init("Email", hosts.email ?? name)) {
            await DKIMKey.find(name, selectors: [selector], nonsense: Self.nonsense(), ask: LookupSockets.ask)
        }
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

    private nonisolated static func nonsense() -> String { String((0..<12).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }) }

    /// `body` of every item at once, in the items' order.
    private nonisolated static func each<T: Sendable, R: Sendable>(_ items: [T], _ body: @escaping @Sendable (T) async -> R) async -> [R] {
        await withTaskGroup(of: (Int, R).self) { group in
            for (i, item) in items.enumerated() { group.addTask { (i, await body(item)) } }
            var out = [R?](repeating: nil, count: items.count)
            for await (i, r) in group { out[i] = r }
            return out.compactMap { $0 }
        }
    }

    /// What each view shows of `target`, field by field, for the debug report. Every wording on screen follows from these.
    func outline(_ target: PingTarget, now: Date) -> [(view: String, text: String)] {
        let host = target.host
        func text(_ headline: Headline?, _ value: Any) -> String {
            (headline.map { "  \"\($0.title.printable(300)). \($0.note.printable(600, lines: 1))\"\n" } ?? "") + Outline.text(value)
        }
        var out: [(view: String, text: String)] = []
        if let address, hosts.address == host { out.append(("Connection", text(nil, address))) }
        if let domain, hosts.domain == "\(host):\(Self.webPort(target))" { out.append(("Domain", text(domain.headline(host: host, now: now), domain))) }
        if let place, hosts.place == target.text { out.append(("Domain", text(nil, place))) }
        if let email, hosts.email == host { out.append(("Email", text(email.headline, email))) }
        if let mail, hosts.mail == host { out.append(("Email", text(nil, mail))) }
        if let sweep = ServiceStore.shared.sweep(of: target) { out.append(("Services", text(sweep.headline(target.name), sweep))) }
        return out
    }

    #if DEBUG
    /// Screenshots only.
    func previewHostile(now: Date) {
        above = Above(host: Hostile.host, domain: Hostile.host, asking: false)
        address = Hostile.address(now)
        domain = Hostile.domain(now)
        email = Hostile.email()
        Task { self.email = await Hostile.answers(Hostile.email()) }
    }

    /// Screenshots only: a domain whose registration lists an old name server, and a From address anyone can forge.
    func preview(now: Date) {
        let owner = NetworkOwner(rdap: Data(#"""
        {"objectClassName":"ip network","name":"EXAMPLE-NET","country":"US","startAddress":"192.0.2.0","endAddress":"192.0.2.255",
         "entities":[{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","Example Hosting, Inc."],["kind",{},"text","org"]]]}]}
        """#.utf8))!
        func certificate(_ subject: String) -> CertificateReading {
            .found(Certificate(subject: subject, issuer: "Example CA R1", names: ["shop.example.com", "www.example.com"], starts: now - 30 * 86400, expires: now + 60 * 86400,
                               trusted: true, named: true, now: now), ms: 38)
        }
        func record(_ type: RecordType, _ value: Record.Value) -> Record { Record(name: "example.com", type: type, ttl: 300, value: value) }
        above = Above(host: "shop.example.com", domain: "example.com", asking: false)
        address = Address(forward: Forward("shop.example.com", [
            Record(name: "shop.example.com", type: .cname, ttl: 300, value: .host("shops.cdn.example.net")),
            Record(name: "shops.cdn.example.net", type: .a, ttl: 60, value: .address("192.0.2.10")),
            Record(name: "shops.cdn.example.net", type: .a, ttl: 60, value: .address("192.0.2.11")),
            Record(name: "shops.cdn.example.net", type: .aaaa, ttl: 60, value: .address("2001:db8::10")),
        ]), names: ["192.0.2.10": "edge-10.cdn.example.net", "192.0.2.11": "edge-11.cdn.example.net", "2001:db8::10": ""],
        owner: .found(owner))
        let registration = Registration(
            registrar: "Example Registrar, Inc.", registered: Date(timeIntervalSince1970: 808_358_400),
            expires: Date(timeIntervalSince1970: 1_818_115_200),
            nameServers: ["ns1.example.net", "ns2.example.net", "ns-old.example.org"], status: ["client transfer prohibited"])
        let spf = "v=spf1 ptr include:_spf.google.com include:servers.mcsv.net ~all"
        domain = Domain(
            zone: .zone("example.com"), registration: .found(registration),
            contacts: .read(Contact.read(rdap: Data(#"""
            {"entities":[{"roles":["registrant","administrative"],"vcardArray":["vcard",[["fn",{},"text","Example Shop, Inc."],["email",{},"text","domains@example.com"],
             ["tel",{"type":"voice"},"uri","tel:+1.2025550100"],["adr",{"cc":"US"},"text",["","","1 Example Street","Springfield","NY","10001",""]]]]}]}
            """#.utf8))),
            servers: [.init(host: "ns1.example.net", outcome: .answered(ms: 12, serial: 2_026_121_401)),
                      .init(host: "ns2.example.net", outcome: .answered(ms: 19, serial: 2_026_121_401)),
                      .init(host: "ns3.example.net", outcome: .silent)],
            records: [.init(type: .a, answer: .records([record(.a, .address("192.0.2.80"))])), .init(type: .aaaa, answer: .none),
                      .init(type: .mx, answer: .records([record(.mx, .mail(preference: 10, host: "mx1.example.com")),
                                                        record(.mx, .mail(preference: 20, host: "mx2.example.com"))])),
                      .init(type: .caa, answer: .records([record(.caa, .issuer(tag: "issue", value: "letsencrypt.org"))])),
                      .init(type: .soa, answer: .records([record(.soa, .authority(primary: "ns1.example.net", serial: 2_026_121_401))]))],
            texts: .records([spf, "google-site-verification=4ibFUgB-wXLQ_S7vsXVomSTVamuOXBiVAzpR5IZ87D0", "MS=ms74839201",
                             "stripe-verification=00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff", "docusign=00000000-1111-2222-3333-444444444444",
                             "atlassian-domain-verification=ExampleExampleExampleExampleExampleExampleExampleExample", "example-token-nobody-knows"].map { record(.txt, .text($0)) }),
            certificate: certificate("shop.example.com"),
            own: [.init(type: .cname, answer: .records([record(.cname, .host("shops.cdn.example.net"))])),
                  .init(type: .a, answer: .records([record(.a, .address("192.0.2.10")), record(.a, .address("192.0.2.11"))])),
                  .init(type: .aaaa, answer: .records([record(.aaaa, .address("2001:db8::10"))]))],
            dnssec: .signed,
            spread: [.init(resolver: PublicResolver.all[0], outcome: .pool),
                     .init(resolver: PublicResolver.all[1], outcome: .different([
                         .init(type: .aaaa, resolver: (1...8).map { "2001:db8:a:\($0)00::10" }, servers: (1...8).map { "2001:db8:b:\($0)00::10" }, ttl: 240)]))])
        domain?.backers = Domain.Backers(
            addresses: ["192.0.2.10", "192.0.2.11"], owner: .found(owner),
            web: WebHost(chain: ["shop.example.com", "shops.myshopify.com"], headers: ["cf-ray": "a704db1bf93d0aa9-IAD"], owner: nil),
            route: .servers([]),
            mail: MailHost(servers: ["mxa-00000001.gslb.pphosted.com"], zone: "example.com", spf: spf, autodiscover: nil))
        let today = Int(now.timeIntervalSince1970 / 86_400)
        domain?.names = .read(CertificateNames(names: [("example.com", -30, 90), ("*.example.com", -12, 90), ("mail.example.com", -200, 199), ("shop.example.com", -30, 90), ("staging.shop.example.com", -95, 90), ("vpn.example.com", -8, 6)].map { name, created, lasts in
            .init(name: name, organization: "Example Trust Services", issuer: "Example CA R1", created: today + created, expires: today + created + lasts)
        } + [CertificateNames.Name(name: "wiki.example.com", organization: "", issuer: "", created: 0, expires: today - 40),
             CertificateNames.Name(name: "old.apps.example.com", organization: "Example Trust Services", issuer: "Example CA R1", created: today - 60, expires: today + 30)], more: false))
        let services: [(String, [(String, UInt16)])] = [
            ("_sipfederationtls._tcp", [("sipfed.online.lync.com", 5061)]), ("_autodiscover._tcp", [("autodiscover.example.com", 443)]), ("_submission._tcp", []),
            ("_imaps._tcp", [("imap1.example.com", 993), ("imap2.example.com", 993)]), ("_ldap._tcp.dc._msdcs", [("dc1.example.com", 389)]),
        ]
        domain?.services = .init(services: services.map { name, servers in
            ServiceRecord(title: ServiceRecord.common.first { $0.name == name }?.title ?? name, name: name, servers: servers.map { .init(host: $0.0, port: $0.1) })
        }, unanswered: 1)
        let all = Hostname.all(under: "example.com", [
            .siteCertificate: ["shop.example.com", "www.example.com"], .certificate: domain?.names?.value?.names.map(\.name) ?? [], .mailServer: ["mx1.example.com", "mx2.example.com"],
            .service: domain?.services?.services.flatMap(\.servers).map(\.host) ?? [],
        ])
        domain?.hostnames = all
        let others: [String: Liveness.Answer] = [
            "old.apps.example.com": .init(.everyName(parent: "apps.example.com"), addresses: ["192.0.2.60"]),
            "staging.shop.example.com": .init(.absent), "vpn.example.com": .init(.absent), "dc1.example.com": .init(.absent),
            "wiki.example.com": .init(.noAddress, alias: "example.wiki-host.example.net"),
            "shop.example.com": .init(.live, alias: "shops.cdn.example.net", addresses: ["192.0.2.10", "192.0.2.11", "2001:db8::10"]),
            "autodiscover.example.com": .init(.live, alias: "autodiscover.outlook.com", addresses: (1...4).map { "198.51.100.\($0)" } + (1...4).map { "2001:db8:40::\($0)" }),
        ]
        // One is still being asked about.
        for h in all where !h.isPattern && h.name != "www.example.com" { domain?.answers[h.name] = others[h.name] ?? .init(.live, addresses: ["192.0.2.80"]) }
        domain?.page = .read(BuiltWith(html: Data(#"""
        <meta name="generator" content="WordPress 7.1.5"><meta name="generator" content="WooCommerce 11.4.0">
        <script src="/wp-content/plugins/contact-form-7/includes/js/index.js"></script><script src="/wp-includes/js/jquery/jquery-3.7.1.min.js"></script>
        <div class="sm:flex md:flex lg:flex sm:p-2 md:p-4 lg:p-6 hover:underline focus:outline-none"></div>
        <script async src="https://www.googletagmanager.com/gtag/js?id=G-EXAMPLE"></script><script src="https://js.stripe.com/v3/"></script>
        <script src="https://static.hotjar.com/c/hotjar-1.js"></script><script src="https://cdn.cookielaw.org/scripttemplates/otSDKStub.js"></script>
        <script src="https://static.klaviyo.com/onsite/js/a.js"></script><script src="https://widget.trustpilot.com/bootstrap/v5/tp.min.js"></script>
        <link rel="stylesheet" href="/npm/swiper@11.2.0/swiper-bundle.min.css">
        """#.utf8), headers: ["x-powered-by": "PHP/8.4.2"], cookies: [], host: "www.shop.example.com"), host: "www.shop.example.com")
        place = Place(reverse: "one.one.one.one", owner: .found(owner), certificate: certificate("one.one.one.one"))
        mail = Mail(reading: .refused, blocked: false)
        let smtp = SendingServer(host: "smtp.example.com", port: 465, security: .tls, source: .published)
        var email = Email(domain: "example.com", route: .servers([.init(host: "mx1.example.com", preference: 10), .init(host: "mx2.example.com", preference: 20)]))
        email.receiving = [.init(server: .init(host: "mx1.example.com", preference: 10), reading: .greeted(ms: 31, encrypts: true)),
                           .init(server: .init(host: "mx2.example.com", preference: 20), reading: .greeted(ms: 44, encrypts: true))]
        email.reach = .allAnswer
        email.sending = .secure(smtp, ms: 86)
        email.reports = TLSReports.none
        self.email = email
        hosts = ("shop.example.com", "shop.example.com:443", "shop.example.com", Demo.resolver.text, Demo.resolver.host)
        Task {
            // The rules read these from a table, as in their tests, so the picture can't claim what they wouldn't.
            let ask: Ask = { name, _ in
                let text: String? = switch name {
                case "example.com": spf
                case "_spf.google.com": "v=spf1 ip4:192.0.2.0/25 ip4:198.51.100.0/24 ip6:2001:db8:4000::/36 ip6:2001:db8:4860::/48 ~all"
                case "servers.mcsv.net": "v=spf1 ip4:203.0.113.0/26 ip4:203.0.113.128/25 exists:%{i}._spf.example.net ?all"
                case "_mta-sts.example.com": "v=STSv1; id=20261201"
                case "default._bimi.example.com": PreviewLogo.record
                case "_dmarc.example.com": "v=DMARC1; p=none; rua=mailto:dmarc@example.com"
                case "google._domainkey.example.com", "k1._domainkey.example.com": "v=DKIM1; k=rsa; p=MIGf"
                default: nil
                }
                return text.map { .records([Record(name: name, type: .txt, ttl: 300, value: .text($0))]) } ?? .none
            }
            self.email?.spf = Read(await SPF.read("example.com", ask: ask))
            self.email?.senders = await SPFSenders.read("example.com", record: spf, ask: ask)
            self.email?.policy = await MTASTS.read("example.com", mail: ["mx1.example.com", "mx2.example.com"], ask: ask) { _ in
                .text("version: STSv1\nmode: testing\nmx: mx1.example.com\nmax_age: 86400")
            }
            let dmarc = await DMARC.read("example.com", ask: ask)
            self.email?.dmarc = dmarc
            self.email?.bimi = await PreviewLogo.reading(dmarc: dmarc, ask: ask)
            self.email?.keys = Read(await DKIMKey.find("example.com", nonsense: "zz", ask: ask))
        }
    }
    #endif
}
#endif
