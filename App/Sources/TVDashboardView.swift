#if os(tvOS)
import BlinkengraphsCore
import SwiftUI
import Target

/// Apple TV's one page (ADR 0042): why the internet isn't working, to be read from a sofa, and below
/// it what the app measured to say so. The Siri Remote scrolls by moving focus, so every card below
/// the first screen takes focus.
struct DashboardView: View {
    let dashboard: Dashboard
    /// Screenshots only: scrolled this far down, 0 to 1.
    let scrolled: Double
    @FocusState private var focus: Control?
    @State private var position = ScrollPosition()
    @Environment(\.palette) private var palette
    @State private var showingSettings: Bool

    /// What takes focus on the first screen.
    private enum Control { case speed, settings }

    /// For screenshots: a Theme list pushed in Settings.
    private let settingsPath: [Theme.ColorSet]
    /// Seconds in the graph.
    private static let shown = 60.0

    init(dashboard: Dashboard, scrolled: Double = 0, showingSettings: Bool = false, settingsPath: [Theme.ColorSet] = []) {
        self.dashboard = dashboard
        self.scrolled = scrolled
        self.settingsPath = settingsPath
        _showingSettings = State(initialValue: showingSettings)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                answer.onTube()
                    // Short of the whole screen, so the next heading shows there is more.
                    .containerRelativeFrame(.vertical) { height, _ in height - 56 }
                details.onTube()
            }
        }
        .defaultScrollAnchor(UnitPoint(x: 0.5, y: scrolled))
        .scrollPosition($position)
        // Without it tvOS could open on a card below, with the answer scrolled off.
        .defaultFocus($focus, scrolled == 0 ? .speed : nil)
        // tvOS scrolls only until the focused card shows, which can leave the answer half off.
        .onChange(of: focus) {
            if focus != nil { withAnimation(.smooth(duration: 0.3)) { position.scrollTo(edge: .top) } }
        }
        .background(palette.background.ignoresSafeArea())
        .tint(palette.color("color.section.network"))
        // After the tint, so Settings keeps system colors: under it tvOS drew a Toggle's label in the tint.
        // A cover, since a tvOS sheet is a narrow card that cut Settings' rows short.
        .fullScreenCover(isPresented: $showingSettings) {
            SettingsView(opening: settingsPath.first).background(palette.background.ignoresSafeArea())
        }
    }

    private var answer: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 32) {
                if let answer = SpeedTest.shared.answer(dashboard) { AnswerText(answer: answer) }
                latency
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            VStack(alignment: .trailing, spacing: 32) {
                Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(ChromeButtonStyle())
                    .accessibilityLabel("Settings")
                    .focused($focus, equals: .settings)
                PathColumn(dashboard: dashboard)
                Button { SpeedTest.shared.start { Monitor.shared.dashboard } } label: { SpeedCard(dashboard: dashboard) }
                    .buttonStyle(CardButtonStyle())
                    .focused($focus, equals: .speed)
            }
            .frame(width: 660)
        }
        .focusSection()
    }

    private var latency: some View {
        let series = Series.nearAndFar(dashboard, seconds: Self.shown, palette: palette)
        return Card(title: "Latency", accent: dashboard.severity.map(palette.severity) ?? palette.color("color.section.latency")) {
            Text("last minute").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            LatencyChart(series: series, now: dashboard.now, span: Self.shown, animate: dashboard.live, markers: Series.routeChanges(dashboard))
                .overlay {
                    if series.isEmpty {
                        Text(dashboard.path.satisfied ? "Waiting for the first answer" : "Paused: no network path")
                            .font(.footnote).foregroundStyle(palette.textWeak)
                    }
                }
            HStack(spacing: 40) {
                ForEach(series) { s in
                    HStack(spacing: 12) {
                        Capsule().fill(s.color).frame(width: 36, height: 6)
                        Text(s.label).foregroundStyle(palette.text).lineLimit(1).truncationMode(.middle).glowingToFit()
                    }
                }
                // Holds the row's height before the first answer.
                if series.isEmpty { Text(" ") }
            }
            .font(.caption)
        }
    }

    /// The iPhone's Connection cards that the first screen doesn't already show.
    private var details: some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("Details").font(.headline).foregroundStyle(palette.textWeak)
            HStack(alignment: .top, spacing: 32) {
                if let reading = dashboard.reading {
                    VerdictSteps(dashboard: dashboard, reading: reading).focusRing()
                    VStack(spacing: 32) {
                        ChecksCard(reading: reading, dashboard: dashboard, series: Series.all(dashboard, palette: palette)).focusRing()
                        AddressCard(dashboard: dashboard).focusRing()
                    }
                    .frame(width: 780)
                }
            }
            HStack(alignment: .top, spacing: 32) {
                ForEach(dashboard.traces) { entry in
                    HopTraceCard(title: "to \(entry.name)", rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames,
                                 missing: dashboard.missingAdapter(entry.probe), period: dashboard.period(entry.probe))
                        .focusRing()
                }
            }
            Footer()
        }
    }
}

/// What is wrong, how the app can tell, and what to try.
private struct AnswerText: View {
    let answer: Answer
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SteadyText(answer.headline)
                .font(.system(size: 64, weight: .bold, design: palette.design))
                .foregroundStyle(answer.severity.map(palette.severity) ?? palette.text)
                .lineLimit(2).minimumScaleFactor(0.7).glowingToFit()
            SteadyText(answer.reason).font(.body).foregroundStyle(palette.text)
            if let also = answer.also {
                Label(also, systemImage: "exclamationmark.triangle.fill").font(.body).foregroundStyle(palette.severity(.warn))
            }
            if let advice = answer.advice {
                Text(advice).font(.callout).foregroundStyle(palette.textWeak)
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

/// A whole card as a button.
private struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Pressed(configuration: configuration) }

    private struct Pressed: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label.focusOutline(focused).opacity(configuration.isPressed ? 0.8 : 1)
        }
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

    fileprivate func focusOutline(_ focused: Bool) -> some View { modifier(FocusOutline(focused: focused)) }
}

private struct FocusRing: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focusable().focused($focused).focusOutline(focused)
    }
}

private struct FocusOutline: ViewModifier {
    let focused: Bool
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                    .strokeBorder(palette.accent, lineWidth: focused ? 4 : 0)
            }
            .scaleEffect(focused ? 1.01 : 1)
            .animation(.smooth(duration: 0.2), value: focused)
    }
}

#if DEBUG
#Preview("ISP loss") { DashboardView(dashboard: Demo.ispLoss.dashboard()) }
#Preview("Wi-Fi loss") { DashboardView(dashboard: Demo.wifiLoss.dashboard()) }
#Preview("Details") { DashboardView(dashboard: Demo.ispLoss.dashboard(), scrolled: 0.6) }
#endif
#endif
