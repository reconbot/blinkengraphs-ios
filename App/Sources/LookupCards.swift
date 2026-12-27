#if os(iOS)
import BlinkengraphsCore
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
            Text(headline?.title ?? waiting)
                .font(.system(.title2, design: palette.design, weight: .bold))
                .foregroundStyle(headline == nil || headline?.level == .unknown ? palette.text : tint)
            if let note = headline?.note { Text(note).font(.subheadline).foregroundStyle(palette.text) }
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
}

/// One thing that was tested, and what came of it.
private struct CheckRow: View {
    let level: Headline.Level
    let name: String
    let detail: String
    var value = ""
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: level.symbol).foregroundStyle(level.color(palette)).font(.subheadline).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.medium)).foregroundStyle(palette.text)
                Text(detail).font(.caption).foregroundStyle(palette.textWeak)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(value).font(.subheadline).monospacedDigit().foregroundStyle(palette.text).lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// A name and its value, or several under one name. Long presses copy the text.
struct FactRow: View {
    let name: String
    let values: [String]
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(.subheadline).foregroundStyle(palette.textWeak).frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                    Text(v).font(.subheadline).foregroundStyle(palette.text).textSelection(.enabled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Waiting: View {
    var text = "Looking up…"
    @Environment(\.palette) private var palette
    var body: some View { Text(text).font(.subheadline).foregroundStyle(palette.textWeak).frame(maxWidth: .infinity, alignment: .leading) }
}

/// Where the target isn't a public name, so there is no domain to look up.
private struct NoDomain: View {
    let target: PingTarget
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: target.name, accent: palette.color("color.section.network")) {
            Waiting(text: target.isLocal ? "This is on your own network, so it has no public domain. Type a name such as example.com above."
                : "This is an address, not a name. Type a name such as example.com above.")
        }
    }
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
            Card(title: "Target address", accent: palette.color("color.section.network")) {
                if let n = store.address?.forward?.addresses.count, n > 1 {
                    Text("\(n) addresses").font(.caption).foregroundStyle(palette.textWeak)
                }
            } content: { content }
                .task(id: target) { if live { await store.loadAddress(target.host) } }
        }
    }

    @ViewBuilder private var content: some View {
        if let found = store.address {
            if let forward = found.forward {
                let addresses = forward.addresses.isEmpty && LookupStore.name(target) == nil ? [target.host] : forward.addresses
                VStack(alignment: .leading, spacing: 10) {
                    if forward.chain.count > 1 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(forward.chain[0]) is an alias of").font(.caption).foregroundStyle(palette.textWeak)
                            ForEach(forward.chain.dropFirst(), id: \.self) {
                                Text($0).font(.subheadline).foregroundStyle(palette.text).textSelection(.enabled)
                            }
                        }
                    }
                    if addresses.isEmpty { Waiting(text: "This name has no address.") }
                    ForEach(addresses, id: \.self) { row($0, names: found.names, choices: addresses.count) }
                    if let ttl = forward.ttl {
                        Text("Can be cached for \(ttl) s").font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(address).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(palette.text).textSelection(.enabled)
                Text(names[address].map { $0.isEmpty ? "No reverse name" : $0 } ?? "…").font(.caption).foregroundStyle(palette.textWeak)
            }
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            // With one address there is nothing to tell apart.
            if choices > 1, measured.contains(address) {
                Text("testing this one").font(.caption.weight(.medium)).foregroundStyle(palette.severity(.ok)).fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Domain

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
                case .unanswered?: Waiting(text: "The lookup went unanswered. Pull down to try again.")
                case .missing?: Waiting(text: "\(host) isn't in any domain that DNS knows.")
                case .zone(let zone)?:
                    if let d = store.domain {
                        LookupHeadline(headline: d.registration.flatMap { r in d.servers.map { .domain(zone, registration: r, servers: $0, now: now) } })
                        registration(d.registration)
                        servers(d)
                        records(d.records)
                        texts(d.texts)
                    }
                }
            }
            .task(id: host) { if live { await store.loadDomain(host) } }
        } else {
            NoDomain(target: target)
        }
    }

    private func registration(_ reading: RegistrationReading?) -> some View {
        Card(title: "Registration", accent: palette.color("color.section.network")) {
            Text("RDAP").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                switch reading {
                case nil: Waiting()
                case .missing?: Waiting(text: "The registry has no record of it.")
                case .unanswered?: Waiting(text: "The registry didn't answer.")
                case .noRDAP?: Waiting(text: "This registry doesn't offer RDAP, so its details can't be read.")
                case .found(let r)?:
                    if let name = r.registrar { FactRow(name: "Registrar", values: [name]) }
                    if let d = r.expires { FactRow(name: "Expires", values: [day(d)]) }
                    if let d = r.registered { FactRow(name: "Registered", values: [day(d)]) }
                    if !r.status.isEmpty { FactRow(name: "Status", values: r.status) }
                }
            }
        }
    }

    /// The registry's day, whatever the phone's time zone.
    private func day(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = TimeZone(identifier: "UTC")!
        return date.formatted(style)
    }

    private func servers(_ d: LookupStore.Domain) -> some View {
        Card(title: "Name servers", accent: palette.color("color.section.latency")) {
            Text("asked directly").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let servers = d.servers {
                    if servers.isEmpty { Waiting(text: "None were found.") }
                    ForEach(servers, id: \.host, content: server)
                    if case .found(let r)? = d.registration, let m = RegistryMismatch(registry: r.nameServers, domain: servers.map(\.host)) {
                        let parts = [m.onlyRegistry.isEmpty ? nil : "Only in the registration: \(m.onlyRegistry.joined(separator: ", "))",
                                     m.onlyDomain.isEmpty ? nil : "Only in the NS records: \(m.onlyDomain.joined(separator: ", "))"]
                        CheckRow(level: .warn, name: "The registration doesn't match", detail: parts.compactMap { $0 }.joined(separator: ". "))
                    }
                } else {
                    Waiting()
                }
            }
        }
    }

    private func server(_ s: NameServerReading) -> some View {
        switch s.outcome {
        case .answered(let ms, let serial): CheckRow(level: .fine, name: s.host, detail: "Version \(serial)", value: figure(ms))
        case .lame(let ms): CheckRow(level: .unknown, name: s.host, detail: "Answers, but not for this domain", value: figure(ms))
        case .silent: CheckRow(level: .unknown, name: s.host, detail: "No answer")
        case .noAddress: CheckRow(level: .unknown, name: s.host, detail: "This name has no address")
        }
    }

    private func records(_ rows: [LookupStore.Domain.Row]?) -> some View {
        Card(title: "Records", accent: palette.color("color.section.upload")) {
            VStack(alignment: .leading, spacing: 8) {
                if let rows {
                    ForEach(rows, id: \.type) { row in
                        FactRow(name: "\(row.type)".uppercased(), values: values(row.answer, row.type))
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
            r.filter { $0.type == type }.map {
                switch $0.value {
                case .address(let s), .host(let s), .text(let s): s
                case .mail(let preference, let host): host.isEmpty ? "Takes no mail" : "\(preference) \(host)"
                case .authority(let primary, let serial): "\(primary), version \(serial)"
                case .issuer(let tag, let value): "\(tag) \(value)"
                case .service(_, let port, let host): "\(host):\(port)"
                }
            }
        }
    }

    /// Every TXT record, whole.
    private func texts(_ answer: DNSAnswer?) -> some View {
        let texts = answer.map { values($0, .txt) }
        return Card(title: "TXT records", accent: palette.color("color.section.upload")) {
            if case .records(let r)? = answer { Text("\(r.count { $0.type == .txt })").font(.caption).foregroundStyle(palette.textWeak) }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let texts {
                    ForEach(Array(texts.enumerated()), id: \.offset) { i, text in
                        if i > 0 { Divider().overlay(palette.cardEdge) }
                        Text(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(palette.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Waiting()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
                LookupHeadline(headline: headline)
                if let e = store.email {
                    sending(e)
                    receiving(e)
                    policy(e)
                }
            }
            .task(id: host) { if live { await store.loadEmail(host) } }
        } else {
            NoDomain(target: target)
        }
    }

    private var headline: Headline? {
        guard let e = store.email, let route = e.route, e.receiving != nil, let sending = e.sending, let spf = e.spf, let dmarc = e.dmarc else { return nil }
        return .email(e.domain, route: route, reach: e.reach, sending: sending, spf: spf.value, dmarc: dmarc)
    }

    private func sending(_ e: LookupStore.Email) -> some View {
        Card(title: "Sending", accent: palette.color("color.section.network")) {
            Text("over TLS").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            switch e.sending {
            case nil: Waiting(text: "Connecting…")
            case .secure(let s, let ms)?: CheckRow(level: .fine, name: s.host, detail: "\(port(s)), certificate trusted", value: figure(ms))
            case .badCertificate(let s)?: CheckRow(level: .warn, name: s.host, detail: "\(port(s)), certificate not trusted")
            case .noTLS(let s)?: CheckRow(level: .warn, name: s.host, detail: "Port \(s.port) doesn't offer TLS")
            case .silent(let s)?: CheckRow(level: .warn, name: s.host, detail: "No answer on port \(s.port)")
            case .notFound?:
                CheckRow(level: .unknown, name: "Not found", detail: "The domain doesn't publish its sending server, and the usual names didn't answer on ports 465 and 587.")
            case SendingReading.none?: CheckRow(level: .unknown, name: "None", detail: "The domain says it has no sending server.")
            }
        }
    }

    private func port(_ s: SendingServer) -> String { "Port \(s.port), \(s.security == .tls ? "TLS" : "STARTTLS")" }

    private func receiving(_ e: LookupStore.Email) -> some View {
        Card(title: "Receiving", accent: palette.color("color.section.latency")) {
            Text("port 25").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                switch e.route {
                case .refused?: Waiting(text: "The domain says it takes no mail.")
                case .unanswered?: Waiting(text: "The lookup went unanswered.")
                default:
                    if let read = e.receiving {
                        ForEach(Array(read.enumerated()), id: \.offset) { _, r in server(r, blocked: e.reach == .networkBlocks) }
                        if e.route == .itself { note("There is no MX record, so mail goes to the domain's own address.") }
                        if e.reach == .networkBlocks {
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
            CheckRow(level: encrypts ? .fine : .warn, name: r.server.host, detail: "\(first), \(encrypts ? "encrypts" : "doesn't encrypt")", value: figure(ms))
        case .turnedAway(let ms): CheckRow(level: .fine, name: r.server.host, detail: "\(first), answers but turns this network away", value: figure(ms))
        case .noAddress: CheckRow(level: .bad, name: r.server.host, detail: "\(first), this name has no address")
        case .refused, .silent:
            CheckRow(level: blocked ? .unknown : .bad, name: r.server.host, detail: "\(first), \(blocked ? "couldn't be tested" : "no answer")")
        }
    }

    private func policy(_ e: LookupStore.Email) -> some View {
        Card(title: "Who may send as \(e.domain)", accent: palette.color("color.section.upload")) {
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
                let summary = "\(s.includes.isEmpty ? "" : "Includes \(s.includes.joined(separator: ", ")). ")\(rest). \(s.lookups) of \(SPF.lookupLimit) lookups used."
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

    private func raw(_ record: String) -> some View {
        Text(record).font(.system(.caption2, design: .monospaced)).foregroundStyle(palette.textWeak)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 30)
    }
}
#endif
