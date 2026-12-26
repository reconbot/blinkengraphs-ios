#if os(tvOS)
import BlinkengraphsCore
import SwiftUI
import Target

/// Apple TV's first screen (ADR 0036): why the internet isn't working. The answer, the Path beside
/// it and 15 minutes of graph fit without scrolling, to be read from a sofa; everything else is
/// behind Details.
struct DashboardView: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette
    @State private var cover: Cover?

    enum Cover: Identifiable {
        case details, settings
        var id: Self { self }
    }

    /// For screenshots: a cover already presented, and a Theme list pushed in Settings.
    private let settingsPath: [Theme.ColorSet]

    init(dashboard: Dashboard, cover: Cover? = nil, settingsPath: [Theme.ColorSet] = []) {
        self.dashboard = dashboard
        self.settingsPath = settingsPath
        _cover = State(initialValue: cover)
    }

    var body: some View {
        let around = dashboard.aroundTarget
        // A check that has never answered has no line to draw.
        let series = Series.all(around, range: .fifteenMinutes, palette: palette, aggregate: .p95)
            .filter { s in s.points.contains { $0.value != nil } }
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 32) {
                if let answer = SpeedTest.shared.answer(dashboard) { AnswerText(answer: answer) }
                TargetLatencyCard(dashboard: around, series: series, chartHeight: nil)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .trailing, spacing: 32) {
                PathColumn(dashboard: around)
                SpeedCard(dashboard: dashboard)
                Spacer(minLength: 0)
                HStack(spacing: 16) {
                    Button("Test speed", systemImage: "gauge.with.needle") { SpeedTest.shared.start { Monitor.shared.dashboard } }
                    Button("Details", systemImage: "list.bullet") { cover = .details }
                    Button { cover = .settings } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                .buttonStyle(ChromeButtonStyle())
                // A monospaced Theme's labels are wider than the column.
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 660)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.background.ignoresSafeArea())
        .tint(palette.color("color.section.network"))
        // After the tint, so Settings keeps system colors: under it tvOS drew a Toggle's label in the tint.
        .presented(item: $cover) { cover in
            switch cover {
            case .details: DetailsView(dashboard: dashboard)
            case .settings: SettingsView(opening: settingsPath.first).background(palette.background.ignoresSafeArea())
            }
        }
    }
}

/// What is wrong, how the app can tell, and what to try.
private struct AnswerText: View {
    let answer: Answer
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(answer.headline)
                .font(.system(size: 64, weight: .bold, design: palette.design))
                .foregroundStyle(answer.severity.map(palette.severity) ?? palette.text)
                .lineLimit(2).minimumScaleFactor(0.7)
            Text(answer.reason).font(.body).foregroundStyle(palette.text)
            if let also = answer.also {
                Label(also, systemImage: "exclamationmark.triangle.fill").font(.body).foregroundStyle(palette.severity(.warn))
            }
            if let advice = answer.advice {
                (Text("Try: ").bold().foregroundStyle(palette.text) + Text(advice).foregroundStyle(palette.textWeak)).font(.callout)
            }
        }
        // The graph gives way to the words, never the other way round.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The target, in Settings: Cloudflare, or any site or device typed or used before.
struct TargetList: View {
    @State private var text = ""
    @State private var refused = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var store: TargetStore { .shared }

    var body: some View {
        Form {
            Section {
                TextField("Site or address, such as example.com", text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onChange(of: text) { refused = false }
                    .onSubmit {
                        guard !text.isEmpty else { return }
                        if let read = PingTarget(text) { pick(read) } else { refused = true }
                    }
            } footer: {
                Text(refused ? "That isn't a name, an address or a link." : "The checks go here. Cloudflare suits finding a fault in your own connection.")
            }
            Section("Or pick one") {
                ForEach(store.recents.list, id: \.self) { target in
                    Button { pick(target) } label: {
                        HStack(spacing: 24) {
                            Text(target.name)
                            Spacer()
                            if target.name != target.host, target != .router { Text(target.host).foregroundStyle(.secondary) }
                            if target == store.target { Image(systemName: "checkmark") }
                        }
                    }
                    .contextMenu {
                        if store.recents.used.contains(target) {
                            Button("Remove", systemImage: "trash", role: .destructive) { store.forget(target) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Target")
        .background(palette.background.ignoresSafeArea())
    }

    private func pick(_ target: PingTarget) {
        store.use(target)
        dismiss()
    }
}

/// Everything measured: how the answer was reached, the target's checks, the networks, and the
/// person's own Probes with their History (ADR 0023). The Siri Remote scrolls by moving focus, so
/// every card below the first screen takes focus.
struct DetailsView: View {
    let dashboard: Dashboard
    /// `-anchor bottom` opens scrolled to the end, so screenshots can reach the Hop Traces.
    let anchorBottom: Bool
    @Environment(\.palette) private var palette
    @AppStorage("range") private var range: GraphRange = .fifteenMinutes
    @State private var showingSettings = false
    @AppStorage(Aggregate.storageKey) private var aggregate = SpecResources.defaults.graphAggregate
    @AppStorage(ProbeConfigSetting.key) private var probeConfig = ""
    /// The Link the chart shows; nil follows the default route.
    @State private var chartLink: BlinkengraphsCore.Link?
    @State private var compare = false

    init(dashboard: Dashboard, anchorBottom: Bool = UserDefaults.standard.string(forKey: "anchor") == "bottom") {
        self.dashboard = dashboard
        self.anchorBottom = anchorBottom
    }

    var body: some View {
        let series = Series.all(dashboard, range: range, palette: palette, aggregate: aggregate)
        let shownLink = chartLink.flatMap { l in dashboard.links.contains { $0.link == l } ? l : nil }
        let chart = compare || shownLink != nil
            ? Series.all(dashboard, range: range, palette: palette, aggregate: aggregate, link: shownLink, compare: compare)
            : series
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack {
                    Wordmark(severity: dashboard.severity)
                    Spacer()
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                        .buttonStyle(ChromeButtonStyle())
                }
                HStack(alignment: .top, spacing: 32) {
                    VStack(alignment: .leading, spacing: 20) {
                        VerdictBanner(dashboard: dashboard)
                        ConnectionChips(path: dashboard.path)
                        let line = PathLine(layout: dashboard.layout, stats: dashboard.stats, hops: dashboard.hops)
                        if PathCard.shows(line, on: dashboard) {
                            PathCard(line: line, link: dashboard.path.satisfied ? dashboard.path.link.kindName : nil)
                        }
                        LatencyCard(dashboard: dashboard, series: chart, range: $range,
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
                HStack(alignment: .top, spacing: 32) {
                    if let reading = dashboard.reading {
                        VerdictSteps(dashboard: dashboard, reading: reading).focusRing()
                        let around = dashboard.aroundTarget
                        ChecksCard(reading: reading, dashboard: around,
                                   series: Series.all(around, range: .fifteenMinutes, palette: palette, aggregate: .p95)
                                       .filter { s in s.points.contains { $0.value != nil } })
                            .focusRing()
                            .frame(width: 780)
                    }
                }
                ProbeGrid(dashboard: dashboard, series: series, minimum: 380)
                    .focusRing()
                ForEach(dashboard.traces) { entry in
                    HopTraceCard(title: [entry.name, entry.probe.via].compactMap { $0 }.joined(separator: " · "),
                                         rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames,
                                         missing: dashboard.missingAdapter(entry.probe), period: dashboard.period(entry.probe))
                        .focusRing()
                }
                Footer()
            }
        }
        .defaultScrollAnchor(anchorBottom ? .bottom : .top)
        .background(palette.background.ignoresSafeArea())
        .tint(palette.color("color.section.network"))
        // After the tint, so Settings keeps system colors: under it tvOS drew a Toggle's label in the tint.
        .presented(isPresented: $showingSettings) { SettingsView().background(palette.background.ignoresSafeArea()) }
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
                .padding(.horizontal, 26).padding(.vertical, 14)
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
#Preview("Wi-Fi loss") { DashboardView(dashboard: Demo.wifiLoss.dashboard()) }
#Preview("Details") { DetailsView(dashboard: Demo.ispLoss.dashboard()) }
#endif
