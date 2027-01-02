#if os(iOS)
import CertificateNames
import Foundation
import Lookups
import Observation
import Target

/// What the app has looked up about the target's name. Each view asks when it is first opened for a target, and again
/// when pulled down; each card asks again for its own parts (ADR 0058).
@MainActor @Observable
final class LookupStore {
    static let shared = LookupStore()

    struct Address: Equatable {
        var forward: Read<Forward>?
        /// The name each address gives itself, once asked.
        var names: [String: String] = [:]
        /// Who holds the first address. The targets that come with the app are named already.
        var owner: OwnerReading?

        enum Part: LookupPart {
            case forward, names, owner
            var needs: [Self] { self == .forward ? [] : [.forward] }
        }
    }

    /// A target that is an address, or a name on the person's own network: no domain, but a few of
    /// the same questions.
    struct Place: Equatable {
        /// Empty when it has none; nil while asking, and for a name.
        var reverse: String?
        /// Nil while asking, and on the person's own network.
        var owner: OwnerReading?
        var certificate: CertificateReading?

        enum Part: LookupPart {
            case reverse, owner, certificate
            var needs: [Self] { [] }
        }
    }

    /// Whether the address itself takes mail.
    struct Mail: Equatable {
        var reading: MailServerReading?
        /// Nothing answered, and neither did a mail server known to be up.
        var blocked: Bool?

        enum Part: LookupPart {
            case server
            var needs: [Self] { [] }
        }
    }

    struct Domain: Equatable {
        /// Nil while asking; the rest is asked only once it is known.
        var zone: Zone.Found?
        var registration: RegistrationReading?
        /// Who to reach about it; empty when none is public.
        var contacts: Read<[Contact]>?
        var servers: Read<[NameServerReading]>?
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
            var addresses: Read<[String]>?
            /// Of the first address.
            var owner: OwnerReading?
            var web: WebHost?
            var route: MailRoute?
            var mail: MailHost?
        }

        struct Row: Equatable, Gapped {
            var type: RecordType
            var answer: DNSAnswer
            var gaps: Int { answer.gaps }
        }

        enum Part: LookupPart {
            case zone, registration, servers, spread, records, texts, certificate, own, dnssec, names, web, page, mail, services, hostnames

            var needs: [Self] {
                switch self {
                case .zone: []
                case .hostnames: [.zone, .names, .certificate, .records, .services]
                default: [.zone]
                }
            }
        }

        /// Nil until all it speaks of is in. `host` is the name typed.
        func headline(host: String, now: Date) -> Headline? {
            guard case .zone(let name)? = zone, let registration, let servers, let certificate, let dnssec else { return nil }
            return .domain(name, registration: registration, servers: servers.value ?? [], certificate: certificate, dnssec: dnssec, host: host, now: now)
        }
    }

    struct Email: Equatable {
        /// Nil while asking; the rest is asked only once it is known.
        var found: Found?
        var received: Received?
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
            guard let route, let received, let sending, let spf, let dmarc, let policy, let bimi else { return nil }
            return .email(domain, route: route, reach: received.reach, sending: sending, spf: spf.value, dmarc: dmarc, policy: policy, bimi: bimi)
        }

        init() {}
        init(domain: String, route: MailRoute) { found = Found(domain: domain, route: route) }

        var domain: String { found?.domain ?? "" }
        var route: MailRoute? { found?.route }

        /// The domain the mail is for, which a typed `www` name is only part of.
        struct Found: Equatable, Gapped {
            var domain: String
            var route: MailRoute
            var gaps: Int { route.gaps }
        }
        struct Receiving: Equatable { var server: MailRoute.Server; var reading: MailServerReading }
        /// `reach`: nil where there is no server to try.
        struct Received: Equatable { var servers: [Receiving]; var reach: MailReach? }

        enum Part: LookupPart {
            case route, receiving, sending, spf, senders, dmarc, bimi, keys, policy, reports

            var needs: [Self] {
                switch self {
                case .route: []
                case .senders: [.route, .spf]
                case .bimi: [.route, .dmarc]
                default: [.route]
                }
            }
        }
    }

    /// An answer, or that none came.
    enum Read<T: Equatable & Sendable>: Equatable, Sendable, Gapped {
        case read(T), unanswered
        init(_ value: T?) { self = value.map(Read.read) ?? .unanswered }
        var value: T? { if case .read(let v) = self { v } else { nil } }
        var gaps: Int { if case .read(let v) = self { (v as? any Gapped)?.gaps ?? 0 } else { 1 } }
    }

    /// The domain a subdomain is in.
    struct Above: Equatable {
        let host: String
        /// Nil while asking, and when there is none.
        var domain: String?
        var asking = true
    }

    private(set) var above: Above?
    /// A page each for the last target looked up. Another target gets a new one, so a late answer can't reach it.
    private(set) var addressPage: LookupPage<Address, Address.Part>?
    private(set) var domainPage: LookupPage<Domain, Domain.Part>?
    private(set) var emailPage: LookupPage<Email, Email.Part>?
    private(set) var placePage: LookupPage<Place, Place.Part>?
    private(set) var mailPage: LookupPage<Mail, Mail.Part>?

    var address: Address? { addressPage?.content }
    var domain: Domain? { domainPage?.content }
    var email: Email? { emailPage?.content }
    var place: Place? { placePage?.content }
    var mail: Mail? { mailPage?.content }

    /// The name to look up; nil for an address or a host on the person's own network.
    static func name(_ target: PingTarget) -> String? {
        isAddress(target.host) || target.isLocal ? nil : target.host
    }

    private static func isAddress(_ host: String) -> Bool { !host.contains(where: \.isLetter) || host.contains(":") }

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

    /// Everything on `page` where it is about `subject` already and is asked for again, else on a new page.
    private func open<Content, Part>(_ page: ReferenceWritableKeyPath<LookupStore, LookupPage<Content, Part>?>, _ view: String, _ subject: String, host: String, _ empty: Content,
                                     again: Bool, parts: [Part] = Array(Part.allCases), read: @escaping LookupPage<Content, Part>.Read) async {
        if self[keyPath: page]?.subject != subject {
            self[keyPath: page]?.end()
            self[keyPath: page] = LookupPage(subject, empty) { turn in await LookupLog.$scope.withValue(.init(view, host)) { await read(turn) } }
        } else if !again { return }
        await self[keyPath: page]?.load(parts)
    }

    func loadAbove(_ target: PingTarget, again: Bool = false) async {
        guard !target.isPreset, let host = Self.name(target), Zone.canHaveAbove(host), again || above?.host != host else { return }
        // Asked again, the last answer stays up meanwhile, so nothing on screen moves.
        if above?.host != host { above = Above(host: host) }
        let domain = await LookupLog.$scope.withValue(.init("Connection", host)) { await Zone.above(host, ask: LookupSockets.ask) }
        guard above?.host == host else { return }
        above = Above(host: host, domain: domain, asking: false)
    }

    // MARK: Connection

    func loadAddress(_ host: String, again: Bool = false) async {
        await open(\.addressPage, "Connection", host, host: host, Address(), again: again) { await Self.read($0, host) }
    }

    private static func read(_ turn: LookupPage<Address, Address.Part>.Turn, _ host: String) async {
        let isName = !isAddress(host), addresses = isName ? turn.content.forward?.value?.addresses ?? [] : [host]
        switch turn.part {
        case .forward: turn.show(\.forward, isName ? await forward(host) : .read(Forward(host, [])))
        case .names:
            for a in addresses.prefix(8) { turn.show(\.names[a], await LookupSockets.reverse(a) ?? "", gaps: 0) }
        case .owner:
            // Opening the app on a preset asks no registry (spec rules/domain.md).
            guard let first = addresses.first, !PingTarget.presets.contains(where: { $0.host == host }) else { return }
            turn.show(\.owner, await LookupSockets.owner(first))
        }
    }

    /// Unanswered when neither question got an answer: half of one still says where the name leads.
    private nonisolated static func forward(_ host: String) async -> Read<Forward> {
        async let v4 = LookupSockets.ask(host, .a)
        async let v6 = LookupSockets.ask(host, .aaaa)
        let answers = await [v4, v6]
        return answers.contains { $0 != .failed } ? .read(Forward(host, answers.flatMap(\.records))) : .unanswered
    }

    // MARK: An address, or a name on the person's own network

    func loadPlace(_ target: PingTarget, again: Bool = false) async {
        await open(\.placePage, "Domain", target.text, host: target.host, Place(), again: again) { turn in
            switch turn.part {
            case .reverse: if Self.isAddress(target.host) { turn.show(\.reverse, await LookupSockets.reverse(target.host) ?? "", gaps: 0) }
            case .owner: if !target.isLocal { turn.show(\.owner, await LookupSockets.owner(target.host)) }
            case .certificate: turn.show(\.certificate, await LookupSockets.certificate(target.host, port: Self.webPort(target)))
            }
        }
    }

    func loadMail(_ target: PingTarget, again: Bool = false) async {
        await open(\.mailPage, "Email", target.host, host: target.host, Mail(), again: again) { turn in
            let reading = await LookupSockets.receivingServer(target.host)
            // A refusal came from the host, so the port isn't blocked on the way.
            let blocked = reading == .silent && !target.isLocal ? await !LookupSockets.port25Open() : false
            turn.show(\.blocked, blocked, gaps: 0)
            turn.show(\.reading, reading, gaps: 0)
        }
    }

    // MARK: Domain

    func loadDomain(_ host: String, port: UInt16, again: Bool = false) async {
        let subject = "\(host):\(port)"
        // The domain a name is in doesn't change, and everything else would wait for it.
        let isKnown = if domainPage?.subject == subject, case .zone? = domain?.zone { true } else { false }
        await open(\.domainPage, "Domain", subject, host: host, Domain(), again: again, parts: Domain.Part.allCases.filter { $0 != .zone || !isKnown }) { await Self.read($0, host, port: port) }
    }

    private static func read(_ turn: LookupPage<Domain, Domain.Part>.Turn, _ host: String, port: UInt16) async {
        let ask = LookupSockets.ask
        if turn.part == .zone { return turn.show(\.zone, await Zone.find(host, ask: ask)) }
        guard case .zone(let name)? = turn.content.zone else { return }
        switch turn.part {
        case .zone: break
        case .registration:
            turn.show(\.registration, await LookupSockets.registration(name))
            guard case .found(let found)? = turn.content.registration else { return }
            turn.show(\.contacts, Read(await LookupSockets.contacts(found)))
        case .servers:
            guard let names = await nameServers(name) else { return turn.show(\.servers, .unanswered) }
            turn.show(\.servers, .read(await each(names) { await LookupSockets.nameServer($0, zone: name) }))
        case .spread:
            let spread = await Spread.read(host, servers: await nameServers(name) ?? [], exchange: LookupSockets.exchange)
            turn.show(\.spread, spread ?? [], gaps: spread?.gaps ?? PublicResolver.all.count)
        case .records:
            turn.show(\.records, await each([RecordType.a, .aaaa, .mx, .caa, .soa]) { Domain.Row(type: $0, answer: await ask(name, $0)) })
        case .texts: turn.show(\.texts, await ask(name, .txt))
        case .certificate: turn.show(\.certificate, await LookupSockets.certificate(host, port: port))
        case .own:
            guard host != name else { return }
            let rows = await each([RecordType.cname, .a, .aaaa, .mx, .txt]) { Domain.Row(type: $0, answer: await ask(host, $0)) }
            // Every name is expected to have an address; the rest are shown where there are any.
            turn.show(\.own, rows.filter { row in row.type == .a || row.type == .aaaa || row.answer.records.contains { $0.type == row.type } }, gaps: rows.gaps)
        case .dnssec: turn.show(\.dnssec, await DNSSEC.read(name, exchange: LookupSockets.exchange))
        case .names: turn.show(\.names, Read(await CertificateIndex.names(under: name)))
        case .web: await readWeb(turn, host, port: port)
        case .page: turn.show(\.page, await LookupSockets.page(host, port: port))
        case .mail: await readMail(turn, name)
        case .services: turn.show(\.services, await ServiceRecord.read(name, nonsense: nonsense(), ask: ask))
        case .hostnames: await readHostnames(turn, host, zone: name)
        }
    }

    /// Nil when that went unanswered.
    private nonisolated static func nameServers(_ zone: String) async -> [String]? {
        let answer = await LookupSockets.ask(zone, .ns)
        guard answer != .failed else { return nil }
        return Array(Set(answer.records.compactMap { if case .host(let h) = $0.value, $0.type == .ns, !h.isEmpty { h } else { nil } }).sorted().prefix(mostServers))
    }

    private static func readWeb(_ turn: LookupPage<Domain, Domain.Part>.Turn, _ host: String, port: UInt16) async {
        async let headers = LookupSockets.headers(host, port: port)
        let found = await forward(host)
        turn.show(\.backers.addresses, found.value.map { .read($0.addresses) } ?? .unanswered)
        guard let forward = found.value, let first = forward.addresses.first else { return }
        turn.show(\.backers.owner, await LookupSockets.owner(first))
        let network: NetworkOwner? = if case .found(let o)? = turn.content.backers.owner { o } else { nil }
        let said = await headers
        turn.show(\.backers.web, WebHost(chain: forward.chain, headers: said, owner: network), gaps: said.isEmpty ? 1 : 0)
    }

    private static func readMail(_ turn: LookupPage<Domain, Domain.Part>.Turn, _ zone: String) async {
        let ask = LookupSockets.ask
        var domain = zone
        var route = await MailRoute.read(zone, ask: ask)
        // `www` can be a zone of its own, with the mail at the domain above it.
        if route == .itself, let dot = zone.firstIndex(of: "."), case .zone(let above) = await Zone.find(String(zone[zone.index(after: dot)...]), ask: ask) {
            let higher = await MailRoute.read(above, ask: ask)
            if case .servers = higher { (domain, route) = (above, higher) }
        }
        guard case .servers(let servers) = route else { return turn.show(\.backers.route, route) }
        let name = domain
        async let texts = ask(name, .txt)
        async let discover = ask("autodiscover.\(name)", .cname)
        let leads = await discover.records.lazy.compactMap { if case .host(let h) = $0.value { h } else { nil } }.first
        let said = await texts
        // First, so the route never shows without it.
        turn.show(\.backers.mail, MailHost(servers: servers.map(\.host), zone: name, spf: said.texts.first { $0.lowercased().hasPrefix("v=spf1 ") }, autodiscover: leads), gaps: said.gaps)
        turn.show(\.backers.route, route)
    }

    private static func readHostnames(_ turn: LookupPage<Domain, Domain.Part>.Turn, _ host: String, zone: String) async {
        let ask = LookupSockets.ask
        async let mail = ask(host, .mx)
        async let servers = ask(zone, .ns)
        async let v4 = ask(host, .a)
        async let v6 = ask(host, .aaaa)
        let answers = await [mail, servers, v4, v6], d = turn.content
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
        var found: [Hostname.Source: [String]] = [
            .siteCertificate: site, .certificate: d.names?.value?.names.map(\.name) ?? [],
            .mailServer: named(answers[0].records + (d.records ?? []).flatMap(\.answer.records)), .nameServer: named(answers[1].records),
            .alias: Array(Forward(host, answers[2].records + answers[3].records).chain.dropFirst()), .service: d.services?.services.flatMap(\.servers).map(\.host) ?? [],
        ]
        // A name from an earlier answer isn't gone because this time there was none.
        if answers.gaps > 0 { for h in d.hostnames ?? [] { for source in h.sources { found[source, default: []].append(h.name) } } }
        turn.show(\.hostnames, Hostname.all(under: zone, found), gaps: 0)
        // Asked for, every name shown is checked again; otherwise only those without an answer.
        let now = turn.content
        let asked = (now.hostnames ?? []).prefix(now.shown).filter { !$0.isPattern && (!turn.isFollowUp || now.answers[$0.name] == nil) }.map(\.name)
        func isSilent(_ name: String) -> Bool { now.answers[name]?.state == .unanswered }
        // Those a retry is for come first.
        let names = asked.filter(isSilent) + asked.filter { !isSilent($0) }
        guard !names.isEmpty else { return }
        let sent = LookupLog.send("\(names.count) hostnames under \(zone), asked of public resolvers")
        let heard = Heard()
        await Liveness.read(names, zone: zone, nonsense: { (0..<Liveness.madeUp).map { _ in nonsense() } }, exchange: LookupSockets.quick) { name, answer in
            await heard.take(name, answer)
            await turn.show(\.answers[name], answer)
        }
        sent?.reply(Task.isCancelled ? "Stopped" : names.map { said($0, heard.answers[$0]) }.joined(separator: "\n"))
    }

    /// What came this time, for the log: the page may still show an earlier answer.
    @MainActor private final class Heard {
        var answers: [String: Liveness.Answer] = [:]
        func take(_ name: String, _ answer: Liveness.Answer) { answers[name] = answer }
    }

    /// For the log: its state, alias and addresses.
    private static func said(_ name: String, _ answer: Liveness.Answer?) -> String {
        guard let answer else { return "\(name): -" }
        let alias = answer.alias.map { ["alias \($0)"] } ?? []
        return "\(name): " + (["\(answer.state)"] + alias + answer.addresses).joined(separator: " ")
    }

    /// Shows the next names, and asks public DNS about them.
    func moreHostnames() {
        domainPage?.edit { $0.shown += Liveness.atATime }
        domainPage?.follow(.hostnames)
    }

    // MARK: Email

    func loadEmail(_ host: String, again: Bool = false) async {
        await open(\.emailPage, "Email", host, host: host, Email(), again: again) { await Self.read($0, host) }
    }

    private static func read(_ turn: LookupPage<Email, Email.Part>.Turn, _ host: String) async {
        let ask = LookupSockets.ask
        if turn.part == .route { return await readRoute(turn, host) }
        guard let found = turn.content.found else { return }
        let domain = found.domain, route = found.route
        switch turn.part {
        case .route: break
        case .receiving:
            let servers: [MailRoute.Server] = switch route {
            case .servers(let s): s
            case .itself: [MailRoute.Server(host: domain, preference: 0)]
            case .refused, .unanswered: []
            }
            let read = await each(servers) { Email.Receiving(server: $0, reading: await LookupSockets.receivingServer($0.host)) }
            let up = MailReach.judge(read.map(\.reading), control: false)
            let reach = read.isEmpty ? nil
                : up == .networkBlocks ? MailReach.judge(read.map(\.reading), control: await LookupSockets.port25Open()) : up
            turn.show(\.received, .init(servers: read, reach: reach), gaps: 0)
        case .sending:
            guard route != .refused else { return turn.show(\.sending, SendingReading.none, gaps: 0) }
            let candidates = await SendingServer.candidates(domain, route: route, ask: ask)
            turn.show(\.sending, await SendingReading.first(of: candidates) { await LookupSockets.sendingServer($0) }, gaps: 0)
        case .spf: turn.show(\.spf, Read(await SPF.read(domain, ask: ask)))
        case .senders:
            guard let record = turn.content.spf?.value?.record else { return }
            turn.show(\.senders, await SPFSenders.read(domain, record: record, ask: ask))
        case .dmarc: turn.show(\.dmarc, await DMARC.read(domain, ask: ask))
        case .bimi:
            // Whether inboxes show a logo depends on DMARC.
            guard let dmarc = turn.content.dmarc else { return }
            turn.show(\.bimi, await BIMI.read(domain, dmarc: dmarc, now: Date(), ask: ask, tools: LookupSockets.bimi))
        case .keys:
            var keys = await DKIMKey.find(domain, nonsense: nonsense(), ask: ask)
            // Those found under a selector the person typed.
            let typed = (turn.content.keys?.value ?? []).filter { !DKIMKey.common.contains($0.selector) }
            keys?.append(contentsOf: typed)
            turn.show(\.keys, Read(keys))
        case .policy:
            let hosts: [String] = if case .servers(let s) = route { s.map(\.host) } else { [domain] }
            turn.show(\.policy, await MTASTS.read(domain, mail: hosts, ask: ask) { await LookupSockets.policy($0) })
        case .reports: turn.show(\.reports, await TLSReports.read(domain, ask: ask))
        }
    }

    private static func readRoute(_ turn: LookupPage<Email, Email.Part>.Turn, _ host: String) async {
        let ask = LookupSockets.ask
        // `www.example.com` takes no mail itself; its domain does.
        var name = host
        var route = await MailRoute.read(host, ask: ask)
        if route == .itself, case .zone(let zone) = await Zone.find(host, ask: ask), zone != host {
            name = zone
            route = await MailRoute.read(zone, ask: ask)
        }
        turn.show(\.found, Email.Found(domain: name, route: route))
    }

    /// Looks for a DKIM key under a selector the person typed.
    func find(selector: String) async {
        guard DKIMKey.isSelector(selector), let page = emailPage, page.content.route != nil else { return }
        let name = page.content.domain
        let found = await LookupLog.$scope.withValue(.init("Email", page.subject)) {
            await DKIMKey.find(name, selectors: [selector], nonsense: Self.nonsense(), ask: LookupSockets.ask)
        }
        guard let found else { return }
        page.edit { e in
            guard e.domain == name else { return }
            if let key = found.first {
                let keys = e.keys?.value ?? []
                if !keys.contains(key) { e.keys = .read(keys + [key]) }
            } else if !e.missed.contains(selector) {
                e.missed.append(selector)
            }
        }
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
        if let page = addressPage, page.subject == host { out.append(("Connection", text(nil, page.content))) }
        if let page = domainPage, page.subject == "\(host):\(Self.webPort(target))" { out.append(("Domain", text(page.content.headline(host: host, now: now), page.content))) }
        if let page = placePage, page.subject == target.text { out.append(("Domain", text(nil, page.content))) }
        if let page = emailPage, page.subject == host { out.append(("Email", text(page.content.headline, page.content))) }
        if let page = mailPage, page.subject == host { out.append(("Email", text(nil, page.content))) }
        if let sweep = ServiceStore.shared.sweep(of: target) { out.append(("Services", text(sweep.headline(target.name), sweep))) }
        return out
    }

    #if DEBUG
    /// Screenshots only.
    func previewHostile(now: Date) {
        above = Above(host: Hostile.host, domain: Hostile.host, asking: false)
        addressPage = LookupPage(Hostile.host, Hostile.address(now)) { _ in }
        domainPage = LookupPage(Hostile.host, Hostile.domain(now)) { _ in }
        let page = LookupPage<Email, Email.Part>(Hostile.host, Hostile.email()) { _ in }
        emailPage = page
        Task {
            let email = await Hostile.answers(Hostile.email())
            page.edit { $0 = email }
        }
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
        let address = Address(forward: .read(Forward("shop.example.com", [
            Record(name: "shop.example.com", type: .cname, ttl: 300, value: .host("shops.cdn.example.net")),
            Record(name: "shops.cdn.example.net", type: .a, ttl: 60, value: .address("192.0.2.10")),
            Record(name: "shops.cdn.example.net", type: .a, ttl: 60, value: .address("192.0.2.11")),
            Record(name: "shops.cdn.example.net", type: .aaaa, ttl: 60, value: .address("2001:db8::10")),
        ])), names: ["192.0.2.10": "edge-10.cdn.example.net", "192.0.2.11": "edge-11.cdn.example.net", "2001:db8::10": ""],
        owner: .found(owner))
        let registration = Registration(
            registrar: "Example Registrar, Inc.", registered: Date(timeIntervalSince1970: 808_358_400),
            expires: Date(timeIntervalSince1970: 1_818_115_200),
            nameServers: ["ns1.example.net", "ns2.example.net", "ns-old.example.org"], status: ["client transfer prohibited"])
        let spfRecord = "v=spf1 ptr include:_spf.google.com include:servers.mcsv.net ~all"
        var domain = Domain(
            zone: .zone("example.com"), registration: .found(registration),
            contacts: .read(Contact.read(rdap: Data(#"""
            {"entities":[{"roles":["registrant","administrative"],"vcardArray":["vcard",[["fn",{},"text","Example Shop, Inc."],["email",{},"text","domains@example.com"],
             ["tel",{"type":"voice"},"uri","tel:+1.2025550100"],["adr",{"cc":"US"},"text",["","","1 Example Street","Springfield","NY","10001",""]]]]}]}
            """#.utf8))),
            servers: .read([.init(host: "ns1.example.net", outcome: .answered(ms: 12, serial: 2_026_121_401)),
                      .init(host: "ns2.example.net", outcome: .answered(ms: 19, serial: 2_026_121_401)),
                      .init(host: "ns3.example.net", outcome: .silent)]),
            records: [.init(type: .a, answer: .records([record(.a, .address("192.0.2.80"))])), .init(type: .aaaa, answer: .none),
                      .init(type: .mx, answer: .records([record(.mx, .mail(preference: 10, host: "mx1.example.com")),
                                                        record(.mx, .mail(preference: 20, host: "mx2.example.com"))])),
                      .init(type: .caa, answer: .records([record(.caa, .issuer(tag: "issue", value: "letsencrypt.org"))])),
                      .init(type: .soa, answer: .records([record(.soa, .authority(primary: "ns1.example.net", serial: 2_026_121_401))]))],
            texts: .records([spfRecord, "google-site-verification=4ibFUgB-wXLQ_S7vsXVomSTVamuOXBiVAzpR5IZ87D0", "MS=ms74839201",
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
        domain.backers = Domain.Backers(
            addresses: .read(["192.0.2.10", "192.0.2.11"]), owner: .found(owner),
            web: WebHost(chain: ["shop.example.com", "shops.myshopify.com"], headers: ["cf-ray": "a704db1bf93d0aa9-IAD"], owner: nil),
            route: .servers([]),
            mail: MailHost(servers: ["mxa-00000001.gslb.pphosted.com"], zone: "example.com", spf: spfRecord, autodiscover: nil))
        let today = Int(now.timeIntervalSince1970 / 86_400)
        domain.names = .read(CertificateNames(names: [("example.com", -30, 90), ("*.example.com", -12, 90), ("mail.example.com", -200, 199), ("shop.example.com", -30, 90), ("staging.shop.example.com", -95, 90), ("vpn.example.com", -8, 6)].map { name, created, lasts in
            .init(name: name, organization: "Example Trust Services", issuer: "Example CA R1", created: today + created, expires: today + created + lasts)
        } + [CertificateNames.Name(name: "wiki.example.com", organization: "", issuer: "", created: 0, expires: today - 40),
             CertificateNames.Name(name: "old.apps.example.com", organization: "Example Trust Services", issuer: "Example CA R1", created: today - 60, expires: today + 30)], more: false))
        let services: [(String, [(String, UInt16)])] = [
            ("_sipfederationtls._tcp", [("sipfed.online.lync.com", 5061)]), ("_autodiscover._tcp", [("autodiscover.example.com", 443)]), ("_submission._tcp", []),
            ("_imaps._tcp", [("imap1.example.com", 993), ("imap2.example.com", 993)]), ("_ldap._tcp.dc._msdcs", [("dc1.example.com", 389)]),
        ]
        domain.services = .init(services: services.map { name, servers in
            ServiceRecord(title: ServiceRecord.common.first { $0.name == name }?.title ?? name, name: name, servers: servers.map { .init(host: $0.0, port: $0.1) })
        }, unanswered: 1)
        let all = Hostname.all(under: "example.com", [
            .siteCertificate: ["shop.example.com", "www.example.com"], .certificate: domain.names?.value?.names.map(\.name) ?? [], .mailServer: ["mx1.example.com", "mx2.example.com"],
            .service: domain.services?.services.flatMap(\.servers).map(\.host) ?? [],
        ])
        domain.hostnames = all
        let others: [String: Liveness.Answer] = [
            "old.apps.example.com": .init(.everyName(parent: "apps.example.com"), addresses: ["192.0.2.60"]),
            "staging.shop.example.com": .init(.absent), "vpn.example.com": .init(.absent), "dc1.example.com": .init(.absent),
            "wiki.example.com": .init(.noAddress, alias: "example.wiki-host.example.net"),
            "shop.example.com": .init(.live, alias: "shops.cdn.example.net", addresses: ["192.0.2.10", "192.0.2.11", "2001:db8::10"]),
            "autodiscover.example.com": .init(.live, alias: "autodiscover.outlook.com", addresses: (1...4).map { "198.51.100.\($0)" } + (1...4).map { "2001:db8:40::\($0)" }),
        ]
        // One is still being asked about.
        for h in all where !h.isPattern && h.name != "www.example.com" { domain.answers[h.name] = others[h.name] ?? .init(.live, addresses: ["192.0.2.80"]) }
        domain.page = .read(BuiltWith(html: Data(#"""
        <meta name="generator" content="WordPress 7.1.5"><meta name="generator" content="WooCommerce 11.4.0">
        <script src="/wp-content/plugins/contact-form-7/includes/js/index.js"></script><script src="/wp-includes/js/jquery/jquery-3.7.1.min.js"></script>
        <div class="sm:flex md:flex lg:flex sm:p-2 md:p-4 lg:p-6 hover:underline focus:outline-none"></div>
        <script async src="https://www.googletagmanager.com/gtag/js?id=G-EXAMPLE"></script><script src="https://js.stripe.com/v3/"></script>
        <script src="https://static.hotjar.com/c/hotjar-1.js"></script><script src="https://cdn.cookielaw.org/scripttemplates/otSDKStub.js"></script>
        <script src="https://static.klaviyo.com/onsite/js/a.js"></script><script src="https://widget.trustpilot.com/bootstrap/v5/tp.min.js"></script>
        <link rel="stylesheet" href="/npm/swiper@11.2.0/swiper-bundle.min.css">
        """#.utf8), headers: ["x-powered-by": "PHP/8.4.2"], cookies: [], host: "www.shop.example.com"), host: "www.shop.example.com")
        let place = Place(reverse: "one.one.one.one", owner: .found(owner), certificate: certificate("one.one.one.one"))
        let mail = Mail(reading: .refused, blocked: false)
        let smtp = SendingServer(host: "smtp.example.com", port: 465, security: .tls, source: .published)
        var email = Email(domain: "example.com", route: .servers([.init(host: "mx1.example.com", preference: 10), .init(host: "mx2.example.com", preference: 20)]))
        email.received = .init(servers: [.init(server: .init(host: "mx1.example.com", preference: 10), reading: .greeted(ms: 31, encrypts: true)),
                           .init(server: .init(host: "mx2.example.com", preference: 20), reading: .greeted(ms: 44, encrypts: true))], reach: .allAnswer)
        email.sending = .secure(smtp, ms: 86)
        email.reports = TLSReports.none
        addressPage = LookupPage("shop.example.com", address) { _ in }
        let domains = LookupPage<Domain, Domain.Part>("shop.example.com:443", domain) { _ in }
        // With something unanswered, and holding on to an earlier answer. A spinner would differ from run to run, as the clock would.
        domains.preview([.servers: .init(hasGaps: true), .services: .init(hasGaps: true), .registration: .init(hasGaps: true, keptFrom: Calendar.current.startOfDay(for: now) + 34_860)])
        domainPage = domains
        placePage = LookupPage(Demo.resolver.text, place) { _ in }
        mailPage = LookupPage(Demo.resolver.host, mail) { _ in }
        let page = LookupPage<Email, Email.Part>("shop.example.com", email) { _ in }
        emailPage = page
        Task {
            // The rules read these from a table, as in their tests, so the picture can't claim what they wouldn't.
            let ask: Ask = { name, _ in
                let text: String? = switch name {
                case "example.com": spfRecord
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
            let spf = await SPF.read("example.com", ask: ask), senders = await SPFSenders.read("example.com", record: spfRecord, ask: ask)
            let policy = await MTASTS.read("example.com", mail: ["mx1.example.com", "mx2.example.com"], ask: ask) { _ in
                .text("version: STSv1\nmode: testing\nmx: mx1.example.com\nmax_age: 86400")
            }
            let dmarc = await DMARC.read("example.com", ask: ask), bimi = await PreviewLogo.reading(dmarc: dmarc, ask: ask)
            let keys = await DKIMKey.find("example.com", nonsense: "zz", ask: ask)
            page.edit { e in
                e.spf = Read(spf); e.senders = senders; e.policy = policy; e.dmarc = dmarc; e.bimi = bimi; e.keys = Read(keys)
            }
        }
    }
    #endif
}
#endif
