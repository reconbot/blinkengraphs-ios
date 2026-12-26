#if os(iOS)
import BlinkengraphsCore
import SwiftUI
import Target

// MARK: - Verdict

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
                        Text(dashboard.verdictTitle)
                            .font(.system(.title2, design: palette.design, weight: .bold))
                            // Paused, Checking and Waiting judge nothing, so they take no severity color.
                            .foregroundStyle(dashboard.severity == nil ? palette.text : tint)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(dashboard.verdictNote).font(.subheadline).foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(Array(rest.enumerated()), id: \.offset) { _, f in
                            Label(PlainVerdict.headline(f), systemImage: icon(f.severity))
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
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4) }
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
            if open { VerdictSteps(dashboard: dashboard) }
        }
        .animation(.smooth, value: lead)
    }
}

/// Every step of the Verdict in the order it is checked, what came of it, and the numbers it read
/// (ADR 0035). The steps are the kit's own walk, so the list can't differ from the Verdict.
struct VerdictSteps: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette

    private struct Row: Identifiable {
        var id: String
        var check: String
        var symbol: String
        var color: Color
        var detail: String
        var strong = false
    }

    var body: some View {
        Card(title: "How the Verdict was reached", accent: palette.color("color.section.latency")) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(rows) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: row.symbol).foregroundStyle(row.color).font(.subheadline).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.check).font(.subheadline.weight(row.strong ? .bold : .medium))
                                .foregroundStyle(row.strong ? row.color : palette.text)
                            Text(row.detail).font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var rows: [Row] {
        let shown = Set(dashboard.findings.compactMap(\.rule?.step))
        let timing = SpecResources.defaults.verdict
        let fault: String? = if case .fault(let f) = dashboard.targetShown { f.headline } else { nil }
        // iOS measures no upload, CPU, memory or disk (ADR 0014).
        var unused: Set<RuleStep.ID> = [.upload, .cpu, .memory, .disk]
        // It compares Diagnostics' own hosts; another target has its own step.
        if dashboard.plan?.target != .cloudflare { unused.insert(.hosts) }
        var out = dashboard.walk.filter { !unused.contains($0.id) }.map { step in
            let name = "\(step.id)"
            switch step.outcome {
            case .fired where shown.contains(step.id):
                let severity = dashboard.state.isVerdict ? step.finding?.severity : nil
                return Row(id: name, check: step.check, symbol: severity.map { $0 == .crit ? "xmark.circle.fill" : "exclamationmark.circle.fill" } ?? "ellipsis.circle.fill",
                           color: severity.map(palette.severity) ?? palette.textWeak, detail: sentence(step.detail), strong: true)
            case .fired:
                return Row(id: name, check: step.check, symbol: "clock", color: palette.textWeak,
                           detail: "\(sentence(step.detail)) It has to last \(Int(timing.sustainS)) s to count.")
            case .passed:
                let held = dashboard.findings.contains { $0.rule?.step == step.id && $0.headline != fault }
                return Row(id: name, check: step.check, symbol: "checkmark.circle.fill", color: palette.severity(.ok),
                           detail: sentence(step.detail) + (held ? " The Verdict keeps it until this has passed for \(Int(timing.holdS)) s." : ""))
            case .skipped, .unreached:
                return Row(id: name, check: step.check, symbol: "minus.circle", color: palette.textWeak, detail: "Not checked: \(step.detail).")
            }
        }
        if let target { out.append(target) }
        return out
    }

    /// The target's own step, after the network's.
    private var target: Row? {
        guard let reading = dashboard.reading, reading.target != .cloudflare else { return nil }
        let counted = reading.rows.compactMap { r in r.stats.map { "\(r.item.label) \(percent($0.loss)) lost" } }
        let detail = counted.isEmpty ? "No check has answered yet." : counted.joined(separator: ", ") + "."
        let check = "\(reading.target.name) answers"
        return switch dashboard.targetShown {
        case .network: Row(id: "target", check: check, symbol: "minus.circle", color: palette.textWeak, detail: "Not checked: the network comes first.")
        case .waiting: Row(id: "target", check: check, symbol: "ellipsis.circle.fill", color: palette.textWeak, detail: detail)
        case .fine: Row(id: "target", check: check, symbol: "checkmark.circle.fill", color: palette.severity(.ok), detail: detail)
        case .fault(let f):
            Row(id: "target", check: check, symbol: f.severity == .crit ? "xmark.circle.fill" : "exclamationmark.circle.fill",
                color: palette.severity(f.severity), detail: detail, strong: true)
        }
    }

    private func sentence(_ raw: String) -> String {
        let text = dashboard.plain(raw)
        return text.prefix(1).uppercased() + text.dropFirst() + "."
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

    private struct Stop: Identifiable {
        var id: String { name }
        var name: String
        var detail: String
        var value: String
        var loss: Double?
        var color: Color
        var graph: Graph?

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
                        .padding(.leading, 32)
                        .padding(.bottom, i == stops.count - 1 ? 0 : 16)
                        // Behind the row, so it is exactly as tall.
                        .background(alignment: .topLeading) {
                            VStack(spacing: 3) {
                                Circle().fill(stop.color).frame(width: 18, height: 18)
                                if i < stops.count - 1 {
                                    Capsule().fill(stops[i + 1].color).frame(width: 3).padding(.bottom, -1)
                                }
                            }
                            .padding(.top, 2)
                        }
                }
            }
        }
    }

    private func row(_ stop: Stop) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(stop.name).font(.body.weight(.semibold)).foregroundStyle(palette.text)
                Text(stop.detail.isEmpty ? " " : stop.detail).font(.caption).foregroundStyle(palette.textWeak)
            }
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Group {
                switch stop.graph {
                case .timed(let series): Sparkline(series: series, animate: dashboard.live)
                case .sweeps(let hop, let period): SweepSpark(hop: hop, color: stop.color, period: period)
                case nil: EmptyView()
                }
            }
            .frame(width: 76, height: 26)
            VStack(alignment: .trailing, spacing: 1) {
                Text(stop.value).font(.body).foregroundStyle(palette.text)
                Text(stop.loss.map { "\(percent($0)) loss" } ?? " ").font(.caption)
                    .foregroundStyle(stop.loss ?? 0 > 0 ? palette.loss : palette.textWeak)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .monospacedDigit()
            .frame(minWidth: 78, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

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
        let hops = trace.flatMap { dashboard.hops[$0] }?.answering
        // The spec's own line, for its choice of ISP hop and its colors.
        // It blames the way there for the target's loss, so with the network fine it is told of none.
        var stats = lead?.stats ?? ProbeStats(loss: 0, rttMs: nil, baselineMs: nil, jitterMs: nil)
        if dashboard.targetShown != .network { stats.loss = 0 }
        let line = PathLine(gateway: gateway, target: stats, label: plan.target.name, hops: hops)
        var out = [Stop(name: Platform.deviceName, detail: auto ? dashboard.path.addresses.first ?? "" : "",
                        value: dashboard.connectionName ?? "Offline", color: palette.severity(up ? .ok : .crit))]
        let address = auto ? dashboard.path.gateway : dashboard.adapters[plan.options.via]?.gateway
        let router = address.map { dashboard.hopNames[$0] ?? $0 } ?? ""
        if plan.target != .router, let gateway, let entry = gatewayEntry {
            out.append(Stop(name: "Router", detail: router, value: figure(gateway.rttMs),
                            loss: gateway.loss, color: palette.severity(PathLine.severity(gateway.loss)), graph: recent(entry.probe, gateway.loss)))
        // Cellular has none; before the path is known, or with none, it may.
        } else if plan.target != .router, address != nil || dashboard.path.interfaceName == nil {
            out.append(Stop(name: "Router", detail: router, value: up ? "waiting" : "—", color: palette.textWeak))
        }
        if let isp = line.stops.first(where: { $0.kind == .isp }), let hop = isp.hop {
            out.append(Stop(name: "Provider", detail: hop.addr.map { dashboard.hopNames[$0] ?? $0 } ?? "", value: figure(isp.rttMs),
                            // Its loss is judged by the target's, so not before that has answered.
                            loss: lead == nil ? nil : isp.loss, color: lead == nil ? palette.textWeak : palette.severity(isp.severity), graph: .sweeps(hop, period: trace.flatMap(dashboard.period))))
        } else if !plan.target.isLocal {
            // A finished trace with no router past the home network has none to show.
            out.append(Stop(name: "Provider", detail: "", value: up && hops == nil ? "waiting" : "—", color: palette.textWeak))
        }
        let target = plan.target
        let detail = target == .router ? address ?? "" : target.name == target.host ? "" : target.host
        if let lead, let stats = lead.stats {
            out.append(Stop(name: target.name, detail: detail, value: stats.loss >= 1 ? "no answer" : figure(stats.rttMs), loss: stats.loss,
                            color: palette.severity(PathLine.severity(stats.loss)), graph: recent(lead.item.probe, stats.loss)))
        } else {
            out.append(Stop(name: target.name, detail: detail, value: up ? "waiting" : "—", color: palette.textWeak))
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
                        top: HopTrace.latencyTop([hop]), window: window, color: color)
            .onChange(of: [hop.ttl: hop.rtts], initial: true) { _, rtts in
                guard let period else { return }
                motion.update(rtts, at: Date().timeIntervalSince1970, period: period, window: window)
            }
    }
}

// MARK: - The target's checks

/// The one graph: five minutes of every check that has answered, and back through what memory holds.
struct TargetLatencyCard: View {
    let dashboard: Dashboard
    let series: [Series]
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Latency", accent: dashboard.severity.map(palette.severity) ?? palette.color("color.section.latency")) {
            Text("last 5 minutes").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            LatencyChart(series: series, now: dashboard.now, span: Double(GraphRange.fifteenMinutes.span ?? 900),
                         label: GraphRange.fifteenMinutes.rawValue, animate: dashboard.live,
                         markers: Series.routeChanges(dashboard, range: .fifteenMinutes), shown: 300)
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

/// Every check of the target, the ones that haven't answered included.
struct ChecksCard: View {
    let reading: TargetReading
    let dashboard: Dashboard
    let series: [Series]
    @Environment(\.palette) private var palette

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
                .frame(width: 9, height: 9)
            Text(row.item.label).font(.subheadline).foregroundStyle(row.stats == nil ? palette.textWeak : palette.text)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let line { Sparkline(series: line.last(300), animate: dashboard.live).frame(width: 84, height: 26) }
            VStack(alignment: .trailing, spacing: 1) {
                switch row.state {
                case .measured(let s):
                    Text(s.loss >= 1 ? "no answer" : s.rttMs.map { "\(ms($0)) ms" } ?? "—").foregroundStyle(palette.text)
                    Text("\(percent(s.loss)) loss").font(.caption).foregroundStyle(s.loss > 0 ? palette.loss : palette.textWeak)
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
            .lineLimit(1)
            .frame(minWidth: 78, alignment: .trailing)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Public Address

/// The addresses the internet sees on the connection named beside them, each with why it is missing.
struct AddressCard: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Public Address", accent: palette.color("color.section.upload")) {
            Text(dashboard.connectionKind).font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                row("IPv4", dashboard.publicAddress(.ipv4))
                row("IPv6", dashboard.publicAddress(.ipv6))
            }
        }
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
#endif
