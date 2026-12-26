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
        case details, settings, other
        var id: Self { self }
    }

    /// For screenshots: a cover already presented, and a Theme list pushed in Settings.
    private let settingsPath: [Theme.ColorSet]

    init(dashboard: Dashboard, cover: Cover? = nil, settingsPath: [Theme.ColorSet] = []) {
        self.dashboard = dashboard
        self.settingsPath = settingsPath
        _cover = State(initialValue: cover)
    }

    private var store: TargetStore { .shared }
    private var target: PingTarget { dashboard.plan?.target ?? store.target }

    var body: some View {
        let around = dashboard.aroundTarget
        // A check that has never answered has no line to draw.
        let series = Series.all(around, range: .fifteenMinutes, palette: palette, aggregate: .p95)
            .filter { s in s.points.contains { $0.value != nil } }
        VStack(alignment: .leading, spacing: 36) {
            choices
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 32) {
                    if let answer = dashboard.answer { AnswerText(answer: answer) }
                    TargetLatencyCard(dashboard: around, series: series, chartHeight: nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                VStack(alignment: .trailing, spacing: 32) {
                    PathColumn(dashboard: around)
                    Spacer(minLength: 0)
                    Button("Details", systemImage: "list.bullet") { cover = .details }
                        .buttonStyle(ChromeButtonStyle())
                }
                .frame(width: 660)
            }
            // The remote finds Details from any button above it, not only the one over it.
            .focusSection()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.background.ignoresSafeArea())
        .tint(palette.color("color.section.network"))
        // After the tint, so Settings keeps system colors: under it tvOS drew a Toggle's label in the tint.
        .presented(item: $cover) { cover in
            switch cover {
            case .details: DetailsView(dashboard: dashboard)
            case .settings: SettingsView(opening: settingsPath.first).background(palette.background.ignoresSafeArea())
            case .other: OtherTarget(recents: store.recents) { use($0) }
            }
        }
        .task(id: store.target) { await letGo() }
    }

    private var choices: some View {
        HStack(spacing: 14) {
            Text("What isn't working?").font(.callout).foregroundStyle(palette.textWeak).lineLimit(1).fixedSize()
                .padding(.trailing, 8)
            choice("The internet", .cloudflare).fixedSize()
            // The one checked now leads them, since picking it put it first.
            ForEach(store.recents.used.prefix(2), id: \.self) { choice($0.name, $0) }
            if target != .cloudflare, !store.recents.used.prefix(2).contains(target) { choice(target.name, target) }
            Button("Check a site…") { cover = .other }
                .buttonStyle(ChromeButtonStyle())
                .fixedSize()
            Spacer(minLength: 0)
            Button { cover = .settings } label: { Image(systemName: "gearshape") }
                .buttonStyle(ChromeButtonStyle())
                .accessibilityLabel("Settings")
        }
        .focusSection()
    }

    private func choice(_ name: String, _ choice: PingTarget) -> some View {
        Button(name) { use(choice) }
            .buttonStyle(ChromeButtonStyle(chosen: target == choice))
            .lineLimit(1).truncationMode(.middle)
            .accessibilityAddTraits(target == choice ? .isSelected : [])
    }

    private func use(_ target: PingTarget) {
        withAnimation(.smooth) { store.use(target) }
    }

    /// The app can be left up for days, and a site shouldn't be asked every second for all of
    /// them because someone once wondered about it.
    private func letGo() async {
        guard dashboard.live, store.target != .cloudflare else { return }
        try? await Task.sleep(for: .seconds(30 * 60))
        if !Task.isCancelled { use(.cloudflare) }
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

/// Any other site or device: typed, or used before.
struct OtherTarget: View {
    let recents: Recents
    let use: (PingTarget) -> Void
    @State private var text = ""
    @State private var refused = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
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
                    if refused { Text("That isn't a name, an address or a link.") }
                }
                Section("Or pick one") {
                    ForEach(recents.list.filter { $0 != .cloudflare }, id: \.self) { target in
                        Button { pick(target) } label: {
                            LabeledContent(target.name, value: target.name == target.host || target == .router ? "" : target.host)
                        }
                        .contextMenu {
                            if recents.used.contains(target) {
                                Button("Remove", systemImage: "trash", role: .destructive) { TargetStore.shared.forget(target) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Check a site")
        }
        .background(palette.background.ignoresSafeArea())
    }

    private func pick(_ target: PingTarget) {
        use(target)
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
                    VerdictSteps(dashboard: dashboard).focusRing()
                    if let reading = dashboard.reading {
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
    /// The one in use among several.
    var chosen = false

    func makeBody(configuration: Configuration) -> some View { Chrome(configuration: configuration, chosen: chosen) }

    private struct Chrome: View {
        let configuration: Configuration
        let chosen: Bool
        @Environment(\.isFocused) private var focused
        @Environment(\.palette) private var palette

        var body: some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .foregroundStyle(focused ? palette.background : palette.text)
                .padding(.horizontal, 26).padding(.vertical, 14)
                .background(Capsule().fill(focused ? palette.text : palette.card))
                .overlay { Capsule().strokeBorder(palette.accent, lineWidth: chosen && !focused ? 4 : 0) }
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
