import BlinkengraphsCore
import SwiftUI
import Target

// MARK: - Verdict

#if os(iOS)
/// The Verdict as a headline beside a bar in its color. Tapped, it lists every step it was reached by.
struct VerdictHeadline: View {
    let dashboard: Dashboard
    /// Opened by Sign in, shown with a Captive Portal Finding (spec rules/verdict.md).
    let signIn: URL?
    @State private var expanded = false
    @Environment(\.verdictStepsPreview) private var preview
    @Environment(\.palette) private var palette

    var body: some View {
        let findings = dashboard.findings
        let lead = findings.min { $0.severity < $1.severity }
        let rest = findings.filter { $0 != lead }
        let tint = dashboard.severity.map(palette.severity) ?? palette.textWeak
        let open = (expanded || preview) && !dashboard.walk.isEmpty
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.smooth) { expanded.toggle() } } label: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        SteadyText(dashboard.verdictTitle)
                            .font(.system(.title2, design: palette.design, weight: .bold))
                            // Paused, Checking and Waiting judge nothing, so they take no severity color.
                            .foregroundStyle(dashboard.severity == nil ? palette.text : tint)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(dashboard.verdictNote).font(.subheadline).foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(Array(rest.enumerated()), id: \.offset) { _, f in
                            Label(f.headline, systemImage: icon(f.severity))
                                .font(.subheadline).foregroundStyle(palette.severity(f.severity))
                                .padding(.top, 4)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold)).foregroundStyle(palette.textWeak)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .padding(.top, 8)
                }
                .padding(.leading, 16)
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4).glowing(tint, palette.glow) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Hides the steps" : "Shows every step the Verdict was reached by")
            if let signIn, findings.contains(where: { $0.domain == .captivePortal }) {
                // Opens in Safari, where the portal answers the plain-HTTP request with its page.
                Link(destination: signIn) {
                    Label("Sign in", systemImage: "arrow.up.forward.app").font(.body.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .accessibilityHint("Opens the network's sign-in page in Safari")
            }
            if open, let reading = dashboard.reading { VerdictSteps(dashboard: dashboard, reading: reading) }
        }
        .animation(.smooth, value: lead)
    }
}

#endif

/// Text whose live numbers don't change how many lines it takes. "9 ms" becoming "12 ms" wrapped a
/// sentence that just fit, and everything below it jumped; this holds the room three digits need.
struct SteadyText: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(text.replacing(#/\b\d+/#) { String(repeating: "0", count: max(3, $0.output.count)) }).hidden()
            Afterglow(value: text) { Text($0) }
        }
        .monospacedDigit()
    }
}

/// Everything the Verdict asked, what came of it, and the numbers it read (`VerdictList`).
struct VerdictSteps: View {
    let dashboard: Dashboard
    let reading: TargetReading
    @Environment(\.palette) private var palette

    var body: some View {
        let list = VerdictList(dashboard.walk, findings: dashboard.findings, judging: dashboard.state.isVerdict,
                               connection: dashboard.connectionKind, reading: reading, shown: dashboard.targetShown,
                               references: dashboard.layout.referenceNames,
                               timing: SpecResources.defaults.verdict, stats: dashboard.stats)
        Card(title: "How the Verdict was reached", accent: palette.color("color.section.latency")) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(list.rows) { row in
                    let (symbol, spoken, color, strong) = look(row.mark)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: symbol).foregroundStyle(color).font(.subheadline).symbolSize().frame(width: 20 * Platform.textScale)
                            .accessibilityLabel(spoken)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.check).font(.subheadline.weight(strong ? .bold : .medium))
                                .foregroundStyle(strong ? color : palette.text)
                            Text(row.detail).font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func look(_ mark: VerdictList.Row.Mark) -> (symbol: String, spoken: String, color: Color, strong: Bool) {
        switch mark {
        case .passed: ("checkmark.circle.fill", "OK", palette.severity(.ok), false)
        case .fault(let s): (s == .crit ? "xmark.circle.fill" : "exclamationmark.circle.fill", s == .crit ? "Problem" : "Warning", palette.severity(s), true)
        case .pending: ("clock", "Not known yet", palette.textWeak, false)
        case .waiting: ("ellipsis.circle.fill", "Waiting", palette.textWeak, false)
        case .skipped: ("minus.circle", "Skipped", palette.textWeak, false)
        }
    }
}

extension EnvironmentValues {
    /// Screenshots only: the Verdict's steps open, since CI has no finger.
    @Entry var verdictStepsPreview = false
}

// MARK: - Path

/// The Path down the screen (spec rules/path.md): this device, the Gateway, the ISP and the
/// target, each segment in the color of the stop it reaches. A stop with nothing measured yet keeps
/// its row, and every row its two lines, so what is below never moves.
struct PathColumn: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var size

    private struct Stop: Identifiable {
        /// What it is: two can go by one name, as a provider that is also the target.
        var id: Kind
        var name: String
        var detail: String
        var value: String
        var loss: Double?
        var color: Color
        var graph: Graph?

        enum Kind { case device, router, provider, target }

        enum Graph {
            case timed(Series)
            case sweeps(HopRow, period: Double?)
        }
    }

    var body: some View {
        let stops = self.stops
        Card(title: "Path", accent: palette.color("color.section.network")) {
            VStack(spacing: 0) {
                ForEach(Array(stops.enumerated()), id: \.element.id) { i, stop in
                    row(stop)
                        .padding(.leading, 32 * Platform.textScale)
                        .padding(.bottom, i == stops.count - 1 ? 0 : 16 * Platform.textScale)
                        // Behind the row, so it is exactly as tall.
                        .background(alignment: .topLeading) {
                            VStack(spacing: 3) {
                                Circle().fill(stop.color).frame(width: 18 * Platform.textScale, height: 18 * Platform.textScale)
                                    .glowing(stop.color, palette.glow)
                                if i < stops.count - 1 {
                                    Capsule().fill(stops[i + 1].color).frame(width: 3 * Platform.textScale).padding(.bottom, -1)
                                }
                            }
                            .padding(.top, 2)
                        }
                }
            }
        }
    }

    private func row(_ stop: Stop) -> some View {
        Beside(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(stop.name).font(.body.weight(.semibold)).foregroundStyle(palette.text)
                Text(stop.detail.isEmpty ? " " : stop.detail).font(.caption).foregroundStyle(palette.textWeak)
            }
            .oneLine().truncationMode(.middle).glowingToFit()
            .layoutPriority(1)
            Spacer(minLength: 0)
            #if os(iOS)
            // Apple TV has one graph of them beside this.
            // On a narrow screen, as a closed iPhone Duo's, the graph gives way to the name, and in the narrowest window goes.
            if let graph = stop.graph {
                ViewThatFits(in: .horizontal) {
                    draw(graph, stop.color).frame(width: 76)
                    draw(graph, stop.color).frame(width: 56)
                    draw(graph, stop.color).frame(width: 40)
                    Color.clear.frame(width: 0)
                }
                .frame(height: 26)
            }
            #endif
            VStack(alignment: size.isAccessibilitySize ? .leading : .trailing, spacing: 1) {
                Afterglow(value: stop.value, alignment: .trailing) { Text($0).font(.body).foregroundStyle(palette.text) }
                Afterglow(value: stop.loss, alignment: .trailing) { loss in
                    Text(loss.map { "\(percent($0)) loss" } ?? " ").font(.caption)
                        .foregroundStyle(loss ?? 0 > 0 ? palette.loss : palette.textWeak)
                }
            }
            // Apple TV's rows are squeezed in height, which shrank some of these and not others.
            .lineLimit(1).minimumScaleFactor(Platform.isTV ? 1 : 0.8).glowingToFit()
            .monospacedDigit()
            .frame(minWidth: 78 * Platform.textScale, alignment: size.isAccessibilitySize ? .leading : .trailing)
            .layoutPriority(2)
        }
        .accessibilityElement(children: .combine)
    }

    #if os(iOS)
    @ViewBuilder private func draw(_ graph: Stop.Graph, _ color: Color) -> some View {
        switch graph {
        case .timed(let series): Sparkline(series: series, animate: dashboard.live)
        case .sweeps(let hop, let period): SweepSpark(hop: hop, color: color, period: period)
        }
    }
    #endif

    private var stops: [Stop] {
        guard let plan = dashboard.plan else { return [] }
        let up = dashboard.path.satisfied
        let auto = plan.options.via == "auto"
        let gatewayEntry = dashboard.layout.entries.first { $0.role == .gateway }
        let gateway = gatewayEntry.flatMap { dashboard.stats[$0.probe] }
        let lead = dashboard.reading?.lead
        let family = lead?.item.probe.family
        let trace = plan.traces.first { $0.family == family && dashboard.hops[$0] != nil }
            ?? plan.traces.first { dashboard.hops[$0]?.isEmpty == false }
        let hops = trace.flatMap { dashboard.hops[$0] }
        // The spec's own line, for its choice of ISP hop and its colors.
        // It blames the way there for the target's loss, so with the network fine it is told of none.
        var stats = lead?.stats ?? ProbeStats(loss: 0, rttMs: nil, baselineMs: nil, jitterMs: nil)
        if dashboard.targetShown != .network { stats.loss = 0 }
        let line = PathLine(gateway: gateway, target: stats, label: plan.target.name, hops: hops, local: plan.target.isLocal)
        var out = [Stop(id: .device, name: Platform.deviceName, detail: [dashboard.wifiName, auto ? dashboard.path.addresses.first : nil].compactMap { $0 }.joined(separator: " · "),
                        value: dashboard.connectionName ?? "Offline", color: palette.severity(up ? .ok : .crit))]
        let address = auto ? dashboard.path.gateway : dashboard.adapters[plan.options.via]?.gateway
        let router = address.map { dashboard.hopNames[$0] ?? $0 } ?? ""
        if plan.target != .router, let gateway, let entry = gatewayEntry {
            // It has no loss where it only ignores ping.
            let stop = line.stops.first { $0.kind == .gateway }
            out.append(Stop(id: .router, name: "Router", detail: router, value: stop?.loss == nil && gateway.rttMs == nil ? "ignores ping" : figure(gateway.rttMs),
                            loss: stop?.loss, color: palette.severity(stop?.severity ?? .ok), graph: recent(entry.probe, stop?.loss ?? 0)))
        // Cellular has none; before the path is known, or with none, it may.
        } else if plan.target != .router, address != nil || dashboard.path.interfaceName == nil {
            out.append(Stop(id: .router, name: "Router", detail: router, value: up ? "waiting" : "—", color: palette.textWeak))
        }
        let provider = dashboard.provider ?? "Provider"
        if let isp = line.stops.first(where: { $0.kind == .isp }), let hop = isp.hop {
            out.append(Stop(id: .provider, name: provider, detail: dashboard.provider == nil ? hop.addr.map { dashboard.hopNames[$0] ?? $0 } ?? "" : "Provider", value: figure(isp.rttMs),
                            // Its loss is judged by the target's, so not before that has answered.
                            loss: lead == nil ? nil : isp.loss, color: lead == nil ? palette.textWeak : palette.severity(isp.severity), graph: .sweeps(hop, period: trace.flatMap(dashboard.period))))
        } else if !plan.target.isLocal {
            // A finished trace with no router past the home network has none to show.
            out.append(Stop(id: .provider, name: provider, detail: dashboard.provider == nil ? "" : "Provider", value: up && hops == nil ? "waiting" : "—", color: palette.textWeak))
        }
        let target = plan.target
        let detail = target == .router ? address ?? "" : target.name == target.host ? "" : target.host
        if let lead, let stats = lead.stats {
            out.append(Stop(id: .target, name: target.name, detail: detail, value: stats.loss >= 1 ? "no answer" : figure(stats.rttMs), loss: stats.loss,
                            color: palette.severity(PathLine.severity(stats.loss)), graph: recent(lead.item.probe, stats.loss)))
        } else {
            out.append(Stop(id: .target, name: target.name, detail: detail, value: up ? "waiting" : "—", color: palette.textWeak))
        }
        return out
    }

    private func figure(_ v: Double?) -> String { v.map { "\(RTT.display($0)) ms" } ?? "—" }

    /// The last minute, on the clock as the Latency chart is.
    private func recent(_ probe: Probe, _ loss: Double) -> Stop.Graph? {
        Series.lastMinute(dashboard, of: probe, color: palette.severity(PathLine.severity(loss))).map { .timed($0) }
    }
}

/// The provider's latency by sweep, sliding as the Hop Trace's graphs do: a Hop has no times to
/// draw against the clock.
private struct SweepSpark: View {
    let hop: HopRow
    let color: Color
    /// Seconds between sweeps; nil holds it still (fixed demo data).
    let period: Double?
    @State private var motion = HopMotion()

    var body: some View {
        let window = SpecResources.defaults.hopTrace.hopWindow
        HopLatencyGraph(rtts: motion.rtts[hop.ttl] ?? hop.rtts, motion: period == nil ? nil : motion,
                        top: HopTrace.latencyTop([hop]), window: window, color: color, filled: false)
            .onChange(of: [hop.ttl: hop.rtts], initial: true) { _, rtts in
                guard let period else { return }
                motion.update(rtts, at: Date().timeIntervalSince1970, period: period, window: window)
            }
    }
}

// MARK: - The target's checks

#if os(iOS)
/// The one graph: every check that has answered.
struct TargetLatencyCard: View {
    let dashboard: Dashboard
    let series: [Series]
    /// Seconds across the screen; the rest of the 15 minutes is a scroll back.
    static let shown = 60.0
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Latency", accent: dashboard.severity.map(palette.severity) ?? palette.color("color.section.latency")) {
            Text("last minute").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            LatencyChart(series: series, now: dashboard.now, span: Double(GraphRange.fifteenMinutes.span ?? 900),
                         animate: dashboard.live, markers: Series.routeChanges(dashboard), shown: Self.shown)
                .frame(height: 190)
                .overlay {
                    if series.isEmpty {
                        Text(dashboard.path.satisfied ? "Waiting for the first answer" : "Paused: no network path")
                            .font(.footnote).foregroundStyle(palette.textWeak)
                    }
                }
        }
    }
}

#endif

/// Every check of the target, the ones that haven't answered included.
struct ChecksCard: View {
    let reading: TargetReading
    let dashboard: Dashboard
    let series: [Series]
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Card(title: reading.target.name, accent: palette.color("color.section.network")) {
            Text("p95 of the last \(Int(reading.rows.first.map { dashboard.latencySeconds($0.item.probe) } ?? 10)) s").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(spacing: 10) { ForEach(reading.rows, content: row) }
        }
    }

    private func row(_ row: TargetReading.Row) -> some View {
        let line = series.first { $0.probe == row.item.probe }
        return HStack(spacing: 10) {
            Circle().fill(row.stats == nil ? Color.clear : line?.color ?? palette.textWeak)
                .overlay(Circle().strokeBorder(line?.color ?? palette.textWeak, lineWidth: 1.5))
                .frame(width: 9 * Platform.textScale, height: 9 * Platform.textScale)
            Beside(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.item.label).font(.subheadline).foregroundStyle(row.stats == nil ? palette.textWeak : palette.text)
                    // Not the DNS server this device uses: the target, asked as if it were one.
                    if row.item.check == .dns { Text("asked at \(row.item.probe.host)").font(.caption).foregroundStyle(palette.textWeak) }
                }
                .oneLine().truncationMode(.middle).glowingToFit()
                Spacer(minLength: 0)
                if let line {
                    Sparkline(series: line.last(60), animate: dashboard.live)
                        .frame(width: 84 * Platform.textScale, height: 26 * Platform.textScale)
                }
                VStack(alignment: size.isAccessibilitySize ? .leading : .trailing, spacing: 1) {
                    switch row.state {
                    case .measured(let s):
                        Afterglow(value: s.loss >= 1 ? "no answer" : s.rttMs.map { "\(ms($0)) ms" } ?? "—", alignment: .trailing) {
                            Text($0).foregroundStyle(palette.text)
                        }
                        Afterglow(value: s.loss, alignment: .trailing) {
                            Text("\(percent($0)) loss").font(.caption).foregroundStyle($0 > 0 ? palette.loss : palette.textWeak)
                        }
                    // Between a Pause and the next result, one that has answered has no stats.
                    case .waiting where !dashboard.path.satisfied: Text("paused").foregroundStyle(palette.textWeak)
                    case .waiting where line != nil: Text("—").foregroundStyle(palette.textWeak)
                    case .waiting: Text("no answer yet").foregroundStyle(palette.textWeak)
                    case .notSent(.denied): Text("Local Network is off").foregroundStyle(palette.severity(.warn))
                    case .notSent(.unresolved): Text("no address").foregroundStyle(palette.textWeak)
                    case .notSent(.unreachable):
                        Text(dashboard.missingAdapter(row.item.probe).map { "\($0) is off" } ?? "no route").foregroundStyle(palette.textWeak)
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                .oneLine().glowingToFit()
                .frame(minWidth: 78 * Platform.textScale, alignment: size.isAccessibilitySize ? .leading : .trailing)
            }
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Public Address

/// The provider, and the addresses the internet sees on the connection named beside them, each with why it is missing.
struct AddressCard: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Public Address", accent: palette.color("color.section.upload"), asking: asking) {
            Text(dashboard.connectionKind).font(.caption).foregroundStyle(palette.textWeak).oneLine().truncationMode(.middle).glowingToFit()
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if let provider = dashboard.provider {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Provider").font(.caption).foregroundStyle(palette.textWeak)
                        Text(provider).font(.callout).foregroundStyle(palette.text).lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                }
                row("IPv4", dashboard.publicAddress(.ipv4))
                row("IPv6", dashboard.publicAddress(.ipv6))
                #if os(iOS)
                if dashboard.live, dashboard.connectionKind == LinkKind.wifi.rawValue, WiFiName.shared.canAsk {
                    Button("Show the network's name", systemImage: "wifi") { WiFiName.shared.ask() }.font(.subheadline).frame(minHeight: 44)
                    Text("iOS asks for your precise location first. The app doesn't read it.").font(.caption).foregroundStyle(palette.textWeak)
                }
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Nil where it isn't looked up: offline, or on a connection chosen in Advanced.
    private var asking: Asking? {
        #if os(iOS)
        guard !dashboard.publicFamilies.isEmpty, dashboard.path.satisfied else { return nil }
        let isMissing = [IPFamily.ipv4, .ipv6].contains { dashboard.publicAddress($0).isMissing }
        return Asking(status: .init(isAsking: dashboard.live && Monitor.shared.isAskingAddress, hasGaps: isMissing)) { Monitor.shared.askAddress() }
        #else
        return nil
        #endif
    }

    private func row(_ name: String, _ field: AddressField) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            // Above, not beside: an IPv6 address takes the whole width.
            Text(name).font(.caption).foregroundStyle(palette.textWeak)
            if field.isAddress {
                CopyableAddress(address: field.text, color: palette.text)
            } else {
                Text(field.text).font(.callout).foregroundStyle(palette.text)
            }
            if let note = field.note { Text(note).font(.caption).foregroundStyle(palette.textWeak) }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}
