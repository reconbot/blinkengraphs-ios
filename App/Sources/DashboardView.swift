import BlinkengraphsCore
import Lookups
import SwiftUI
import Target
import UIKit

#if os(iOS)
/// One screen around one target (ADR 0035): the target, the Verdict, the Path to it, its checks,
/// then how this network reaches the internet.
struct DashboardView: View {
    let dashboard: Dashboard
    /// `-anchor bottom` opens scrolled to the end, so screenshots can reach the Hop Traces.
    var anchorBottom = UserDefaults.standard.string(forKey: "anchor") == "bottom"
    /// Screenshots only: text in the target box as if being typed, and Advanced open.
    var draft: String?
    /// Screenshots only: the target box as a tap opens it, with the keyboard up.
    var picking = false
    var advancedOpen = false
    /// Screenshots only: scrolled this far down, 0 to 1.
    var scrolled: Double?
    /// Which of the target's views is open (ADR 0038).
    @State var view = TargetView.connection
    @Environment(\.palette) private var palette
    @State private var search: TargetSearch?
    @State private var showingSettings = false

    private var store: TargetStore { .shared }

    var body: some View { ScrollViewReader { page($0) } }

    @ViewBuilder private func page(_ scroll: ScrollViewProxy) -> some View {
        let plan = dashboard.plan ?? store.plan
        // Once per refresh. A check that has never answered has no line to draw.
        let series = Series.all(dashboard, palette: palette)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TargetField(target: plan.target, search: $search, use: use).id(Self.top)
                VStack(alignment: .leading, spacing: 14) {
                    AboveButton(target: plan.target, live: dashboard.live)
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
                        TargetLatencyCard(dashboard: dashboard, series: series).onTube()
                        if let reading = dashboard.reading { ChecksCard(reading: reading, dashboard: dashboard, series: series).onTube() }
                        ForwardCard(target: plan.target, measured: dashboard.targetAddresses, live: dashboard.live).onTube()
                        AddressCard(dashboard: dashboard).onTube()
                        SpeedCard(dashboard: dashboard).onTube()
                        ForEach(dashboard.traces) { entry in
                            HopTraceCard(title: "to \(entry.name)",
                                         rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames,
                                         missing: dashboard.missingAdapter(entry.probe), period: dashboard.period(entry.probe))
                                .onTube()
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
                                TargetPicker(search: search, recents: draft == nil && !picking ? store.recents : Self.sampleRecents, use: use, forget: store.forget)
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
        .environment(\.jump, Jump(from: plan.target) { target in
            use(target)
            // The button can be far down a page that is about to be another target's.
            withAnimation(.smooth) { scroll.scrollTo(Self.top, anchor: .top) }
        })
        .task(id: plan.target) { if dashboard.live { await LookupStore.shared.loadAbove(plan.target) } }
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
        .onAppear {
            if let draft { search = TargetSearch(typed: draft) }
            if picking { search = TargetSearch(from: plan.target) }
        }
        .sheet(isPresented: $showingSettings) { SettingsView(dashboard: dashboard) }
        .tint(palette.color("color.section.network"))
        .sensoryFeedback(trigger: dashboard.severity ?? .ok) { old, new in new < old ? .warning : nil }
    }

    @ViewBuilder private var results: some View {
        VerdictHeadline(dashboard: dashboard, signIn: SpecResources.defaults.probeConfig.diagnostics.signInURL).onTube()
        PathColumn(dashboard: dashboard).onTube()
    }

    /// Where to connect for the target; the router is known by its address on this network.
    private func address(_ target: PingTarget) -> String? { target == .router ? dashboard.path.gateway : target.host }

    private var settingsButton: some View {
        Button { showingSettings = true } label: {
            Image(systemName: "gearshape.fill")
                .font(.title3).symbolSize()
                .foregroundStyle(palette.text)
                .frame(width: 52, height: 52)
                .background(Circle().fill(palette.card).shadow(color: .black.opacity(0.35), radius: 8, y: 3))
                .overlay(Circle().strokeBorder(palette.cardEdge, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20).padding(.bottom, 12)
        .accessibilityLabel("Settings")
    }

    private static let top = "top"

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
        #if os(iOS)
        if let ended = LastRun.shared.note { header.append(ended) }
        #endif
        if let plan { header.append("target \(plan.target.text)") }
        if targetShown == .waiting { header.append("no check of the target has answered") }
        return Report.text(ReportInput(
            generatedAt: .now, header: header,
            verdict: findings, connection: path.facts.map { ($0.label, $0.value) }, probes: schedule.map(\.probe),
            stats: stats, notSent: notSent, hops: hops, names: hopNames, targets: layout.addresses
        ), redact: redact)
    }

    /// What the views show of the target, and every request made for them with its reply. Redacted leaves the replies
    /// out: a server may greet the person by address, in any form.
    @MainActor
    func lookupReport(redact: Bool) -> String {
        guard let target = plan?.target else { return "" }
        var out = ["", "What the tabs show  (- is absent or not known yet)"]
        let views = LookupStore.shared.outline(target, now: .now)
        if views.isEmpty { out.append("  none was opened") }
        for (view, text) in views { out += ["", view, text] }
        out += ["", "Speed test", Outline.text(SpeedTest.shared.state)]
        out += ["", "Requests and replies, oldest first" + (redact ? ", replies left out" : "")]
        out.append(LookupLog.shared.text(host: target.host, replies: !redact))
        let text = out.joined(separator: "\n") + "\n"
        guard redact else { return text }
        let red = Redactor(targets: [target.host])
        return Set(publicAddress.values.flatMap { [$0.address, $0.dns, $0.https].compactMap { $0 } }).reduce(text) { $0.replacingOccurrences(of: $1, with: red.address($1)) }
    }
}
#endif

extension FaultDomain {
    /// What Siri calls it.
    var name: String {
        switch self {
        case .localLoad: "This device"
        case .lan: "Local network"
        case .isp: "ISP"
        case .internet: "Internet"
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

// MARK: - Shared card chrome

/// A card with the Windows panel's accent tick beside its title.
struct Card<Trailing: View, Content: View>: View {
    let title: String
    var accent: Color
    /// For a card of lookups: its button to ask again.
    var asking: Asking?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Beside(spacing: 8) {
                HStack(spacing: 8) {
                    Capsule().fill(accent).frame(width: 3, height: 14)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.text)
                        .oneLine()
                        .truncationMode(.middle).glowingToFit()
                }
                Spacer(minLength: 8)
                trailing
                #if os(iOS)
                if let asking { AskAgain(title: title, asking: asking) }
                #endif
            }
            content
            if let kept = asking?.status.keptFrom {
                Text("The last try got fewer answers, so this shows those from \(kept.formatted(date: .omitted, time: .shortened)).")
                    .font(.caption).foregroundStyle(palette.textWeak).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    init(title: String, accent: Color, asking: Asking? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, accent: accent, asking: asking, trailing: { EmptyView() }, content: content)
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
#if DEBUG
#Preview("ISP loss") { DashboardView(dashboard: Demo.ispLoss.dashboard()) }
#Preview("Wi-Fi") { DashboardView(dashboard: Demo.wifi.dashboard()) }
#Preview("5G IPv6-only") { DashboardView(dashboard: Demo.cellular.dashboard()) }
#Preview("VPN") { DashboardView(dashboard: Demo.vpn.dashboard()) }
#Preview("Offline") { DashboardView(dashboard: Demo.offline.dashboard()) }
#endif
#endif

/// An address a tap copies, on one line.
struct CopyableAddress: View {
    let address: String
    var prefix = ""
    var font: Font = .callout
    let color: Color

    var body: some View {
        let text = Text(prefix + address).oneLine().minimumScaleFactor(0.7).glowingToFit()
        #if os(tvOS)
        // No pasteboard on tvOS.
        text.font(font).foregroundStyle(color)
        #else
        Copies(text: address) { text }
            .font(font).foregroundStyle(color)
            .accessibilityLabel(prefix + address)
        #endif
    }
}

#if os(iOS)
/// Something a tap copies, confirmed in place for a moment.
struct Copies<Label: View>: View {
    let text: String
    @ViewBuilder let label: Label
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            // Over the label rather than in its place, so nothing around it moves.
            label.opacity(copied ? 0 : 1)
                .overlay(alignment: .topLeading) { if copied { Text("Copied").lineLimit(1).fixedSize() } }
                // A line of text is 18 points tall. Apple's least for a finger is 28; more would reach the next line.
                .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .accessibilityHint("Copies it")
    }
}
#endif
