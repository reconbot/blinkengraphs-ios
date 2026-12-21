#if os(tvOS)
import BlinkengraphsCore
import SwiftUI

/// Apple TV's dashboard (ADR 0023): the Verdict, the latency chart and the Networks fill the first
/// screen, so it can be left up as a monitor; the Probes and Hop Traces sit below. The Siri Remote
/// scrolls by moving focus, so every card below the first screen takes focus.
struct DashboardView: View {
    let dashboard: Dashboard
    /// `-anchor bottom` opens scrolled to the end, so screenshots can reach the Hop Traces.
    let anchorBottom: Bool
    @Environment(\.palette) private var palette
    @AppStorage("range") private var range: GraphRange = .fifteenMinutes
    @State private var showingSettings: Bool
    @AppStorage(Aggregate.storageKey) private var aggregate = SpecResources.defaults.graphAggregate
    @AppStorage(ProbeConfigSetting.key) private var probeConfig = ""
    /// The Link the chart shows; nil follows the default route.
    @State private var chartLink: BlinkengraphsCore.Link?
    @State private var compare = false

    /// For screenshots: Settings presented over the dashboard, and a Theme list pushed in it.
    private let settingsPath: [Theme.ColorSet]

    init(dashboard: Dashboard, anchorBottom: Bool = UserDefaults.standard.string(forKey: "anchor") == "bottom",
         showSettings: Bool = false, settingsPath: [Theme.ColorSet] = []) {
        self.dashboard = dashboard
        self.anchorBottom = anchorBottom
        self.settingsPath = settingsPath
        _showingSettings = State(initialValue: showSettings)
    }

    private var worst: Severity { dashboard.findings.map(\.severity).min() ?? .ok }

    var body: some View {
        let series = Series.all(dashboard, range: range, palette: palette, aggregate: aggregate)
        let shownLink = chartLink.flatMap { l in dashboard.links.contains { $0.link == l } ? l : nil }
        let chart = compare || shownLink != nil
            ? Series.all(dashboard, range: range, palette: palette, aggregate: aggregate, link: shownLink, compare: compare)
            : series
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack {
                    Wordmark(severity: dashboard.diagnosticsOff ? nil : worst)
                    Spacer()
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                        .buttonStyle(ChromeButtonStyle())
                }
                HStack(alignment: .top, spacing: 32) {
                    VStack(alignment: .leading, spacing: 20) {
                        VerdictBanner(findings: dashboard.findings, off: dashboard.diagnosticsOff,
                                      link: dashboard.path.satisfied ? dashboard.path.link.kindName : nil,
                                      signIn: nil)
                        ConnectionChips(path: dashboard.path)
                        if let line = PathLine(layout: dashboard.layout, stats: dashboard.stats, hops: dashboard.hops) {
                            PathCard(line: line, link: dashboard.path.satisfied ? dashboard.path.link.kindName : nil)
                        }
                        LatencyCard(dashboard: dashboard, series: chart, range: $range, animate: true,
                                    link: shownLink ?? dashboard.path.link, compare: $compare, chartHeight: 380)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 20) {
                        NetworksCard(dashboard: dashboard, selected: shownLink ?? dashboard.path.link, compare: compare) { link in
                            withAnimation(.smooth) {
                                chartLink = link == dashboard.path.link ? nil : link
                                compare = false
                            }
                        }
                        if !dashboard.publicFamilies.isEmpty {
                            PublicAddressCard(readings: dashboard.publicAddress, families: dashboard.publicFamilies,
                                              blocked: dashboard.publicAddressBlocked)
                                .focusRing()
                        }
                    }
                    .frame(width: 620)
                }
                ProbeGrid(dashboard: dashboard, series: series, minimum: 380)
                    .focusRing()
                ForEach(dashboard.layout.traced.filter { dashboard.hops[$0.probe] != nil }) { entry in
                    HopTraceCard(title: entry.name, rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames)
                        .focusRing()
                }
                Footer()
            }
        }
        .defaultScrollAnchor(anchorBottom ? .bottom : .top)
        .background(palette.background.ignoresSafeArea())
        .tint(palette.color("color.section.network"))
        // After the tint, so Settings keeps system colors: under it tvOS drew a Toggle's label in the tint.
        .presented(isPresented: $showingSettings) { SettingsView(opening: settingsPath.first).background(palette.background.ignoresSafeArea()) }
    }
}

/// A button drawn in the Theme's colors, focused or not. The system styles drew it blank: on a
/// device the focused fill and the label took the same color.
private struct ChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Chrome(configuration: configuration) }

    private struct Chrome: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused
        @Environment(\.palette) private var palette

        var body: some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .foregroundStyle(focused ? palette.background : palette.text)
                .padding(.horizontal, 28).padding(.vertical, 14)
                .background(Capsule().fill(focused ? palette.text : palette.card))
                .scaleEffect(focused ? 1.06 : configuration.isPressed ? 0.97 : 1)
                .animation(.smooth(duration: 0.2), value: focused)
        }
    }
}

extension View {
    /// Lets a card take focus, so the remote can scroll to it, and outlines it while it has focus.
    func focusRing() -> some View { modifier(FocusRing()) }
}

private struct FocusRing: ViewModifier {
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .overlay {
                RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                    .strokeBorder(palette.accent, lineWidth: focused ? 4 : 0)
            }
            .scaleEffect(focused ? 1.01 : 1)
            .animation(.smooth(duration: 0.2), value: focused)
    }
}

#Preview("ISP loss") { DashboardView(dashboard: Demo.ispLoss.dashboard()) }
#Preview("Wi-Fi") { DashboardView(dashboard: Demo.wifi.dashboard()) }
#endif
