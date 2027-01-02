#if os(iOS)
import BlinkengraphsCore
import CertificateNames
import Lookups
import SwiftUI
import Target

/// The questions the screen answers about one target (ADR 0038, 0041).
enum TargetView: String, CaseIterable, Identifiable {
    case connection = "Connection", domain = "Domain", email = "Email", services = "Services"
    var id: Self { self }
}

// MARK: - Shared rows

/// A lookup view's answer, in the Verdict's shape.
struct LookupHeadline: View {
    /// Nil while asking.
    let headline: Headline?
    var waiting = "Looking up…"
    @Environment(\.palette) private var palette

    var body: some View {
        let tint = headline.map { $0.level.color(palette) } ?? palette.textWeak
        VStack(alignment: .leading, spacing: 3) {
            Text((headline?.title ?? waiting).printable(300))
                .font(.system(.title2, design: palette.design, weight: .bold))
                .foregroundStyle(headline == nil || headline?.level == .unknown ? palette.text : tint)
            if let note = headline?.note { Text(note.printable(600)).font(.subheadline).foregroundStyle(palette.text) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 16)
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4) }
        .accessibilityElement(children: .combine)
    }
}

extension Headline.Level {
    fileprivate func color(_ palette: Palette) -> Color {
        switch self {
        case .fine: palette.severity(.ok)
        case .unknown: palette.textWeak
        case .warn: palette.severity(.warn)
        case .bad: palette.severity(.crit)
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .fine: "checkmark.circle.fill"
        case .unknown: "minus.circle"
        case .warn: "exclamationmark.circle.fill"
        case .bad: "xmark.circle.fill"
        }
    }

    /// The symbol in words. VoiceOver's own names for these are "Selected" and "Remove".
    fileprivate var spoken: String {
        switch self {
        case .fine: "OK"
        case .unknown: "Not known"
        case .warn: "Warning"
        case .bad: "Problem"
        }
    }
}

/// Leaves the target for a host the app found.
struct Jump: Sendable {
    let from: PingTarget
    let go: @MainActor @Sendable (PingTarget) -> Void
}

extension EnvironmentValues {
    @Entry var jump: Jump?
}

/// Makes a hostname the target. Draws nothing for text that names no other host.
struct JumpButton: View {
    let host: String
    @Environment(\.jump) private var jump
    @Environment(\.palette) private var palette

    var body: some View {
        if let jump, let target = PingTarget.hostname(host), target.host != jump.from.host {
            Button { jump.go(target) } label: {
                Image(systemName: "arrow.right.circle.fill").font(.body).symbolSize().foregroundStyle(palette.color("color.section.network"))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Room for a finger without a taller row.
            .padding(.vertical, -12).padding(.horizontal, -10)
            .accessibilityLabel("Check \(target.host)")
        }
    }
}

/// From a subdomain to its domain, under the target box in every view.
struct AboveButton: View {
    let target: PingTarget
    let live: Bool
    @Environment(\.jump) private var jump
    @Environment(\.palette) private var palette

    var body: some View {
        if !target.isPreset, let host = LookupStore.name(target), Zone.canHaveAbove(host) {
            let above = LookupStore.shared.above.flatMap { $0.host == host ? $0 : nil }
            // Its room is held while asking, so the page doesn't move when the answer comes.
            if above?.domain != nil || (live && above?.asking != false) {
                let domain = above?.domain ?? ""
                Button { PingTarget.hostname(domain).map { jump?.go($0) } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.circle.fill").foregroundStyle(palette.color("color.section.network")).symbolSize().accessibilityHidden(true)
                        Text("Check \(domain.printable(300))").foregroundStyle(palette.text).oneLine().truncationMode(.middle).glowingToFit()
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -8)
                .opacity(domain.isEmpty ? 0 : 1)
                .disabled(domain.isEmpty)
                .accessibilityHidden(domain.isEmpty)
                .accessibilityHint("The domain \(host) is in")
            }
        }
    }
}

/// One thing that was tested, and what came of it.
struct CheckRow: View {
    let level: Headline.Level
    let name: String
    let detail: String
    var value = ""
    /// What a tap copies: a server's name, which can also be made the target, or the finding where it holds values.
    /// Nil for a plain verdict.
    var copies: String?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: level.symbol).foregroundStyle(level.color(palette)).font(.subheadline).symbolSize().frame(width: 20)
                .accessibilityLabel(level.spoken)
            let words = VStack(alignment: .leading, spacing: 2) {
                Text(name.printable(300)).font(.subheadline.weight(.medium)).foregroundStyle(palette.text)
                Text(detail.printable(1500)).font(.caption).foregroundStyle(palette.textWeak)
            }
            .fixedSize(horizontal: false, vertical: true)
            Beside(alignment: .firstTextBaseline, spacing: 10) {
                if let copies { Copies(text: copies.printable(1500)) { words }.font(.subheadline).foregroundStyle(palette.text) } else { words }
                Spacer(minLength: 0)
                Text(value).font(.subheadline).monospacedDigit().foregroundStyle(palette.text).unbroken()
                if copies == name { JumpButton(host: name) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Draws more of a list.
private struct ShowMore: View {
    let title: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -8)
    }
}

/// Rows drawn of one list. Each is laid out whether or not it is on screen, and a domain can have thousands.
private let mostRows = 24

/// A name and its value, or several under one name. A tap copies a value.
struct FactRow: View {
    let name: String
    let values: [String]
    /// False where they only say that there are none.
    var copies = true
    /// Whether a value that is a hostname can be made the target.
    var jumps = false
    @Environment(\.palette) private var palette

    var body: some View {
        Beside(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(.subheadline).foregroundStyle(palette.textWeak).column(92)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(values.prefix(mostRows).enumerated()), id: \.offset) { _, v in
                    let shown = v.printable(1500), text = Text(shown)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if copies { Copies(text: shown) { text } } else { text }
                        if jumps { JumpButton(host: v) }
                    }
                }
                More(count: values.count)
            }
            .font(.subheadline).foregroundStyle(palette.text)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// How many rows of a list aren't drawn.
private struct More: View {
    let count: Int
    var most = mostRows
    @Environment(\.palette) private var palette
    var body: some View {
        if count > most { Text("and \(count - most) more").font(.caption).foregroundStyle(palette.textWeak) }
    }
}

struct Waiting: View {
    var text = "Looking up…"
    @Environment(\.palette) private var palette
    var body: some View { Text(text).font(.subheadline).foregroundStyle(palette.textWeak).frame(maxWidth: .infinity, alignment: .leading) }
}

/// The router, which the app reaches without knowing it by an address or a name.
private struct NoDomain: View {
    let target: PingTarget
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: target.name, accent: palette.color("color.section.network")) {
            Waiting(text: "Your router has no public domain. Type a name such as example.com above, or your router's address to see its web certificate.")
        }
    }
}

/// The registry's day, whatever the phone's time zone.
private func day(_ date: Date) -> String {
    var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
    style.timeZone = TimeZone(identifier: "UTC")!
    return date.formatted(style)
}

private func figure(_ ms: Double) -> String { "\(RTT.display(ms)) ms" }

// MARK: - Connection

/// What the target's name leads to, and which of its addresses is being measured.
struct ForwardCard: View {
    let target: PingTarget
    /// The addresses the checks are sent to now.
    let measured: Set<String>
    let live: Bool
    @Environment(\.palette) private var palette

    private var store: LookupStore { .shared }

    var body: some View {
        if !target.isLocal {
            Card(title: "Target address", accent: palette.color("color.section.network"), asking: store.addressPage?.asking(.forward, .names, .owner)) {
                if let n = store.address?.forward?.value?.addresses.count, n > 1 {
                    Text("\(n) addresses").font(.caption).foregroundStyle(palette.textWeak)
                }
            } content: { content }
                .task(id: target) { if live { await store.loadAddress(target.host) } }
        }
    }

    @ViewBuilder private var content: some View {
        if let found = store.address, let answer = found.forward {
            if let forward = answer.value {
                let addresses = forward.addresses.isEmpty && LookupStore.name(target) == nil ? [target.host] : forward.addresses
                VStack(alignment: .leading, spacing: 10) {
                    if forward.chain.count > 1 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(forward.chain[0]) is an alias of").font(.caption).foregroundStyle(palette.textWeak)
                            ForEach(forward.chain.dropFirst(), id: \.self) { alias in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Copies(text: alias) { Text(alias) }.font(.subheadline).foregroundStyle(palette.text)
                                    JumpButton(host: alias)
                                }
                            }
                        }
                    }
                    if addresses.isEmpty { Waiting(text: "This name has no address.") }
                    ForEach(addresses.prefix(mostRows), id: \.self) { row($0, names: found.names, choices: addresses.count) }
                    More(count: addresses.count)
                    if let ttl = forward.ttl {
                        Text("Can be cached for \(ttl) s").font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                    }
                    if case .found(let owner)? = found.owner {
                        Text(addresses.count > 1 ? "\(addresses[0]) is run by \(owner.name)" : "Run by \(owner.name)")
                            .font(.caption).foregroundStyle(palette.textWeak)
                    }
                }
            } else {
                Waiting(text: "The lookup went unanswered.")
            }
        } else {
            Waiting()
        }
    }

    private func row(_ address: String, names: [String: String], choices: Int) -> some View {
        Beside(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                CopyableAddress(address: address, font: .subheadline.weight(.medium).monospacedDigit(), color: palette.text)
                if let name = names[address], !name.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        CopyableAddress(address: name, font: .caption, color: palette.textWeak)
                        JumpButton(host: name)
                    }
                } else {
                    Text(names[address] == nil ? "…" : "No reverse name").font(.caption).foregroundStyle(palette.textWeak)
                }
            }
            .oneLine().truncationMode(.middle)
            Spacer(minLength: 0)
            // With one address there is nothing to tell apart.
            if choices > 1, measured.contains(address) {
                Text("testing this one").font(.caption.weight(.medium)).foregroundStyle(palette.severity(.ok)).unbroken()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Domain

/// The web server's certificate, on the port a browser would use.
private struct CertificateCard: View {
    let reading: CertificateReading?
    let asking: Asking?
    let host: String
    let port: UInt16
    /// Reached by address or on the person's own network, where a certificate that doesn't fit is usual.
    let lenient: Bool
    let now: Date
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Web certificate", accent: palette.color("color.section.network"), asking: asking) {
            Text(verbatim: "port \(port)").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                switch reading {
                case nil: Waiting(text: "Connecting…")
                case CertificateReading.none?: Waiting(text: "Nothing here serves HTTPS.")
                case .unanswered?: Waiting(text: "Nothing answered with a certificate.")
                case .found(let c, let ms)?:
                    CheckRow(level: level(c), name: title(c), detail: detail(c), value: figure(ms))
                    FactRow(name: "For", values: [c.subject], jumps: true)
                    if let issuer = c.issuer { FactRow(name: "Issued by", values: [issuer]) }
                    FactRow(name: "Expires", values: [day(c.expires)])
                }
            }
        }
    }

    private func level(_ c: Certificate) -> Headline.Level {
        switch c.fault {
        case nil: c.endsSoon(now) ? .warn : .fine
        case .expired, .notYetValid: lenient ? .warn : .bad
        case .untrusted, .wrongName: lenient ? .unknown : .bad
        }
    }

    private func title(_ c: Certificate) -> String {
        switch c.fault {
        case nil: c.endsSoon(now) ? "Valid, but ends soon" : "Valid"
        case .expired: "Expired"
        case .notYetValid: "Not valid yet"
        case .untrusted: "Not trusted"
        case .wrongName: "For another name"
        }
    }

    private func detail(_ c: Certificate) -> String {
        switch c.fault {
        case nil: "Browsers accept it for \(host)"
        case .expired, .notYetValid: "Browsers refuse it"
        case .untrusted: lenient ? "Usual for a router or NAS, which signs its own" : "It isn't signed by anyone this iPhone trusts"
        case .wrongName: lenient ? "Usual for an address: certificates are mostly for names" : "Browsers warn that it isn't for \(host)"
        }
    }
}

/// What can be said of an address, or of a name on the person's own network.
private struct PlaceView: View {
    let target: PingTarget
    let live: Bool
    let now: Date
    @Environment(\.palette) private var palette

    var body: some View {
        let place = LookupStore.shared.place
        VStack(alignment: .leading, spacing: 14) {
            if !target.isLocal {
                LookupHeadline(headline: place.flatMap { p in p.owner.flatMap { o in p.certificate.map { .address(target.host, owner: o, certificate: $0, now: now) } } })
                Card(title: "Network", accent: palette.color("color.section.latency"), asking: LookupStore.shared.placePage?.asking(.reverse, .owner)) {
                    Text("RDAP").font(.caption).foregroundStyle(palette.textWeak)
                } content: {
                    VStack(alignment: .leading, spacing: 8) {
                        switch place?.owner {
                        case nil: Waiting()
                        case .unlisted?: Waiting(text: "No registry lists it.")
                        case .unanswered?: Waiting(text: "The registry didn't answer.")
                        case .found(let o)?:
                            FactRow(name: "Run by", values: [o.name])
                            if let n = o.network, n != o.name { FactRow(name: "Network", values: [n]) }
                            if let c = o.country { FactRow(name: "Country", values: [Locale.current.localizedString(forRegionCode: c) ?? c]) }
                            FactRow(name: "Addresses", values: ["\(o.first) to \(o.last)"])
                        }
                        if let name = place?.reverse { FactRow(name: "Reverse name", values: [name.isEmpty ? "None" : name], copies: !name.isEmpty, jumps: true) }
                    }
                }
            }
            CertificateCard(reading: place?.certificate, asking: LookupStore.shared.placePage?.asking(.certificate), host: target.host, port: LookupStore.webPort(target), lenient: true, now: now)
            Text(target.isLocal ? "This is on your own network, so it has no public domain to look up."
                : "An address has no registration or name servers of its own. Type a domain to see those.")
                .font(.caption).foregroundStyle(palette.textWeak)
        }
        .task(id: target) { if live { await LookupStore.shared.loadPlace(target) } }
    }
}

/// The companies behind the target, one line each. The cards below have the details.
private struct WhoCard: View {
    let domain: LookupStore.Domain
    let zone: String
    let asking: Asking
    @Environment(\.palette) private var palette

    private var backers: LookupStore.Domain.Backers { domain.backers }

    var body: some View {
        Card(title: "Who runs this", accent: palette.color("color.section.latency"), asking: asking) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                web
                address
                dns
                mail
                registrar
                verified
            }
        }
    }

    @ViewBuilder private var web: some View {
        if backers.addresses == .unanswered {
            row("Web host", "The lookup went unanswered")
        } else if backers.addresses?.value == [] {
            row("Web host", "None", "The name has no address")
        } else if let w = backers.web {
            if let h = w.host {
                row("Web host", h)
                if let f = w.front { row("In front", f) }
            } else if let f = w.front {
                row("Web host", "Hidden behind \(f.name)", f.evidence)
            } else {
                row("Web host", "Couldn't tell")
            }
        } else {
            row("Web host", nil)
        }
    }

    @ViewBuilder private var address: some View {
        if let first = backers.addresses?.value?.first {
            switch backers.owner {
            case nil: row("IP address", nil)
            case .found(let o)?: row("IP address", o.name, first)
            case .unlisted?: row("IP address", "No registry lists it", first)
            case .unanswered?: row("IP address", "The registry didn't answer", first)
            }
        }
    }

    @ViewBuilder private var dns: some View {
        if domain.servers == .unanswered {
            row("DNS", "The lookup went unanswered")
        } else if let servers = domain.servers?.value {
            let found = DNSHost.read(servers: servers.map(\.host), zone: zone)
            if found.isEmpty { row("DNS", "Couldn't tell") }
            ForEach(Array(found.enumerated()), id: \.offset) { i, p in row(i == 0 ? "DNS" : "", p) }
        } else {
            row("DNS", nil)
        }
    }

    @ViewBuilder private var mail: some View {
        switch backers.route {
        case nil: row("Mail", nil)
        case .refused?: row("Mail", "Takes no mail")
        case .itself?: row("Mail", "No mail servers listed")
        case .unanswered?: row("Mail", "The lookup went unanswered")
        case .servers?:
            if let m = backers.mail {
                if let b = m.boxes { row("Mail", b) } else if let f = m.filter { row("Mail", "Hidden behind \(f.name)", f.evidence) }
                if m.boxes != nil, let f = m.filter { row("Mail filter", f) }
                if !m.senders.isEmpty { row("Also sends", m.senders.joined(separator: ", "), "Allowed by its SPF record") }
            }
        }
    }

    @ViewBuilder private var registrar: some View {
        switch domain.registration {
        case nil: row("Registrar", nil)
        case .found(let r)?: row("Registrar", r.registrar ?? "Not named")
        case .notOffered?, .withheld?: row("Registrar", "Not published by this registry")
        case .missing?: row("Registrar", "The registry has no record of it")
        case .unanswered?: row("Registrar", "The registry didn't answer")
        }
    }

    /// Left out where there are none; the TXT card says what became of the lookup.
    @ViewBuilder private var verified: some View {
        let services = VerifiedServices.read(domain.texts?.texts ?? [])
        if !services.isEmpty {
            row("Verified with", services.joined(separator: ", "), "Its TXT records prove control of the domain to these. Some may no longer be used.")
        }
    }

    private func row(_ name: String, _ p: Party) -> some View { row(name, p.sure ? p.name : "Probably \(p.name)", p.evidence) }

    private func row(_ name: String, _ value: String?, _ evidence: String? = nil) -> some View { EvidenceRow(name: name, value: value, evidence: evidence) }
}

/// A finding, and what it was told from.
private struct EvidenceRow: View {
    let name: String
    /// Nil while asking.
    let value: String?
    var evidence: String?
    /// False inside a button of its own.
    var copies = true
    @Environment(\.palette) private var palette

    var body: some View {
        Beside(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(.subheadline).foregroundStyle(palette.textWeak).column(92)
            VStack(alignment: .leading, spacing: 2) {
                line(value ?? "Looking up…", copies: copies && value != nil)
                    .font(.subheadline.weight(value == nil ? .regular : .medium))
                    .foregroundStyle(value == nil ? palette.textWeak : palette.text)
                if let evidence { line(evidence, copies: copies).font(.caption).foregroundStyle(palette.textWeak) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func line(_ text: String, copies: Bool) -> some View {
        let shown = text.printable(600)
        if copies { Copies(text: shown) { Text(shown) } } else { Text(shown) }
    }
}

extension EnvironmentValues {
    /// Screenshots only: every row of "Built with" open, since CI has no finger.
    @Entry var builtWithOpenPreview = false
}

/// What the target's website was made with, as far as its front page shows.
private struct BuiltWithCard: View {
    let reading: PageReading?
    let asking: Asking
    let host: String
    /// Kinds shown one finding a row.
    @State private var open: Set<BuiltWith.Kind> = []
    @Environment(\.builtWithOpenPreview) private var preview
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Built with", accent: palette.color("color.section.upload"), asking: asking) {
            if case .read(_, let last)? = reading, last != host {
                Text(last).font(.caption).foregroundStyle(palette.textWeak).oneLine().truncationMode(.middle).glowingToFit()
                JumpButton(host: last)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                switch reading {
                case nil: Waiting()
                case .unanswered?: Waiting(text: "Its front page couldn't be read over HTTPS.")
                case .refused(let status)?: Waiting(text: "The site didn't give the app its front page (status \(status)). Some turn away anything but a browser.")
                case .notHTML?: Waiting(text: "Its front page isn't HTML.")
                case .read(let b, _)?:
                    if b.tools.isEmpty { Waiting(text: "Nothing on its front page says.") }
                    ForEach(BuiltWith.Kind.allCases, id: \.self) { kind in rows(kind, b.tools.filter { $0.kind == kind }) }
                }
            }
        }
    }

    @ViewBuilder private func rows(_ kind: BuiltWith.Kind, _ tools: [BuiltWith.Tool]) -> some View {
        // A page can have dozens of these.
        if [.plugin, .library, .service].contains(kind), tools.count > 1, !preview, !open.contains(kind) {
            Button { open.insert(kind) } label: {
                EvidenceRow(name: title(kind), value: tools.map(shown).joined(separator: ", "), evidence: "Tap for what says so", copies: false)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            ForEach(Array(tools.enumerated()), id: \.offset) { i, t in
                EvidenceRow(name: i == 0 ? title(kind) : "", value: shown(t), evidence: t.evidence)
            }
        }
    }

    private func shown(_ t: BuiltWith.Tool) -> String { (t.sure ? "" : "Probably ") + [t.name, t.version].compactMap { $0 }.joined(separator: " ") }

    private func title(_ kind: BuiltWith.Kind) -> String {
        switch kind {
        case .site: "Site"
        case .plugin: "Plugins"
        case .framework: "Framework"
        case .build: "Build tool"
        case .library: "Libraries"
        case .service: "Services"
        case .server: "Server"
        case .leftover: "Left behind"
        }
    }
}

struct DomainView: View {
    let target: PingTarget
    let live: Bool
    /// The date expiry is counted from.
    let now: Date
    @Environment(\.palette) private var palette

    private var store: LookupStore { .shared }

    var body: some View {
        if let host = LookupStore.name(target) {
            VStack(alignment: .leading, spacing: 14) {
                switch store.domain?.zone {
                case nil: LookupHeadline(headline: nil)
                case .unanswered?: unknown(host, "The lookup went unanswered.")
                case .missing?: unknown(host, "\(host) isn't in any domain that DNS knows.")
                case .zone(let zone)?:
                    if let page = store.domainPage {
                        let d = page.content
                        LookupHeadline(headline: d.headline(host: host, now: now))
                        WhoCard(domain: d, zone: zone, asking: page.asking(.web, .mail, .servers, .registration, .texts))
                        BuiltWithCard(reading: d.page, asking: page.asking(.page), host: host)
                        registration(d.registration, d.contacts, page.asking(.registration))
                        CertificateCard(reading: d.certificate, asking: page.asking(.certificate), host: host, port: LookupStore.webPort(target), lenient: false, now: now)
                        servers(d, page.asking(.servers, .dnssec))
                        spread(d.spread, page.asking(.spread))
                        if host != zone { records(d.own, title: "Records of \(host)", page.asking(.own)) }
                        records(d.records, title: host == zone ? "Records" : "Records of \(zone)", page.asking(.records))
                        TextsCard(answer: d.texts, asking: page.asking(.texts))
                        ServiceRecordsCard(reading: d.services, asking: page.asking(.services))
                        HostnamesCard(domain: d, asking: page.asking(.names, .hostnames), now: now)
                    }
                }
            }
            .task(id: target) { if live { await store.loadDomain(host, port: LookupStore.webPort(target)) } }
        } else if LookupStore.isPlace(target) {
            PlaceView(target: target, live: live, now: now)
        } else {
            NoDomain(target: target)
        }
    }

    private func unknown(_ host: String, _ why: String) -> some View {
        Card(title: host, accent: palette.color("color.section.network"), asking: store.domainPage?.asking(.zone)) { Waiting(text: why) }
    }

    private func registration(_ reading: RegistrationReading?, _ contacts: LookupStore.Read<[Contact]>?, _ asking: Asking) -> some View {
        Card(title: "Registration", accent: palette.color("color.section.network"), asking: asking) {
            if case .found(let r)? = reading { Text(r.isWhois ? "whois" : "RDAP").font(.caption).foregroundStyle(palette.textWeak) }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                switch reading {
                case nil: Waiting()
                case .missing?: Waiting(text: "The registry has no record of it.")
                case .unanswered?: Waiting(text: "The registry didn't answer.")
                case .notOffered?: Waiting(text: "This registry offers neither RDAP nor whois, so its details can't be read.")
                case .withheld?: Waiting(text: "This registry's whois server doesn't give details to apps.")
                case .found(let r)?:
                    if let name = r.registrar { FactRow(name: "Registrar", values: [name]) }
                    if let d = r.expires { FactRow(name: "Expires", values: [day(d)]) }
                    if let d = r.registered { FactRow(name: "Registered", values: [day(d)]) }
                    if !r.status.isEmpty { FactRow(name: "Status", values: r.status) }
                    switch contacts {
                    case nil: FactRow(name: "Contacts", values: ["Looking up…"], copies: false)
                    case .unanswered?: FactRow(name: "Contacts", values: ["The registrar didn't answer"], copies: false)
                    case .read(let all)?:
                        if all.isEmpty { FactRow(name: "Contacts", values: ["Not public"], copies: false) }
                        ForEach(Array(all.enumerated()), id: \.offset) { _, c in contact(c) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func contact(_ c: Contact) -> some View {
        Text(c.roles.map(\.rawValue).joined(separator: ", ").localizedCapitalized).font(.caption).foregroundStyle(palette.textWeak).padding(.top, 4)
        let facts: [(String, String?)] = [("Name", c.name), ("Company", c.organization), ("Email", c.email), ("Phone", c.phone), ("Address", c.address), ("Form", c.form)]
        ForEach(facts.filter { $0.1 != nil }, id: \.0) { FactRow(name: $0.0, values: [$0.1 ?? ""]) }
    }

    private func servers(_ d: LookupStore.Domain, _ asking: Asking) -> some View {
        Card(title: "Name servers", accent: palette.color("color.section.latency"), asking: asking) {
            Text("asked directly").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if d.servers == .unanswered {
                    Waiting(text: "The lookup went unanswered.")
                } else if let servers = d.servers?.value {
                    if servers.isEmpty { Waiting(text: "None were found.") }
                    ForEach(servers, id: \.host, content: server)
                    if case .found(let r)? = d.registration, let m = RegistryMismatch(registry: r.nameServers, domain: servers.map(\.host)) {
                        let parts = [m.onlyRegistry.isEmpty ? nil : "Only in the registration: \(m.onlyRegistry.listed())",
                                     m.onlyDomain.isEmpty ? nil : "Only in the NS records: \(m.onlyDomain.listed())"]
                        CheckRow(level: .warn, name: "The registration doesn't match", detail: parts.compactMap { $0 }.joined(separator: ". "),
                                 copies: parts.compactMap { $0 }.joined(separator: ". "))
                    }
                } else {
                    Waiting()
                }
                switch d.dnssec {
                case nil: CheckRow(level: .unknown, name: "DNSSEC", detail: "Looking up…")
                case .signed?: CheckRow(level: .fine, name: "DNSSEC", detail: "Signed, and the signatures hold")
                case .unsigned?: CheckRow(level: .unknown, name: "DNSSEC", detail: "Not signed")
                case .incomplete?: CheckRow(level: .warn, name: "DNSSEC", detail: "Signed, but the registry has no DS record for it, so nobody checks the signatures")
                case .broken?: CheckRow(level: .bad, name: "DNSSEC", detail: "The signatures don't hold, so resolvers that check them refuse to answer")
                case .unanswered?: CheckRow(level: .unknown, name: "DNSSEC", detail: "The lookup went unanswered")
                }
            }
        }
    }

    /// Whether a change to the domain has reached the rest of the internet.
    private func spread(_ readings: [Spread]?, _ asking: Asking) -> some View {
        Card(title: "Public resolvers", accent: palette.color("color.section.latency"), asking: asking) {
            Text("against the name servers").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let readings {
                    if readings.isEmpty { Waiting(text: "The name servers didn't answer, so there is nothing to compare with.") }
                    ForEach(readings, id: \.resolver.address) { r in
                        switch r.outcome {
                        case .same: CheckRow(level: .fine, name: r.resolver.name, detail: "Same as the name servers")
                        case .pool: CheckRow(level: .fine, name: r.resolver.name, detail: "Other addresses, from the same pool as the name servers'")
                        case .unanswered: CheckRow(level: .unknown, name: r.resolver.name, detail: "No answer")
                        case .different(let d): CheckRow(level: .unknown, name: r.resolver.name, detail: d.map(\.told).joined(separator: "\n"),
                                                              copies: d.map(\.told).joined(separator: "\n"))
                        }
                    }
                    if readings.contains(where: { if case .different = $0.outcome { true } else { false } }) {
                        Text("After a change, old answers last until they expire. Some sites answer each place differently on purpose.")
                            .font(.caption).foregroundStyle(palette.textWeak).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Waiting()
                }
            }
        }
    }

    private func server(_ s: NameServerReading) -> some View {
        switch s.outcome {
        case .answered(let ms, let serial): CheckRow(level: .fine, name: s.host, detail: "Version \(serial)", value: figure(ms), copies: s.host)
        case .lame(let ms): CheckRow(level: .unknown, name: s.host, detail: "Answers, but not for this domain", value: figure(ms), copies: s.host)
        case .silent: CheckRow(level: .unknown, name: s.host, detail: "No answer", copies: s.host)
        case .noAddress: CheckRow(level: .unknown, name: s.host, detail: "This name has no address", copies: s.host)
        }
    }

    private func records(_ rows: [LookupStore.Domain.Row]?, title: String, _ asking: Asking) -> some View {
        Card(title: title, accent: palette.color("color.section.upload"), asking: asking) {
            VStack(alignment: .leading, spacing: 8) {
                if let rows {
                    ForEach(rows, id: \.type) { row in
                        FactRow(name: "\(row.type)".uppercased(), values: values(row.answer, row.type), copies: !row.answer.records.isEmpty)
                    }
                } else {
                    Waiting()
                }
            }
        }
    }

    private func values(_ answer: DNSAnswer, _ type: RecordType) -> [String] {
        switch answer {
        case .none: ["None"]
        case .failed: ["No answer"]
        case .records(let r):
            r.filter { $0.type == type }.map(\.value.shown)
        }
    }
}

/// Every server the SPF record lets send, by the record that names it.
private struct SendersCard: View {
    let senders: SPFSenders?
    let asking: Asking
    let domain: String
    private static let step = 12
    @State private var most = SendersCard.step
    @Environment(\.palette) private var palette

    var body: some View {
        let addresses = senders?.addresses ?? []
        Card(title: "Servers SPF allows", accent: palette.color("color.section.upload"), asking: asking) {
            if !addresses.isEmpty {
                Text("\(addresses.count)").font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                Copies(text: addresses.joined(separator: "\n").printable(.max, lines: .max)) {
                    Text("Copy all").padding(.leading, 6).padding(.vertical, 8)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(palette.text)
                .padding(.vertical, -8)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let senders {
                    if senders.letsEveryoneSend {
                        CheckRow(level: .warn, name: "Everyone may send", detail: "A record below ends in +all, so mail from any server passes SPF as \(domain)")
                    }
                    ForEach(Array(senders.sources.prefix(most).enumerated()), id: \.offset) { i, source in
                        if i > 0 { Divider().overlay(palette.cardEdge) }
                        row(source)
                    }
                    if senders.sources.count > most {
                        ShowMore(title: "Show \(min(Self.step, senders.sources.count - most)) more") { most += Self.step }
                    }
                    if senders.isCut {
                        Text("Too long to list whole").font(.caption).foregroundStyle(palette.textWeak)
                    }
                } else {
                    Waiting()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ source: SPFSenders.Source) -> some View {
        let lines = source.lines
        let about = [MailHost.sender(source.name), source.via.map { "Included by \($0)" }].compactMap { $0 }.joined(separator: ". ")
        return VStack(alignment: .leading, spacing: 4) {
            Copies(text: source.name.printable(300)) { Text(source.name.printable(300)) }
                .font(.subheadline.weight(.medium)).foregroundStyle(palette.text)
            if !about.isEmpty { Text(about.printable(400)).font(.caption).foregroundStyle(palette.textWeak) }
            ForEach(Array(lines.prefix(mostRows).enumerated()), id: \.offset) { _, line in
                let shown = line.printable(1500)
                Copies(text: shown) { Text(shown).multilineTextAlignment(.leading) }
                    .font(.caption.monospaced()).foregroundStyle(palette.textWeak)
            }
            More(count: lines.count)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Every TXT record, whole, a row each. A tap copies one, and a button all of them.
private struct TextsCard: View {
    let answer: DNSAnswer?
    let asking: Asking
    /// Few domains have more, and each row is laid out whether or not it is on screen.
    private static let step = 100
    @State private var most = TextsCard.step
    @Environment(\.palette) private var palette

    var body: some View {
        let records = answer?.records.filter { $0.type == .txt }.map(\.value.shown) ?? []
        Card(title: "TXT records", accent: palette.color("color.section.upload"), asking: asking) {
            if !records.isEmpty {
                Text("\(records.count)").font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                Copies(text: records.joined(separator: "\n")) {
                    // Room for a finger without a taller card.
                    Text("Copy all").padding(.leading, 6).padding(.vertical, 8)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(palette.text)
                .padding(.vertical, -8)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                switch answer {
                case nil: Waiting()
                case DNSAnswer.none?: Waiting(text: "None")
                case .failed?: Waiting(text: "No answer")
                case .records?:
                    ForEach(Array(records.prefix(most).enumerated()), id: \.offset) { i, record in
                        if i > 0 { Divider().overlay(palette.cardEdge) }
                        row(record)
                    }
                    if records.count > most {
                        ShowMore(title: "Show \(min(Self.step, records.count - most)) more") { most += Self.step }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ record: String) -> some View {
        Copies(text: record) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if let name = VerifiedServices.name(record) ?? (record.lowercased().hasPrefix("v=spf1") ? "SPF" : nil) {
                        Text(name).font(.subheadline.weight(.medium)).foregroundStyle(palette.text)
                    }
                    RecordText(record: record, font: .footnote, color: palette.textWeak)
                }
                Spacer(minLength: 0)
                Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(palette.textWeak).accessibilityHidden(true)
            }
        }
        .font(.subheadline).foregroundStyle(palette.text)
    }
}

/// Every name found at or under the domain, and whether public DNS still has it (spec rules/hostnames.md).
private struct HostnamesCard: View {
    let domain: LookupStore.Domain
    let asking: Asking
    let now: Date
    /// Of one name. Two or three of each family is common.
    private static let mostAddresses = 6
    @State private var only: Kind?
    @Environment(\.palette) private var palette

    /// What a row says, and what the buttons at the top choose by.
    private enum Kind: String, CaseIterable {
        case live = "Live", noAddress = "No address", absent = "Not in DNS", unclear = "Can't tell"

        init(_ state: Liveness) {
            self = switch state {
            case .live: .live
            case .noAddress: .noAddress
            case .absent: .absent
            case .everyName, .unanswered: .unclear
            }
        }
    }

    var body: some View {
        let all = domain.hostnames ?? [], cut = domain.names?.value?.more == true
        let shown = Array(all.prefix(domain.shown)), asked = shown.count { !$0.isPattern }, known = domain.answers.count
        Card(title: "Hostnames", accent: palette.color("color.section.network"), asking: asking) {
            if !all.isEmpty {
                Text(known < asked ? "checked \(known) of \(asked)" : cut ? "first \(all.count)" : "\(all.count)")
                    .font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                Copies(text: all.map(\.name).joined(separator: "\n")) {
                    Text("Copy all").padding(.leading, 6).padding(.vertical, 8)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(palette.text)
                .padding(.vertical, -8)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if domain.hostnames == nil {
                    Waiting()
                } else {
                    let counts = Dictionary(grouping: shown.compactMap { domain.answers[$0.name].map { Kind($0.state) } }, by: \.self).mapValues(\.count)
                    // A kind with no names left, after more were asked about, chooses nothing.
                    let chosen = only.flatMap { counts[$0] == nil ? nil : $0 }
                    if counts.count > 1 { choices(counts, chosen) }
                    let rows = chosen == nil ? shown : shown.filter { domain.answers[$0.name].map { Kind($0.state) } == chosen }
                    let drawn = Set(rows.map(\.name))
                    let certificates = Dictionary((domain.names?.value?.names ?? []).filter { drawn.contains($0.name) }.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
                    if all.isEmpty { Waiting(text: "None were found.") }
                    ForEach(Array(rows.enumerated()), id: \.element.name) { i, name in
                        if i > 0 { Divider().overlay(palette.cardEdge) }
                        row(name, certificates[name.name])
                    }
                    if all.count > shown.count {
                        ShowMore(title: "Show \(min(Liveness.atATime, all.count - shown.count)) more") { LookupStore.shared.moreHostnames() }
                    } else if cut {
                        note("There are more, which the app doesn't read.")
                    }
                    if domain.names == .unanswered { note("The certificate index didn't answer, so names are missing.") }
                    note("Live means that public DNS has an address for the name, not that a server answers. The list isn't complete.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(palette.textWeak).fixedSize(horizontal: false, vertical: true)
    }

    private func choices(_ counts: [Kind: Int], _ only: Kind?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                choice("All", nil, only)
                ForEach(Kind.allCases.filter { counts[$0] != nil }, id: \.self) { kind in choice("\(kind.rawValue) \(counts[kind] ?? 0)", kind, only) }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func choice(_ title: String, _ kind: Kind?, _ only: Kind?) -> some View {
        let chosen = kind == only
        return Button { self.only = kind } label: {
            Text(title).font(.footnote.weight(.medium)).monospacedDigit().lineLimit(1)
                .foregroundStyle(chosen ? palette.card : palette.text)
                .padding(.horizontal, 11).frame(minHeight: 32)
                .background(Capsule().fill(chosen ? palette.text : .clear))
                .overlay { Capsule().strokeBorder(chosen ? palette.text : palette.cardEdge) }
                // Room for a finger without a taller button.
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func row(_ name: Hostname, _ certificate: CertificateNames.Name?) -> some View {
        let shown = name.name.printable(300), (symbol, tint, state, why) = look(name)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            // The words beside it say the same.
            Image(systemName: symbol).foregroundStyle(tint).font(.subheadline).symbolSize().frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Copies(text: shown) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(shown).font(.subheadline.weight(.medium)).foregroundStyle(palette.text)
                        Text("\(Text(state).foregroundStyle(palette.text)) · \(why ?? origin(name, certificate))").font(.caption).foregroundStyle(palette.textWeak)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline).foregroundStyle(palette.text)
                .accessibilityElement(children: .combine)
                if let answer = domain.answers[name.name] { values(answer) }
            }
            Spacer(minLength: 0)
            JumpButton(host: name.name)
        }
    }

    /// What DNS gave: where it points, and its addresses. Not every one is drawn, since a name can have thousands.
    @ViewBuilder private func values(_ answer: Liveness.Answer) -> some View {
        let alias = answer.alias.map { [$0.printable(300)] } ?? []
        if !alias.isEmpty || !answer.addresses.isEmpty {
            Copies(text: (alias + answer.addresses).joined(separator: "\n")) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(alias, id: \.self) { Text("Alias of \($0)") }
                    ForEach(answer.addresses.prefix(Self.mostAddresses), id: \.self) { Text($0).monospacedDigit() }
                    if answer.addresses.count > Self.mostAddresses { Text("and \(answer.addresses.count - Self.mostAddresses) more") }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption).foregroundStyle(palette.textWeak)
            .accessibilityElement(children: .combine)
        }
    }

    /// Its mark, its state in words, and what is said in place of where it was found.
    private func look(_ name: Hostname) -> (symbol: String, tint: Color, state: String, why: String?) {
        if name.isPattern { return ("asterisk", palette.textWeak, "Covers any name", nil) }
        return switch domain.answers[name.name]?.state {
        case nil: ("circle.dotted", palette.textWeak, "Checking…", nil)
        case .live?: ("checkmark.circle.fill", palette.severity(.ok), "Live", nil)
        case .noAddress?: ("minus.circle", palette.textWeak, "No address", nil)
        case .absent?: ("minus.circle", palette.textWeak, "Not in public DNS", nil)
        case .everyName(let parent)?: ("questionmark.circle", palette.textWeak, "Can't tell", "\(parent.printable(300)) answers for every name")
        case .unanswered?: ("questionmark.circle", palette.textWeak, "Can't tell", "No answer")
        }
    }

    /// Where it was found, and until when a certificate holds.
    private func origin(_ name: Hostname, _ certificate: CertificateNames.Name?) -> String {
        var parts = name.sources.filter { $0 != .certificate || !name.sources.contains(.siteCertificate) }.map { source in
            switch source {
            case .siteCertificate: "site's certificate"
            case .certificate: "certificate"
            case .mailServer: "mail server"
            case .nameServer: "name server"
            case .alias: "alias"
            case .service: "service"
            }
        }
        if name.sources.contains(.siteCertificate), case .found(let c, _)? = domain.certificate {
            parts.append("\(c.expires < now ? "expired" : "expires") \(day(c.expires))")
        } else if let certificate {
            let date = day(Date(timeIntervalSince1970: Double(min(certificate.expires, 1_000_000)) * 86_400))
            if certificate.seen != nil {
                parts.removeAll { $0 == "certificate" }
                parts.append("seen \(date)")
            } else {
                // The last day a certificate holds is counted whole.
                parts.append("\(Double(certificate.expires) + 1 < now.timeIntervalSince1970 / 86_400 ? "expired" : "expires") \(date)")
            }
        }
        // A date isn't broken over two lines.
        let words = parts.map { part in
            part.contains { $0.isNumber } ? part.replacingOccurrences(of: " ", with: "\u{A0}") : part
        }.joined(separator: ", ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// The services the domain's SRV records name (spec rules/hostnames.md).
private struct ServiceRecordsCard: View {
    let reading: ServiceRecord.Reading?
    let asking: Asking
    private static let step = 12
    /// Of one service. A domain can name hundreds in all, with names as long as they come, and every row is laid out and kept in memory.
    private static let mostServers = 8
    @State private var most = ServiceRecordsCard.step
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Service records", accent: palette.color("color.section.latency"), asking: asking) {
            if let services = reading?.services, !services.isEmpty {
                Text("\(services.count)").font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                Copies(text: services.map(line).joined(separator: "\n").printable(.max, lines: .max)) {
                    Text("Copy all").padding(.leading, 6).padding(.vertical, 8)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(palette.text)
                .padding(.vertical, -8)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let reading {
                    if reading.services.isEmpty { Waiting(text: reading.unanswered == ServiceRecord.common.count ? "No answer" : "None were found.") }
                    ForEach(Array(reading.services.prefix(most).enumerated()), id: \.element.name) { i, service in
                        if i > 0 { Divider().overlay(palette.cardEdge) }
                        row(service)
                    }
                    if reading.services.count > most {
                        ShowMore(title: "Show \(min(Self.step, reading.services.count - most)) more") { most += Self.step }
                    }
                    let silent = reading.unanswered > 0 && reading.unanswered < ServiceRecord.common.count ? " \(reading.unanswered) went unanswered." : ""
                    Text("The app asks for \(ServiceRecord.common.count) common ones. Others can exist.\(silent)")
                        .font(.caption).foregroundStyle(palette.textWeak).fixedSize(horizontal: false, vertical: true)
                } else {
                    Waiting()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ service: ServiceRecord) -> String {
        ([service.name] + (service.servers.isEmpty ? ["not offered"] : service.servers.map { "\($0.host):\($0.port)" })).joined(separator: " ")
    }

    private func row(_ service: ServiceRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(service.title).font(.subheadline.weight(.medium)).foregroundStyle(palette.text)
            Text(service.name).font(.caption.monospaced()).foregroundStyle(palette.textWeak)
            if service.servers.isEmpty { Text("The domain says that it doesn't offer this").font(.caption).foregroundStyle(palette.textWeak) }
            ForEach(Array(service.servers.prefix(Self.mostServers).enumerated()), id: \.offset) { _, server in
                let host = server.host.printable(300)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Copies(text: host) {
                        Text("\(Text(host).foregroundStyle(palette.text)), port \(String(server.port))").foregroundStyle(palette.textWeak).multilineTextAlignment(.leading)
                    }
                    .font(.footnote)
                    Spacer(minLength: 0)
                    JumpButton(host: server.host)
                }
            }
            More(count: service.servers.count, most: Self.mostServers)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A DNS record as it is. SwiftUI hyphenates a word too long for a line, and that hyphen reads as part of a token,
/// so long words get invisible places to break instead.
private struct RecordText: View {
    let record: String
    let font: Font
    let color: Color

    var body: some View {
        Text(record.split(separator: " ", omittingEmptySubsequences: false).map { word in
            word.count > 30 ? word.map(String.init).joined(separator: "\u{200B}") : String(word)
        }.joined(separator: " "))
            .font(font.monospaced()).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(record)
    }
}

// MARK: - Email

struct EmailView: View {
    let target: PingTarget
    let live: Bool
    @State private var selector = ""
    @Environment(\.palette) private var palette

    private var store: LookupStore { .shared }

    var body: some View {
        if let host = LookupStore.name(target) {
            VStack(alignment: .leading, spacing: 14) {
                LookupHeadline(headline: store.email?.headline)
                if let page = store.emailPage, page.content.route != nil {
                    let e = page.content
                    sending(e, page.asking(.sending))
                    receiving(e, page.asking(.route, .receiving))
                    encryption(e, page.asking(.policy, .reports))
                    policy(e, page.asking(.spf, .dmarc, .keys))
                    if e.spf?.value?.record != nil { SendersCard(senders: e.senders, asking: page.asking(.senders), domain: e.domain) }
                    logo(e, page.asking(.bimi))
                }
            }
            .task(id: host) { if live { await store.loadEmail(host) } }
        } else if LookupStore.isPlace(target) {
            Card(title: "Mail server", accent: palette.color("color.section.latency"), asking: store.mailPage?.asking(.server)) {
                Text("port 25").font(.caption).foregroundStyle(palette.textWeak)
            } content: {
                VStack(alignment: .leading, spacing: 10) {
                    mail(store.mail)
                    note("SPF, DMARC and DKIM belong to domains. Type one to check them.")
                }
            }
            .task(id: target) { if live { await store.loadMail(target) } }
        } else {
            NoDomain(target: target)
        }
    }

    /// Most addresses take no mail, so silence isn't a fault.
    @ViewBuilder private func mail(_ mail: LookupStore.Mail?) -> some View {
        switch mail?.reading {
        case nil: Waiting(text: "Connecting…")
        case .greeted(let ms, let encrypts)?:
            CheckRow(level: encrypts ? .fine : .warn, name: target.host, detail: encrypts ? "Takes mail, encrypts" : "Takes mail, doesn't encrypt", value: figure(ms), copies: target.host)
        case .turnedAway(let ms)?: CheckRow(level: .fine, name: target.host, detail: "Answers, but turns this network away", value: figure(ms), copies: target.host)
        case .noAddress?: CheckRow(level: .unknown, name: target.host, detail: "This name has no address", copies: target.host)
        case .refused?: CheckRow(level: .unknown, name: target.host, detail: "Doesn't run a mail server", copies: target.host)
        case .silent?:
            CheckRow(level: .unknown, name: target.host, detail: mail?.blocked == true
                ? "Couldn't be tested: this network blocks port 25, as most home and cellular networks do" : "No mail server answers here")
        }
    }

    private func sending(_ e: LookupStore.Email, _ asking: Asking) -> some View {
        Card(title: "Sending", accent: palette.color("color.section.network"), asking: asking) {
            Text("over TLS").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            switch e.sending {
            case nil: Waiting(text: "Connecting…")
            case .secure(let s, let ms)?: CheckRow(level: .fine, name: s.host, detail: "\(port(s)), certificate trusted", value: figure(ms), copies: s.host)
            case .badCertificate(let s)?: CheckRow(level: .warn, name: s.host, detail: "\(port(s)), certificate not trusted", copies: s.host)
            case .noTLS(let s)?: CheckRow(level: .warn, name: s.host, detail: "Port \(s.port) doesn't offer TLS", copies: s.host)
            case .silent(let s)?: CheckRow(level: .warn, name: s.host, detail: "No answer on port \(s.port)", copies: s.host)
            case .notFound?:
                CheckRow(level: .unknown, name: "Not found", detail: "The domain doesn't publish its sending server, and the usual names didn't answer on ports 465 and 587.")
            case SendingReading.none?: CheckRow(level: .unknown, name: "None", detail: "The domain says it has no sending server.")
            }
        }
    }

    private func port(_ s: SendingServer) -> String { "Port \(s.port), \(s.security == .tls ? "TLS" : "STARTTLS")" }

    private func receiving(_ e: LookupStore.Email, _ asking: Asking) -> some View {
        Card(title: "Receiving", accent: palette.color("color.section.latency"), asking: asking) {
            Text("port 25").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                switch e.route {
                case .refused?: Waiting(text: "The domain says it takes no mail.")
                case .unanswered?: Waiting(text: "The lookup went unanswered.")
                default:
                    if let read = e.received?.servers {
                        ForEach(Array(read.enumerated()), id: \.offset) { _, r in server(r, blocked: e.received?.reach == .networkBlocks) }
                        if e.route == .itself { note("There is no MX record, so mail goes to the domain's own address.") }
                        if e.received?.reach == .networkBlocks {
                            note("A mail server known to be up didn't answer either, so this network blocks port 25. Most home and cellular networks do.")
                        }
                    } else {
                        Waiting(text: "Connecting…")
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(palette.textWeak).fixedSize(horizontal: false, vertical: true)
    }

    private func server(_ r: LookupStore.Email.Receiving, blocked: Bool) -> some View {
        let first = "Priority \(r.server.preference)"
        return switch r.reading {
        case .greeted(let ms, let encrypts):
            CheckRow(level: encrypts ? .fine : .warn, name: r.server.host, detail: "\(first), \(encrypts ? "encrypts" : "doesn't encrypt")", value: figure(ms), copies: r.server.host)
        case .turnedAway(let ms): CheckRow(level: .fine, name: r.server.host, detail: "\(first), answers but turns this network away", value: figure(ms), copies: r.server.host)
        case .noAddress: CheckRow(level: .bad, name: r.server.host, detail: "\(first), this name has no address", copies: r.server.host)
        case .refused, .silent:
            CheckRow(level: blocked ? .unknown : .bad, name: r.server.host, detail: "\(first), \(blocked ? "couldn't be tested" : "no answer")", copies: r.server.host)
        }
    }

    /// What the domain asks of senders about encryption. Both are optional, so their absence isn't a warning.
    private func encryption(_ e: LookupStore.Email, _ asking: Asking) -> some View {
        Card(title: "Encryption policy", accent: palette.color("color.section.network"), asking: asking) {
            VStack(alignment: .leading, spacing: 12) {
                switch e.policy {
                case nil: CheckRow(level: .unknown, name: "MTA-STS", detail: "Looking up…")
                case .unanswered?: CheckRow(level: .unknown, name: "MTA-STS", detail: "The lookup went unanswered")
                case MTASTS.Reading.none?: CheckRow(level: .unknown, name: "MTA-STS", detail: "Not set up, so senders may deliver without encryption")
                case .badRecord?: CheckRow(level: .warn, name: "MTA-STS", detail: "The DNS record isn't valid, so senders ignore the policy")
                case .noPolicy(let why)?:
                    let what = switch why {
                    case .unreachable: "didn't answer"
                    case .badCertificate: "has a certificate that isn't trusted"
                    case .status(let code): "answered with status \(code)"
                    case .invalid: "holds a policy that isn't valid"
                    }
                    CheckRow(level: .warn, name: "MTA-STS", detail: "mta-sts.\(e.domain) \(what), so new senders ignore the policy")
                case .found(let p)?:
                    let what = switch p.mode {
                    case .enforce: "Senders must encrypt"
                    case .testing: "Being tested: senders report problems but still deliver"
                    case .none: "Turned off"
                    }
                    CheckRow(level: p.missing.isEmpty ? .fine : p.mode == .enforce ? .bad : .warn, name: "MTA-STS",
                             detail: p.missing.isEmpty ? what : "\(what).\nIt leaves out \(p.missing.listed()).")
                }
                switch e.reports {
                case nil: CheckRow(level: .unknown, name: "TLS reports", detail: "Looking up…")
                case .unanswered?: CheckRow(level: .unknown, name: "TLS reports", detail: "The lookup went unanswered")
                case TLSReports.none?: CheckRow(level: .unknown, name: "TLS reports", detail: "Not set up, so nobody hears of failed encryption")
                case .badRecord?: CheckRow(level: .warn, name: "TLS reports", detail: "The DNS record isn't valid, so senders ignore it")
                case .found(let to)?: CheckRow(level: .fine, name: "TLS reports", detail: "Sent to \(to.listed())", copies: to.joined(separator: ", "))
                }
            }
        }
    }

    private func policy(_ e: LookupStore.Email, _ asking: Asking) -> some View {
        Card(title: "Who may send as \(e.domain)", accent: palette.color("color.section.upload"), asking: asking) {
            VStack(alignment: .leading, spacing: 12) {
                spf(e.spf, of: e.domain)
                dmarc(e.dmarc)
                dkim(e)
            }
        }
    }

    @ViewBuilder private func spf(_ read: LookupStore.Read<SPF>?, of domain: String) -> some View {
        switch read {
        case nil: CheckRow(level: .unknown, name: "SPF", detail: "Looking up…")
        case .unanswered?: CheckRow(level: .unknown, name: "SPF", detail: "The lookup went unanswered")
        case .read(let s)?:
            if let record = s.record {
                let rest = switch s.rest {
                case .fail: "Others are refused"
                case .softFail: "Others are marked suspicious"
                case .neutral, nil: "Says nothing about others"
                case .pass: "Lets anyone send"
                }
                let summary = "\(s.includes.isEmpty ? "" : "Includes \(s.includes.listed()). ")\(rest)."
                    // Counting stops at the limit, and the problem says so.
                    + (s.problems.contains(.tooManyLookups) ? "" : " \(s.lookups) of \(SPF.lookupLimit) lookups used.")
                CheckRow(level: s.problems.isEmpty && s.rest != .pass ? .fine : .warn, name: "SPF",
                         detail: ([summary] + s.problems.map { $0.explained(domain) + "." }).joined(separator: "\n"))
                raw(record)
            } else {
                CheckRow(level: .warn, name: "SPF", detail: "No record")
            }
        }
    }

    @ViewBuilder private func dmarc(_ read: DMARC.Reading?) -> some View {
        switch read {
        case nil: CheckRow(level: .unknown, name: "DMARC", detail: "Looking up…")
        case .unanswered?: CheckRow(level: .unknown, name: "DMARC", detail: "The lookup went unanswered")
        case .missing?: CheckRow(level: .warn, name: "DMARC", detail: "No record")
        case .several(let at)?: CheckRow(level: .warn, name: "DMARC", detail: "\(at) has more than one record, so receivers use none")
        case .found(let d)?:
            let what = switch d.policy {
            case .none: "Failing mail is delivered anyway"
            case .quarantine: "Failing mail goes to spam"
            case .reject: "Failing mail is refused"
            }
            let extra = [d.testing ? "Marked as a test, so not fully enforced." : nil, d.reports ? nil : "Nobody gets the reports."].compactMap { $0 }
            CheckRow(level: d.policy == DMARC.Policy.none ? .warn : .fine, name: "DMARC", detail: (["\(what)."] + extra).joined(separator: " "))
            raw(d.record)
        }
    }

    @ViewBuilder private func dkim(_ e: LookupStore.Email) -> some View {
        switch e.keys {
        case nil: CheckRow(level: .unknown, name: "DKIM", detail: "Trying common selectors…")
        case .unanswered?: CheckRow(level: .unknown, name: "DKIM", detail: "The lookup went unanswered")
        case .read(let keys)?:
            if keys.isEmpty {
                CheckRow(level: .unknown, name: "DKIM", detail: "No key under the common selectors. DNS can't list the others.")
            } else {
                CheckRow(level: keys.contains { !$0.revoked } ? .fine : .warn, name: "DKIM",
                         detail: "Keys: " + keys.map { $0.selector + ($0.revoked ? " (revoked)" : $0.testing ? " (testing)" : "") }.joined(separator: ", "))
            }
            ForEach(e.missed, id: \.self) { CheckRow(level: .warn, name: $0, detail: "No DKIM key under this selector") }
            TextField("Check another selector", text: $selector)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    let typed = selector.trimmingCharacters(in: .whitespaces).lowercased()
                    selector = ""
                    Task { await store.find(selector: typed) }
                }
                .padding(.leading, 30)
        }
    }

    /// The logo inboxes may show beside the domain's mail. Optional, so its absence isn't a warning.
    private func logo(_ e: LookupStore.Email, _ asking: Asking) -> some View {
        Card(title: "Brand logo", accent: palette.color("color.section.upload"), asking: asking) {
            Text("BIMI").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                switch e.bimi {
                case nil: CheckRow(level: .unknown, name: "Record", detail: "Looking up…")
                case .unanswered?: CheckRow(level: .unknown, name: "Record", detail: "The lookup went unanswered")
                case BIMI.Reading.none?: CheckRow(level: .unknown, name: "Record", detail: "Not set up, so inboxes show no logo of the domain's choosing")
                case .several(let at)?: CheckRow(level: .warn, name: "Record", detail: "\(at) has more than one, so inboxes use none")
                case .declined(let record, let perSender)?:
                    CheckRow(level: .fine, name: "Record", detail: perSender ? "The domain asks for a logo only on mail from some of its addresses" : "The domain asks for no logo")
                    raw(record)
                case .badRecord(let record)?:
                    CheckRow(level: .warn, name: "Record", detail: "It isn't valid, so inboxes ignore it")
                    raw(record)
                case .found(let b)?:
                    CheckRow(level: b.gap == nil ? .fine : .warn, name: "Record",
                             detail: b.gap == nil ? "Asks inboxes to show a logo" : "\(b.blocker ?? ""), so inboxes won't show the logo")
                    raw(b.record)
                    picture(b.logo)
                    certificate(b)
                }
            }
        }
    }

    @ViewBuilder private func picture(_ logo: BIMI.Logo) -> some View {
        switch logo {
        case .failed(let why): CheckRow(level: .warn, name: "Logo", detail: "It \(why.explained)")
        case .read(let l):
            CheckRow(level: l.problems.isEmpty ? .fine : .warn, name: "Logo",
                     detail: l.problems.isEmpty ? "In the form inboxes accept, \(l.size.formatted(.byteCount(style: .file)))"
                         : l.problems.map { $0.explained + "." }.joined(separator: "\n"))
            if let svg = l.svg { LogoPicture(svg: svg).padding(.leading, 30) }
        }
    }

    @ViewBuilder private func certificate(_ b: BIMI) -> some View {
        switch b.evidence {
        case .none: CheckRow(level: .unknown, name: "Certificate", detail: "None. Some inboxes, Gmail and Apple Mail among them, show only logos that have one")
        case .failed(let why): CheckRow(level: .warn, name: "Certificate", detail: "It \(why.explained)")
        case .read(let c, let faults, let revocation):
            CheckRow(level: faults.isEmpty ? .fine : .warn, name: c.kind == .verified ? "Verified Mark Certificate" : "Common Mark Certificate",
                     detail: faults.isEmpty ? "Signed by a known issuer, for this domain and this logo\(revocation == .clear ? ", and not revoked" : "")"
                         : faults.map { $0.explained(b.from) + "." }.joined(separator: "\n"))
            VStack(alignment: .leading, spacing: 6) {
                if let o = c.organization { FactRow(name: "For", values: [o]) }
                if let m = c.mark { FactRow(name: "Mark", values: [m]) }
                if let i = c.issuer { FactRow(name: "Issued by", values: [i]) }
                FactRow(name: "Expires", values: [day(c.expires)])
                if revocation == .unknown, !faults.contains(.untrusted) { note("Whether it was revoked couldn't be checked.") }
            }
            .padding(.leading, 30)
        }
    }

    private func raw(_ record: String) -> some View {
        let shown = record.printable(4096, lines: 1)
        return Copies(text: shown) { RecordText(record: shown, font: .caption2, color: palette.textWeak) }
            .font(.caption2).foregroundStyle(palette.textWeak)
            .padding(.leading, 30)
    }
}
#endif
