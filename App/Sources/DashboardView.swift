import BlinkengraphsCore
import SwiftUI
import UIKit

extension Dashboard {
    /// A Public Address lookup can't reach its server offline or behind a sign-in page.
    var publicAddressBlocked: String? {
        let domains = Set(findings.map(\.domain))
        if !path.satisfied || domains.contains(.offline) { return "Not while offline" }
        if captivePortal || domains.contains(.captivePortal) { return "After you sign in" }
        return nil
    }
}

#if os(iOS)
struct DashboardView: View {
    let dashboard: Dashboard
    /// `-anchor bottom` opens scrolled to the end, so screenshots can reach the Hop Traces.
    var anchorBottom = UserDefaults.standard.string(forKey: "anchor") == "bottom"
    @Environment(\.palette) private var palette
    /// Remembered; also settable at launch (`-range 24h`) for screenshots.
    @AppStorage("range") private var range: GraphRange = .fifteenMinutes
    @State private var showingSettings = false
    /// Bumped by Clear diagnostics so the Report menu rereads the saved reports.
    @State private var diagnosticsCleared = 0
    @AppStorage(Aggregate.storageKey) private var aggregate = SpecResources.defaults.graphAggregate
    @AppStorage(ProbeConfigSetting.key) private var probeConfig = ""
    /// The screen as it was when a scroll began. Redrawing every second under a moving finger
    /// made scrolling jitter, so updates wait until the scroll ends.
    @State private var frozen: Dashboard?
    /// The Link the chart shows; nil follows the default route.
    @State private var chartLink: BlinkengraphsCore.Link?
    /// The chart shows the first internet Probe on every Link instead (ADR 0014).
    @State private var compare = false

    var body: some View {
        let dashboard = frozen ?? self.dashboard
        // Once per refresh. The Probe cards always show the default-route Link, like the Verdict.
        let series = Series.all(dashboard, range: range, palette: palette, aggregate: aggregate)
        let shownLink = chartLink.flatMap { l in dashboard.links.contains { $0.link == l } ? l : nil }
        let chart = compare || shownLink != nil
            ? Series.all(dashboard, range: range, palette: palette, aggregate: aggregate, link: shownLink, compare: compare)
            : series
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        DeviceTestsBar()
                        VerdictBanner(dashboard: dashboard, signIn: ProbeConfigSetting.signInURL(probeConfig),
                                      reveal: { scroll.scrollTo(VerdictChart.detailID, anchor: .bottom) })
                        ConnectionChips(path: dashboard.path)
                        let line = PathLine(layout: dashboard.layout, stats: dashboard.stats, hops: dashboard.hops)
                        if PathCard.shows(line, on: dashboard) {
                            PathCard(line: line, link: dashboard.path.satisfied ? dashboard.path.link.kindName : nil)
                        }
                        NetworksCard(dashboard: dashboard, selected: shownLink ?? dashboard.path.link, compare: compare) { link in
                            withAnimation(.smooth) {
                                chartLink = link == dashboard.path.link ? nil : link
                                compare = false
                            }
                        }
                        LatencyCard(dashboard: dashboard, series: chart, range: $range, animate: frozen == nil,
                                    link: shownLink ?? dashboard.path.link, compare: $compare)
                        ProbeGrid(dashboard: dashboard, series: series, animate: frozen == nil)
                        if !dashboard.publicFamilies.isEmpty {
                            PublicAddressCard(readings: dashboard.publicAddress, families: dashboard.publicFamilies,
                                              blocked: dashboard.publicAddressBlocked)
                        }
                        ForEach(dashboard.layout.traced.filter { dashboard.hops[$0.probe] != nil }) { entry in
                            HopTraceCard(title: entry.name, rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames,
                                         period: dashboard.period(entry.probe))
                        }
                        Footer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                // `-anchor bottom` opens scrolled to the end, so screenshots can reach the Hop Traces.
                .environment(\.graphsHeld, frozen != nil)
                .defaultScrollAnchor(anchorBottom ? .bottom : .top)
                .onScrollPhaseChange { _, phase in
                    frozen = phase.isScrolling ? (frozen ?? still) : nil
                }
                .background(palette.background.ignoresSafeArea())
                .toolbar {
                    ToolbarItem(placement: .principal) { Wordmark(severity: dashboard.severity) }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        reportMenu
                        Button("Settings", systemImage: "gearshape") { showingSettings = true }
                    }
                }
                .toolbarBackground(palette.background, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $showingSettings) { SettingsView() }
            }
        }
        .tint(palette.color("color.section.network"))
        .sensoryFeedback(trigger: dashboard.severity ?? .ok) { old, new in new < old ? .warning : nil }
    }

    /// The screen as it is this instant: the last refresh is up to a second old, and the chart,
    /// which runs on the clock, would jump back to it.
    private var still: Dashboard {
        var still = dashboard
        if still.live { still.now = max(still.now, Date().timeIntervalSince1970) }
        return still
    }

    private var reportMenu: some View {
        Menu {
            Button("Copy report", systemImage: "doc.on.doc") { UIPasteboard.general.string = report(redact: false) }
            Button("Copy redacted report", systemImage: "eye.slash") { UIPasteboard.general.string = report(redact: true) }
            if FieldTest.shared.active {
                Button("Copy device test report", systemImage: "stethoscope") { UIPasteboard.general.string = FieldTest.shared.report() }
            }
            ShareLink(item: report(redact: false)) { Label("Share report", systemImage: "square.and.arrow.up") }
            // MetricKit hang and crash reports, for diagnosing a freeze (CrashReports).
            let _ = diagnosticsCleared
            let diagnostics = CrashReports.saved
            if !diagnostics.isEmpty {
                ShareLink(items: diagnostics) {
                    Label("Share diagnostics (\(diagnostics.count))", systemImage: "stethoscope")
                }
                Button("Clear diagnostics", systemImage: "trash", role: .destructive) {
                    CrashReports.clear()
                    diagnosticsCleared += 1
                }
            }
        } label: {
            Label("Report", systemImage: "doc.text.magnifyingglass")
        }
    }

    /// A plain-text snapshot for pasting into a bug report; redacted hides public addresses and names.
    private func report(redact: Bool) -> String {
        let path = dashboard.path
        let info = Bundle.main.infoDictionary
        let app = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        let connection = path.facts.map { ($0.label, $0.value) }
        return Report.text(ReportInput(
            generatedAt: .now,
            header: ["app \(app)", "spec \(SpecResources.specVersion)",
                     "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"],
            verdict: dashboard.findings, connection: connection, probes: dashboard.schedule.map(\.probe),
            stats: dashboard.stats, notSent: dashboard.notSent, hops: dashboard.hops, names: dashboard.hopNames,
            targets: dashboard.layout.addresses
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

// MARK: - Device Tests

#if os(iOS)
/// Shown while Device Tests record, with the two actions they need (spec rules/device-tests.md).
private struct DeviceTestsBar: View {
    @AppStorage(FieldTest.activeKey) private var recording = false
    @State private var copied = false
    @Environment(\.palette) private var palette

    var body: some View {
        if recording {
            HStack(spacing: 10) {
                Label("Device tests recording", systemImage: "record.circle")
                    .font(.footnote.weight(.semibold)).foregroundStyle(palette.severity(.warn))
                Spacer()
                Button(copied ? "Copied" : "Copy report") {
                    UIPasteboard.general.string = FieldTest.shared.report()
                    copied = true
                }
                .font(.footnote.weight(.semibold))
                Button("Stop") { FieldTest.shared.stop() }
                    .font(.footnote)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.card))
        }
    }
}
#endif

// MARK: - Verdict

struct VerdictBanner: View {
    let dashboard: Dashboard
    /// Opened by Sign in, shown with a Captive Portal Finding (spec rules/verdict.md).
    let signIn: URL?
    var reveal: () -> Void = {}
    /// The flow chart under the Verdict is open.
    @State private var expanded = false
    @Environment(\.verdictChartPreview) private var preview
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
        let portal = off ? nil : signIn.flatMap { url in findings.contains { $0.domain == .captivePortal } ? url : nil }
        VStack(alignment: .leading, spacing: 12) {
            let summary = VStack(alignment: .leading, spacing: 10) {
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
                        Text(off ? "Diagnostics off" : lead?.headline ?? "Measuring…")
                            .font(.system(.title3, design: palette.design, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    #if os(iOS)
                    if !dashboard.walk.isEmpty {
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.footnote.weight(.bold)).foregroundStyle(tint)
                            .rotationEffect(.degrees(open ? 180 : 0))
                            .padding(.top, 4)
                    }
                    #endif
                }
                ForEach(Array(rest.enumerated()), id: \.offset) { _, f in
                    Label(f.headline, systemImage: icon(f.severity))
                        .font(.subheadline)
                        .foregroundStyle(palette.severity(f.severity))
                }
            }
            .accessibilityElement(children: .combine)
            #if os(iOS)
            if dashboard.walk.isEmpty {
                summary
            } else {
                Button { withAnimation(.smooth) { expanded.toggle() } } label: { summary.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint(open ? "Hides how the Verdict was reached" : "Shows how the Verdict was reached")
            }
            #else
            summary
            #endif
            #if os(iOS)
            if let portal {
                // Opens in Safari, where the portal answers the plain-HTTP request with its page.
                Link(destination: portal) {
                    Label("Sign in", systemImage: "arrow.up.forward.app")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .accessibilityHint("Opens the network's sign-in page in Safari")
            }
            if open, !dashboard.walk.isEmpty { VerdictChart(dashboard: dashboard, tint: tint, reveal: reveal) }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.06)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .background {
                    // On the card alone: on the whole banner it is drawn for every label and box in the
                    // open flow chart, and mottled the card.
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(palette.card)
                        .shadow(color: tint.opacity(scheme == .dark ? 0.35 : 0.15), radius: 18, y: 4)
                }
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(tint.opacity(0.55), lineWidth: max(1, palette.borderWidth)))
        .animation(.smooth, value: lead)
    }

    private var open: Bool { expanded || preview != nil }

    private var symbol: String {
        switch dashboard.state {
        case .off: "pause.circle"
        case .paused: "pause.circle.fill"
        case .checking: "ellipsis.circle.fill"
        case .offline, .judged: icon(dashboard.severity ?? .ok)
        }
    }
}

extension EnvironmentValues {
    /// Screenshots only: the Verdict's flow chart open, since CI has no finger.
    @Entry var verdictChartPreview: VerdictChartPreview?
}

/// `open` shows the top of the chart; `detail` scrolls to the selected step's graph, once per shot name.
enum VerdictChartPreview: Equatable { case open, detail(String) }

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

struct ConnectionChips: View {
    let path: PathState
    @Environment(\.palette) private var palette

    var body: some View {
        #if os(tvOS)
        // The Siri Remote can't scroll a row that takes no focus, so the chips wrap instead.
        FlowLayout(spacing: 8) { chips }
        #else
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { chips }
                .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        #endif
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

#Preview("ISP loss") { DashboardView(dashboard: Demo.ispLoss.dashboard()) }
#Preview("Wi-Fi") { DashboardView(dashboard: Demo.wifi.dashboard()) }
#Preview("5G IPv6-only") { DashboardView(dashboard: Demo.cellular.dashboard()) }
#Preview("VPN") { DashboardView(dashboard: Demo.vpn.dashboard()) }
#Preview("Offline") { DashboardView(dashboard: Demo.offline.dashboard()) }

/// An address a tap copies, confirmed in place for a moment.
private struct CopyableAddress: View {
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
            Text(copied ? "Copied" : prefix + address)
                .font(font).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.opacity)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .accessibilityLabel(prefix + address)
        .accessibilityHint("Copies the address")
        #endif
    }
}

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
