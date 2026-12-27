import BlinkengraphsCore
import SwiftUI
import Target
import UIKit

#if os(tvOS)
extension Dashboard {
    /// A Public Address lookup can't reach its server offline or behind a sign-in page.
    var publicAddressBlocked: String? {
        let domains = Set(findings.map(\.domain))
        if !path.satisfied || domains.contains(.offline) { return "Not while offline" }
        if captivePortal || domains.contains(.captivePortal) { return "After you sign in" }
        return nil
    }
}
#endif

#if os(iOS)
/// One screen around one target (ADR 0035): the target, the Verdict, the Path to it, its checks,
/// then how this network reaches the internet.
struct DashboardView: View {
    let dashboard: Dashboard
    /// `-anchor bottom` opens scrolled to the end, so screenshots can reach the Hop Traces.
    var anchorBottom = UserDefaults.standard.string(forKey: "anchor") == "bottom"
    /// Screenshots only: text in the target box as if being typed, and Advanced open.
    var draft: String?
    var advancedOpen = false
    /// Screenshots only: scrolled this far down, 0 to 1.
    var scrolled: Double?
    /// Which of the target's views is open (ADR 0038).
    @State var view = TargetView.connection
    @Environment(\.palette) private var palette
    @State private var search: TargetSearch?
    @State private var showingSettings = false

    private var store: TargetStore { .shared }

    var body: some View {
        let plan = dashboard.plan ?? store.plan
        // Once per refresh. A check that has never answered has no line to draw.
        let series = Series.all(dashboard, range: .fifteenMinutes, palette: palette, aggregate: .p95)
            .filter { s in s.points.contains { $0.value != nil } }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TargetField(target: plan.target, search: $search, use: use)
                VStack(alignment: .leading, spacing: 14) {
                    Picker("View", selection: $view) {
                        ForEach(TargetView.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    switch view {
                    case .domain: DomainView(target: plan.target, live: dashboard.live, now: Date(timeIntervalSince1970: dashboard.now))
                    case .email: EmailView(target: plan.target, live: dashboard.live)
                    case .services: ServicesView(target: plan.target, address: address(plan.target))
                    case .connection:
                        AdvancedPanel(plan: plan, adapters: Set(dashboard.adapters.keys), reading: dashboard.reading, open: advancedOpen,
                                      change: store.set)
                        results
                        TargetLatencyCard(dashboard: dashboard, series: series)
                        if let reading = dashboard.reading { ChecksCard(reading: reading, dashboard: dashboard, series: series) }
                        ForwardCard(target: plan.target, measured: dashboard.targetAddresses, live: dashboard.live)
                        AddressCard(dashboard: dashboard)
                        SpeedCard(dashboard: dashboard)
                        ForEach(dashboard.traces) { entry in
                            HopTraceCard(title: "to \(entry.name)",
                                         rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames,
                                         missing: dashboard.missingAdapter(entry.probe), period: dashboard.period(entry.probe))
                        }
                    }
                    Footer()
                }
                // Room for the list to scroll clear of the keyboard, whatever is under it.
                .frame(minHeight: search == nil ? 0 : 800, alignment: .top)
                .opacity(search == nil ? 1 : 0.25)
                .allowsHitTesting(search == nil)
                .accessibilityHidden(search != nil)
                .overlay(alignment: .top) {
                    if let search {
                        // A tap beside the list is a way out, as Cancel is.
                        Color.clear.contentShape(Rectangle()).onTapGesture { close() }
                            .overlay(alignment: .top) {
                                TargetPicker(search: search, recents: draft == nil ? store.recents : Self.sampleRecents, use: use, forget: store.forget)
                            }
                            .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            // The last card clears the Settings button.
            .padding(.bottom, 84)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(anchorBottom ? .bottom : UnitPoint(x: 0.5, y: scrolled ?? 0))
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await LookupStore.shared.reload(view, plan.target, address: address(plan.target)) }
        // With no title bar, the cards would scroll through the clock.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(palette.background.ignoresSafeArea(edges: .top))
        }
        .background(palette.background.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            if search == nil { settingsButton }
        }
        .onAppear { if let draft { search = TargetSearch(typed: draft) } }
        .sheet(isPresented: $showingSettings) { SettingsView(dashboard: dashboard) }
        .tint(palette.color("color.section.network"))
        .sensoryFeedback(trigger: dashboard.severity ?? .ok) { old, new in new < old ? .warning : nil }
    }

    @ViewBuilder private var results: some View {
        VerdictHeadline(dashboard: dashboard, signIn: SpecResources.defaults.probeConfig.diagnostics.signInURL)
        PathColumn(dashboard: dashboard)
    }

    /// Where to connect for the target; the router is known by its address on this network.
    private func address(_ target: PingTarget) -> String? { target == .router ? dashboard.path.gateway : target.host }

    private var settingsButton: some View {
        Button { showingSettings = true } label: {
            Image(systemName: "gearshape.fill")
                .font(.title3)
                .foregroundStyle(palette.text)
                .frame(width: 52, height: 52)
                .background(Circle().fill(palette.card).shadow(color: .black.opacity(0.35), radius: 8, y: 3))
                .overlay(Circle().strokeBorder(palette.cardEdge, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20).padding(.bottom, 12)
        .accessibilityLabel("Settings")
    }

    private func use(_ target: PingTarget) {
        withAnimation(.smooth) {
            store.use(target)
            search = nil
        }
    }

    /// Screenshots only.
    private static let sampleRecents: Recents = {
        var r = Recents()
        for text in ["nas.local", "https://example.com:8443", "shop.example.com"] { PingTarget(text).map { r.use($0) } }
        return r
    }()

    private func close() { withAnimation(.smooth) { search = nil } }
}

extension Dashboard {
    /// A plain-text snapshot for pasting into a bug report; redacted hides public addresses and names.
    @MainActor
    func report(redact: Bool) -> String {
        let info = Bundle.main.infoDictionary
        let app = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        var header = ["app \(app)", "spec \(SpecResources.specVersion)",
                      "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"]
        if let plan { header.append("target \(plan.target.text)") }
        if targetShown == .waiting { header.append("no check of the target has answered") }
        return Report.text(ReportInput(
            generatedAt: .now, header: header,
            verdict: findings, connection: path.facts.map { ($0.label, $0.value) }, probes: schedule.map(\.probe),
            stats: stats, notSent: notSent, hops: hops, names: hopNames, targets: layout.addresses
        ), redact: redact)
    }
}
#endif

// MARK: - Header

/// The name with a status LED that blinks while probes run.
struct Wordmark: View {
    /// Nil while the Verdict judges nothing: Diagnostics off, Paused or Checking.
    let severity: Severity?
    @Environment(\.palette) private var palette

    var body: some View {
        let color = severity.map(palette.severity) ?? palette.textWeak
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
                .shadow(color: color, radius: 4 + palette.style.glow)
                .phaseAnimator([1.0, 0.35]) { led, opacity in led.opacity(opacity) } animation: { _ in
                    .easeInOut(duration: 0.9)
                }
            Text("blinkengraphs")
                .font(.system(.headline, design: palette.design, weight: .bold))
                .foregroundStyle(palette.text)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Verdict

#if os(tvOS)
struct VerdictBanner: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let findings = dashboard.findings, off = dashboard.diagnosticsOff
        // The Link the Verdict speaks for: the default route.
        let link = dashboard.path.satisfied ? dashboard.path.link.kindName : nil
        let lead = findings.min { $0.severity < $1.severity }
        let rest = findings.filter { $0 != lead }
        let tint = dashboard.severity.map(palette.severity) ?? palette.textWeak
        let radius = palette.cardRadius + 2
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: symbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(tint)
                        .symbolEffect(.pulse, isActive: lead?.severity == .crit)
                    VStack(alignment: .leading, spacing: 3) {
                        Text([link, lead.map { $0.rule == nil || !dashboard.state.isVerdict ? "Verdict" : $0.domain.name } ?? "Verdict"]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.8)
                            .foregroundStyle(tint)
                        Text(off ? "Diagnostics off" : dashboard.verdictTitle)
                            .font(.system(.title3, design: palette.design, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(Array(rest.enumerated()), id: \.offset) { _, f in
                    Label(PlainVerdict.headline(f), systemImage: icon(f.severity))
                        .font(.subheadline)
                        .foregroundStyle(palette.severity(f.severity))
                }
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.06)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .background {
                    // On the card alone: on the whole banner it is drawn for every label.
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(palette.card)
                        .shadow(color: tint.opacity(scheme == .dark ? 0.35 : 0.15), radius: 18, y: 4)
                }
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(tint.opacity(0.55), lineWidth: max(1, palette.borderWidth)))
        .animation(.smooth, value: lead)
    }

    private var symbol: String {
        switch dashboard.state {
        case .off: "pause.circle"
        case .paused: "pause.circle.fill"
        case .checking: "ellipsis.circle.fill"
        case .offline, .judged: icon(dashboard.severity ?? .ok)
        }
    }
}
#endif

extension FaultDomain {
    /// The banner's label for the domain; Siri says the same.
    var name: String {
        switch self {
        case .localLoad: "This device"
        case .lan: "Local network"
        case .isp: "ISP"
        case .dns: "DNS"
        case .remote: "Remote"
        case .icmpFiltering: "ICMP filtered"
        case .selfSaturation: "Upload saturated"
        case .offline: "Offline"
        case .vpn: "VPN"
        case .captivePortal: "Captive portal"
        case .clear: "All clear"
        case .paused: "Paused"
        case .checking: "Checking"
        }
    }
}

func icon(_ s: Severity) -> String {
    switch s {
    case .crit: "xmark.octagon.fill"
    case .warn: "exclamationmark.triangle.fill"
    case .ok: "checkmark.seal.fill"
    }
}

// MARK: - Connection

#if os(tvOS)
struct ConnectionChips: View {
    let path: PathState
    @Environment(\.palette) private var palette

    var body: some View {
        // Wrapped, not scrolled sideways: the Siri Remote can't scroll a row that takes no focus, and
        // in a card on iPhone the row ran past the card's edge.
        FlowLayout(spacing: 8) { chips }
    }

    @ViewBuilder private var chips: some View {
        if !path.satisfied {
            chip("No network path", "wifi.slash", tint: palette.severity(.crit))
        } else {
            ForEach(path.shownInterfaces, id: \.self) { chip($0, symbol($0)) }
            if path.ipv4 { chip("IPv4", "4.circle") }
            if path.ipv6 { chip("IPv6", "6.circle") }
            if let gw = path.gateway { chip(gw, "point.3.connected.trianglepath.dotted") }
            // This device's own addresses, one of each family; an interface often holds several IPv6 ones.
            ForEach(localShown, id: \.self) { chip($0, "house") }
            if let q = path.linkQuality { chip(q, "waveform.path.ecg") }
            if path.expensive { chip("Metered", "dollarsign.circle") }
            if path.constrained { chip("Low Data", "tortoise") }
        }
    }

    private var localShown: [String] {
        [path.addresses.first { !$0.contains(":") }, path.addresses.first { $0.contains(":") }].compactMap { $0 }
    }

    /// One chip per kind. iOS lists every interface it could use, several cellular ones among them,
    /// and a VPN app's tunnel even when it carries nothing; VPN shows only when traffic goes through it.
    private func symbol(_ interface: String) -> String {
        switch interface {
        case "Wi-Fi": "wifi"
        case let s where s.hasPrefix("Cellular"): "antenna.radiowaves.left.and.right"
        case "Ethernet": "cable.connector"
        case "VPN": "lock.shield"
        default: "network"
        }
    }

    private func chip(_ text: String, _ symbol: String, tint: Color? = nil) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(tint ?? palette.text)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(palette.card))
            .overlay(Capsule().strokeBorder(tint?.opacity(0.6) ?? palette.cardEdge, lineWidth: 1))
    }
}

// MARK: - Public Address

/// spec rules/public-address.md, "Reading the answers".
struct PublicAddressCard: View {
    let readings: [IPFamily: PublicAddressReading]
    /// The Public Address members that are on.
    let families: [IPFamily]
    /// Why a lookup can't finish now, shown instead of "Looking up…" that would never end.
    var blocked: String?
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Public Address", accent: palette.color("color.section.upload")) {
            VStack(alignment: .leading, spacing: 10) {
                if families.contains(.ipv4) { row("IPv4", readings[.ipv4], family: "IPv4") }
                if families.contains(.ipv6) { row("IPv6", readings[.ipv6], family: "IPv6") }
            }
        }
    }

    private func row(_ label: String, _ r: PublicAddressReading?, family: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(palette.textWeak).frame(width: 36 * Platform.textScale, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                switch r?.state {
                case nil:
                    Text(blocked ?? "Looking up…").foregroundStyle(palette.textWeak)
                case .none?:
                    Text("No \(family) internet").foregroundStyle(palette.textWeak)
                case .nat64?:
                    Text("IPv6-only network with NAT64").foregroundStyle(palette.text)
                    if let a = r?.address { CopyableAddress(address: a, prefix: "shared IPv4 ", font: .caption, color: palette.textWeak) }
                case .agree?:
                    address(r?.address, asn: r?.asn)
                case .single?:
                    address(r?.address, asn: r?.asn)
                    Text("one source: \(r?.source == .dns ? "DNS" : "HTTPS") only")
                        .font(.caption).foregroundStyle(palette.textWeak)
                case .differ?:
                    if let a = r?.dns { CopyableAddress(address: a, prefix: "DNS ", color: palette.text) }
                    if let a = r?.https { CopyableAddress(address: a, prefix: "HTTPS ", color: palette.text) }
                    Label("DNS and HTTPS leave by different paths", systemImage: "arrow.triangle.branch")
                        .font(.caption).foregroundStyle(palette.severity(.warn))
                }
            }
            .font(.callout)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func address(_ a: String?, asn: String?) -> some View {
        if let a { CopyableAddress(address: a, color: palette.text) }
        if let asn { Text("AS\(asn)").font(.caption).foregroundStyle(palette.textWeak) }
    }
}
#endif

// MARK: - Shared card chrome

/// A card with the Windows panel's accent tick beside its title.
struct Card<Trailing: View, Content: View>: View {
    let title: String
    var accent: Color
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Capsule().fill(accent).frame(width: 3, height: 14)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                trailing
            }
            content
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous).fill(palette.card))
        .overlay {
            // The Theme's corner radius and border; a width of 0 draws none (spec tokens/README.md, "Style").
            if palette.borderWidth > 0 {
                RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                    .strokeBorder(palette.cardEdge, lineWidth: palette.borderWidth)
            }
        }
    }
}

extension Card where Trailing == EmptyView {
    init(title: String, accent: Color, @ViewBuilder content: () -> Content) {
        self.init(title: title, accent: accent, trailing: { EmptyView() }, content: content)
    }
}

struct Footer: View {
    @Environment(\.palette) private var palette

    var body: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Text("app \(version) · spec \(SpecResources.specVersion)")
            .font(.caption2).monospacedDigit()
            .foregroundStyle(palette.textWeak)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
    }
}


/// spec rules/probe-stats.md: displays show whole milliseconds.
func ms(_ v: Double?) -> String { v.map(RTT.display) ?? "—" }

func percent(_ loss: Double) -> String { "\(Int((loss * 100).rounded()))%" }

#if os(iOS)
#Preview("ISP loss") { DashboardView(dashboard: Demo.ispLoss.dashboard()) }
#Preview("Wi-Fi") { DashboardView(dashboard: Demo.wifi.dashboard()) }
#Preview("5G IPv6-only") { DashboardView(dashboard: Demo.cellular.dashboard()) }
#Preview("VPN") { DashboardView(dashboard: Demo.vpn.dashboard()) }
#Preview("Offline") { DashboardView(dashboard: Demo.offline.dashboard()) }
#endif

/// An address a tap copies, confirmed in place for a moment.
struct CopyableAddress: View {
    let address: String
    var prefix = ""
    var font: Font = .callout
    let color: Color
    @State private var copied = false

    var body: some View {
        #if os(tvOS)
        // No pasteboard on tvOS.
        Text(prefix + address).font(font).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        #else
        Button {
            UIPasteboard.general.string = address
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            // Over the address rather than in its place: a long one is shrunk to fit, so the word
            // alone was taller and the card grew while it showed.
            Text(prefix + address).lineLimit(1).minimumScaleFactor(0.7).opacity(copied ? 0 : 1)
                .overlay(alignment: .leading) { if copied { Text("Copied").lineLimit(1).fixedSize() } }
                .font(font).foregroundStyle(color)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .accessibilityLabel(prefix + address)
        .accessibilityHint("Copies the address")
        #endif
    }
}

#if os(tvOS)
/// Rows of views, left to right, starting a new row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var y: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            var row = rows.removeLast()
            if !row.items.isEmpty, row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
            rows.append(row)
        }
        return rows
    }
}
#endif
