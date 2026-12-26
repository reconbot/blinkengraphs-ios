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
                        Text(dashboard.verdictTitle)
                            .font(.system(.title2, design: palette.design, weight: .bold))
                            // Paused, Checking and Waiting judge nothing, so they take no severity color.
                            .foregroundStyle(dashboard.severity == nil ? palette.text : tint)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(dashboard.verdictNote).font(.subheadline).foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(Array(rest.enumerated()), id: \.offset) { _, f in
                            Label(dashboard.plain(f.headline), systemImage: icon(f.severity))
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

#endif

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
                        Image(systemName: row.symbol).foregroundStyle(row.color).font(.subheadline).frame(width: 20 * Platform.textScale)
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
        var out = dashboard.walk.filter { ![.upload, .cpu, .memory, .disk].contains($0.id) }.map { step in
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
/// target, each segment in the color of the stop it reaches.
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
        var rtts: [Double?] = []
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
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(stop.name).font(.body.weight(.semibold)).foregroundStyle(palette.text)
                if !stop.detail.isEmpty { Text(stop.detail).font(.caption).foregroundStyle(palette.textWeak) }
            }
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            if stop.rtts.contains(where: { $0 != nil }) {
                PathSpark(rtts: stop.rtts, color: stop.color).frame(width: 76 * Platform.textScale, height: 26 * Platform.textScale)
            }
            VStack(alignment: .trailing, spacing: 1) {
                Text(stop.value).font(.body).foregroundStyle(palette.text)
                if let loss = stop.loss {
                    Text("\(percent(loss)) loss").font(.caption).foregroundStyle(loss > 0 ? palette.loss : palette.textWeak)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .monospacedDigit()
            .frame(minWidth: 78 * Platform.textScale, alignment: .trailing)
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
        let hops = plan.traces.first { $0.family == family }.flatMap { dashboard.hops[$0] }
            ?? plan.traces.lazy.compactMap { dashboard.hops[$0] }.first { !$0.isEmpty }
        // The spec's own line, for its choice of ISP hop and its colors.
        // It blames the way there for the target's loss, so with the network fine it is told of none.
        let line = lead?.stats.map { stats in
            var stats = stats
            if dashboard.targetShown != .network { stats.loss = 0 }
            return PathLine(gateway: gateway, target: stats, label: plan.target.name, hops: hops)
        }
        var out = [Stop(name: Platform.deviceName, detail: auto ? dashboard.path.addresses.first ?? "" : "",
                        value: dashboard.connectionName ?? "Offline", color: palette.severity(up ? .ok : .crit))]
        let address = auto ? dashboard.path.gateway : dashboard.adapters[plan.options.via]?.gateway
        if plan.target != .router, let gateway, let entry = gatewayEntry {
            out.append(Stop(name: "Router", detail: address.map { dashboard.hopNames[$0] ?? $0 } ?? "", value: figure(gateway.rttMs),
                            loss: gateway.loss, color: palette.severity(PathLine.severity(gateway.loss)), rtts: recent(entry.probe)))
        }
        if let isp = line?.stops.first(where: { $0.kind == .isp }), let hop = isp.hop {
            out.append(Stop(name: "Provider", detail: hop.addr.map { dashboard.hopNames[$0] ?? $0 } ?? "", value: figure(isp.rttMs),
                            loss: isp.loss, color: palette.severity(isp.severity), rtts: hop.rtts))
        }
        let target = plan.target
        let detail = target == .router ? address ?? "" : target.name == target.host ? "" : target.host
        if let lead, let stats = lead.stats {
            out.append(Stop(name: target.name, detail: detail, value: stats.loss >= 1 ? "no answer" : figure(stats.rttMs), loss: stats.loss,
                            color: palette.severity(PathLine.severity(stats.loss)), rtts: recent(lead.item.probe)))
        } else {
            out.append(Stop(name: target.name, detail: detail, value: up ? "waiting" : "—", color: palette.textWeak))
        }
        return out
    }

    private func figure(_ v: Double?) -> String { v.map { "\(RTT.display($0)) ms" } ?? "—" }

    private func recent(_ probe: Probe) -> [Double?] {
        (dashboard.window[probe] ?? []).sorted { $0.at < $1.at }.map(\.rttMs)
    }
}

/// A stop's last results, oldest first, broken where one was lost.
private struct PathSpark: View {
    let rtts: [Double?]
    let color: Color

    var body: some View {
        let rtts = rtts, color = color
        Canvas { ctx, size in
            let top = max(rtts.compactMap { $0 }.max() ?? 1, 1) * 1.25
            let step = size.width / Double(max(rtts.count - 1, 1))
            for run in HopTrace.latencyRuns(rtts) {
                let points = run.map { CGPoint(x: Double($0.sweep) * step, y: size.height * (1 - $0.ms / top)) }
                if points.count == 1 {
                    ctx.fill(Path(ellipseIn: CGRect(x: points[0].x - 1, y: points[0].y - 1, width: 2, height: 2)), with: .color(color))
                } else {
                    ctx.stroke(Path { $0.addLines(points) }, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The target's checks

/// The one graph: the last 15 minutes of every check that has answered.
struct TargetLatencyCard: View {
    let dashboard: Dashboard
    let series: [Series]
    /// Nil fills the height it is given.
    var chartHeight: CGFloat? = 190
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Latency", accent: dashboard.severity.map(palette.severity) ?? palette.color("color.section.latency")) {
            Text("last 15 minutes").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            LatencyChart(series: series, now: dashboard.now, span: Double(GraphRange.fifteenMinutes.span ?? 900),
                         label: GraphRange.fifteenMinutes.rawValue, animate: dashboard.live,
                         markers: Series.routeChanges(dashboard, range: .fifteenMinutes))
                .frame(height: chartHeight)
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
                .frame(width: 9 * Platform.textScale, height: 9 * Platform.textScale)
            Text(row.item.label).font(.subheadline).foregroundStyle(row.stats == nil ? palette.textWeak : palette.text)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let line { Sparkline(series: line, animate: dashboard.live).frame(width: 84 * Platform.textScale, height: 26 * Platform.textScale) }
            VStack(alignment: .trailing, spacing: 1) {
                switch row.state {
                case .measured(let s):
                    Text(s.loss >= 1 ? "no answer" : "\(ms(s.rttMs)) ms").foregroundStyle(palette.text)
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
            .frame(minWidth: 78 * Platform.textScale, alignment: .trailing)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Your connection

#if os(iOS)
/// What doesn't go to the target: it tells this network's faults from the target's.
struct ConnectionCard: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Your connection", accent: palette.color("color.section.upload")) {
            VStack(alignment: .leading, spacing: 10) {
                Text("These don't go to the target. They tell your network's faults from the target's.")
                    .font(.caption).foregroundStyle(palette.textWeak)
                if let s = dashboard.stats(.gateway) { row("Router", s) }
                if let s = dashboard.stats(.systemDNS) { row("Your DNS server", s) }
                if dashboard.plan?.target != .cloudflare, let s = dashboard.stats(.icmpIP4) ?? dashboard.stats(.icmpIP6) {
                    row("Cloudflare, to compare", s)
                }
                line("Sign-in page", !dashboard.path.satisfied ? "—" : dashboard.captivePortal ? "Waiting for you" : "None",
                     dashboard.captivePortal ? palette.severity(.warn) : palette.text)
                ConnectionChips(path: dashboard.path)
            }
        }
    }

    private func row(_ name: String, _ s: ProbeStats) -> some View {
        line(name, s.loss >= 1 ? "no answer" : "\(ms(s.rttMs)) ms, \(percent(s.loss)) loss", s.loss > 0 ? palette.loss : palette.text)
    }

    private func line(_ name: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(name).foregroundStyle(palette.textWeak)
            Spacer()
            Text(value).foregroundStyle(color).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
#endif
