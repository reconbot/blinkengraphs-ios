#if os(iOS)
import BlinkengraphsCore
import SwiftUI

/// How the Verdict was reached, as a flow chart: every step in the order it is checked, the way the
/// walk took drawn thick, and what the tapped step read below (ADR 0026). The steps, their order and
/// their exits are the kit's, so the chart can't show a route the Verdict didn't take.
struct VerdictChart: View {
    let dashboard: Dashboard
    /// The Verdict's own color.
    let tint: Color
    /// Scrolls the tapped step's graph into view: the chart is about a screen tall, so it is below the fold.
    var reveal: () -> Void = {}
    @Environment(\.verdictChartPreview) private var preview
    @State private var tapped: RuleStep.ID?
    @ScaledMetric(relativeTo: .footnote) private var scaledPitch = 44.0
    @ScaledMetric(relativeTo: .caption) private var scaledChip = 94.0
    @Environment(\.palette) private var palette

    var body: some View {
        let chart = Chart(dashboard)
        let selected = tapped ?? chart.deciding
        let shape = Metrics(pitch: max(44, scaledPitch), chip: min(scaledChip, 130), rows: chart.rows.count)
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                ForEach(chart.rows) { row in
                    Button {
                        tapped = row.id
                        withAnimation(.smooth) { reveal() }
                    } label: { label(row, selected: row.id == selected, shape: shape) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(row.step.check): \(row.spoken)")
                        .accessibilityAddTraits(row.id == selected ? .isSelected : [])
                }
                verdict(chart, shape: shape)
            }
            .background { routes(chart, shape: shape) }
            .sensoryFeedback(.selection, trigger: selected)
            if let row = chart.rows.first(where: { $0.id == selected }) {
                StepDetail(row: row, dashboard: dashboard).id(Self.detailID)
            }
        }
        .task(id: preview) {
            guard case .detail = preview else { return }
            // Once it is laid out, or there is nowhere to scroll to.
            try? await Task.sleep(for: .milliseconds(80))
            reveal()
        }
    }

    static let detailID = "verdict-step"

    private func ink(_ mark: Chart.Mark) -> Color {
        switch mark {
        case .passed: palette.severity(.ok)
        case .fired(let severity): severity.map(palette.severity) ?? palette.textWeak
        case .pending, .notMeasured, .notReached: palette.textWeak
        }
    }

    private func label(_ row: Chart.Row, selected: Bool, shape: Metrics) -> some View {
        let color = ink(row.mark)
        let box = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let reached = row.mark != .notReached
        return HStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: row.mark.symbol).foregroundStyle(color).font(.subheadline)
                    .frame(width: 18)
                Text(row.step.check)
                    .fontWeight(row.fires ? .semibold : .medium)
                    .foregroundStyle(reached ? palette.text : palette.textWeak)
                    .lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .padding(.horizontal, Metrics.inset)
            .frame(height: shape.box)
            .background(box.fill(palette.background.opacity(reached ? 0.75 : 0.3)))
            .overlay {
                box.strokeBorder(reached ? color.opacity(0.8) : palette.textWeak.opacity(0.4),
                                 style: StrokeStyle(lineWidth: 1, dash: reached && row.mark != .notMeasured ? [] : [3, 3]))
            }
            .overlay { if selected { box.inset(by: -3).stroke(palette.text, lineWidth: 2) } }
            Color.clear.frame(width: Metrics.gap)
            Text(row.exitLabel)
                .font(.caption.weight(row.fires ? .bold : .regular))
                .foregroundStyle(row.fires && row.mark != .pending ? palette.background : palette.textWeak)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 6)
                .frame(width: shape.chip, height: shape.box - 6)
                .background(Capsule().fill(row.fires && row.mark != .pending ? color : palette.background.opacity(0.75)))
                .overlay { Capsule().strokeBorder(row.held ? tint : row.fires ? color : palette.cardEdge, lineWidth: 1) }
                .padding(.trailing, Metrics.gutter)
        }
        .frame(height: shape.pitch)
        .contentShape(Rectangle())
    }

    private func verdict(_ chart: Chart, shape: Metrics) -> some View {
        let box = RoundedRectangle(cornerRadius: shape.box / 2, style: .continuous)
        return HStack(spacing: 6) {
            Text("Verdict").fontWeight(.bold)
            Text(chart.summary)
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .foregroundStyle(palette.text)
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 14)
        .frame(height: shape.box + 4)
        .background(box.fill(tint.opacity(0.25)).background(box.fill(palette.card)))
        .overlay { box.strokeBorder(tint, lineWidth: 2) }
        .padding(.trailing, Metrics.gutter + 10)
        .frame(height: shape.pitch)
        .accessibilityElement(children: .combine)
    }

    /// The lines, under the boxes: first every way out, thin, then the way taken.
    private func routes(_ chart: Chart, shape: Metrics) -> some View {
        let weak = palette.textWeak, faint = weak.opacity(0.45)
        let inks = chart.rows.map { ink($0.mark) }
        return Canvas { ctx, size in
            let rail = size.width - 2, chipEnd = size.width - Metrics.gutter, chipStart = chipEnd - shape.chip
            let spine = Metrics.inset + 9, half = shape.box / 2
            let dns = chart.rows.firstIndex { $0.id == .dns }

            func stroke(_ points: [CGPoint], _ color: Color, taken: Bool, dashed: Bool = false) {
                var path = Path()
                path.addLines(points)
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: taken ? 3 : 1, lineCap: .round, lineJoin: .round,
                                                                          dash: dashed ? [2, 5] : []))
            }
            /// A head ending at `tip`; `toward` is the way it points.
            func arrow(_ tip: CGPoint, toward: CGVector, _ color: Color) {
                let back = CGPoint(x: tip.x - toward.dx * 7, y: tip.y - toward.dy * 7)
                var head = Path()
                head.addLines([tip, CGPoint(x: back.x + toward.dy * 5, y: back.y + toward.dx * 5),
                               CGPoint(x: back.x - toward.dy * 5, y: back.y - toward.dx * 5)])
                head.closeSubpath()
                ctx.fill(head, with: .color(color))
            }

            // The shared way past the other Internet steps to DNS, and each step's way to its exit.
            if let dns, let first = chart.rows.firstIndex(where: { $0.step.exit == .dns }) {
                let join = shape.y(dns) - shape.pitch / 2
                stroke([CGPoint(x: chipEnd, y: shape.y(first)), CGPoint(x: rail, y: shape.y(first)),
                        CGPoint(x: rail, y: join), CGPoint(x: spine, y: join)], faint, taken: false)
            }
            for (i, row) in chart.rows.enumerated() {
                let y = shape.y(i)
                stroke([CGPoint(x: chipStart - Metrics.gap, y: y), CGPoint(x: chipStart, y: y)], faint, taken: false)
                if row.step.exit == .dns { stroke([CGPoint(x: chipEnd, y: y), CGPoint(x: rail, y: y)], faint, taken: false) }
                // On down the spine.
                let below = [CGPoint(x: spine, y: y + half), CGPoint(x: spine, y: shape.y(i + 1) - half)]
                if row.goesOn {
                    // A step that fired without ending the walk colors its exit, not the way on.
                    let on = row.mark == .passed ? inks[i] : weak
                    stroke(below, on, taken: true)
                    arrow(below[1], toward: CGVector(dx: 0, dy: 1), on)
                } else {
                    stroke(below, faint, taken: false)
                }
            }
            for (i, row) in chart.rows.enumerated() where row.fires {
                let color = inks[i], y = shape.y(i), dashed = row.mark == .pending
                stroke([CGPoint(x: chipStart - Metrics.gap, y: y), CGPoint(x: chipStart - 5, y: y)], color, taken: true, dashed: dashed)
                arrow(CGPoint(x: chipStart, y: y), toward: CGVector(dx: 1, dy: 0), color)
                switch row.step.exit {
                case .next: break
                case .dns:
                    guard let dns else { break }
                    let join = shape.y(dns) - shape.pitch / 2, end = CGPoint(x: spine, y: shape.y(dns) - half)
                    stroke([CGPoint(x: chipEnd, y: y), CGPoint(x: rail, y: y), CGPoint(x: rail, y: join),
                            CGPoint(x: spine, y: join), end], color, taken: true, dashed: dashed)
                    arrow(end, toward: CGVector(dx: 0, dy: 1), color)
                case .verdict:
                    let end = CGPoint(x: size.width - Metrics.gutter - 10, y: shape.y(chart.rows.count))
                    stroke([CGPoint(x: chipEnd, y: y), CGPoint(x: rail, y: y), CGPoint(x: rail, y: end.y),
                            CGPoint(x: end.x + 5, y: end.y)], color, taken: true, dashed: dashed)
                    arrow(end, toward: CGVector(dx: -1, dy: 0), color)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Every row is `pitch` tall, so the Canvas finds a row's middle without measuring views.
    private struct Metrics {
        /// At least Apple's 44 pt touch target.
        var pitch: CGFloat
        var chip: CGFloat
        var rows: Int
        var box: CGFloat { pitch - 14 }
        static let gap: CGFloat = 20, gutter: CGFloat = 14, inset: CGFloat = 8

        func y(_ row: Int) -> CGFloat { (CGFloat(row) + 0.5) * pitch }
    }
}

extension VerdictChart {
    /// The kit's walk with Settling's part in it: a step can fire before the Verdict says so, and the
    /// Verdict keeps a Finding a while after its step passes.
    struct Chart {
        enum Mark: Equatable {
            case passed
            /// Firing and in the Verdict. Without a severity it is Paused or Checking, which judge nothing.
            case fired(Severity?)
            /// Firing, but not for `sustain_s` yet.
            case pending
            /// Reached, with nothing to check.
            case notMeasured
            /// The walk ended or turned off before it.
            case notReached

            /// Each differs in shape, not only in color.
            var symbol: String {
                switch self {
                case .passed: "checkmark.circle.fill"
                case .fired(let severity):
                    severity.map { $0 == .crit ? "xmark.circle.fill" : "exclamationmark.circle.fill" } ?? "ellipsis.circle.fill"
                case .pending: "clock"
                case .notMeasured: "questionmark.circle.dashed"
                case .notReached: "minus.circle"
                }
            }
        }

        struct Row: Identifiable {
            var step: RuleStep
            var mark: Mark
            /// Its step passes now, but Settling still holds its Finding in the Verdict.
            var held: Bool
            /// The walk went from it to the step below.
            var goesOn: Bool
            var id: RuleStep.ID { step.id }
            var fires: Bool { step.outcome == .fired }
            var exitLabel: String { step.id.exitLabel }

            var spoken: String {
                let word = switch mark {
                case .passed: "passed"
                case .fired: exitLabel
                case .pending: "\(exitLabel), not certain yet"
                case .notMeasured: "not measured"
                case .notReached: "not checked"
                }
                return held ? "\(word), \(exitLabel) still in the Verdict" : word
            }
        }

        var rows: [Row] = []
        /// Opens selected: the step behind the Verdict's first Finding, or the last one with nothing wrong.
        var deciding = RuleStep.ID.dns
        /// The exits the Verdict names.
        var summary: String

        init(_ d: Dashboard) {
            let shown = d.findings.compactMap(\.rule?.step)
            var bypassing = false
            // iOS measures no upload, CPU, memory or disk (ADR 0014).
            for step in d.walk where ![.upload, .cpu, .memory, .disk].contains(step.id) {
                if step.id == .dns { bypassing = false }
                let fires = step.outcome == .fired
                let mark: Mark = switch step.outcome {
                case .passed: .passed
                case .fired where !shown.contains(step.id): .pending
                case .fired: .fired(d.state.isVerdict ? step.finding?.severity : nil)
                case .skipped: bypassing ? .notReached : .notMeasured
                case .unreached: .notReached
                }
                rows.append(Row(step: step, mark: mark, held: !fires && shown.contains(step.id),
                                goesOn: mark != .notReached && !(fires && step.exit != .next)))
                if fires && step.exit == .dns { bypassing = true }
            }
            if let first = shown.first { deciding = first }
            let labels = shown.map(\.exitLabel)
            summary = labels.isEmpty ? d.findings.first?.headline ?? "" : labels.joined(separator: ", ")
        }
    }
}

extension RuleStep.ID {
    /// What the Verdict says when the step fires, in a word or two.
    fileprivate var exitLabel: String {
        switch self {
        case .measuring: "Paused"
        case .connection: "Offline"
        case .evidence: "Checking"
        case .gateway: "Wi-Fi or LAN"
        case .lan: "LAN unstable"
        case .signIn: "Sign-in page"
        case .families: "One IP family"
        case .internet: "Unreachable"
        case .ping: "Ping filtered"
        case .isp: "ISP problem"
        case .hosts: "One host"
        case .upload: "Upload full"
        case .dns: "DNS problem"
        case .cpu, .memory, .disk: "This device"
        }
    }
}

/// What the selected step read: one graph of its Probes, a row for each, then the comparison the
/// step made. One height for every step, so the screen holds still while a person taps down the
/// chart; the graph takes the room that fewer rows leave.
private struct StepDetail: View {
    let row: VerdictChart.Chart.Row
    let dashboard: Dashboard
    /// Five rows, the most a step reads, under a graph that is still readable.
    @ScaledMetric(relativeTo: .caption) private var height = 300.0
    @Environment(\.palette) private var palette

    private struct Reading: Identifiable {
        var probe: Probe
        var name: String
        var color: Color
        var stats: ProbeStats?
        var results: [ProbeResult]
        var id: Probe { probe }
    }

    var body: some View {
        let readings = row.step.reads.map { read in
            // The same color as the Probe's line on the Latency card.
            let slot = dashboard.layout.entries.first { $0.probe == read.probe }?.slot ?? 0
            return Reading(probe: read.probe, name: read.role.shortName, color: palette.series(slot),
                           stats: dashboard.stats[read.probe], results: dashboard.window[read.probe] ?? [])
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(row.step.check).font(.footnote.weight(.semibold)).foregroundStyle(palette.text)
            if !readings.isEmpty {
                StepGraph(lines: readings.map { .init(color: $0.color, results: $0.results) }, now: dashboard.now,
                          span: readings.map { dashboard.windowSeconds($0.probe) }.max() ?? 30, live: dashboard.live)
                VStack(spacing: 5) { ForEach(readings, content: line) }
            }
            Text(detail).font(.caption).foregroundStyle(palette.textWeak)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.background))
    }

    private func line(_ r: Reading) -> some View {
        HStack(spacing: 8) {
            Circle().fill(r.color).frame(width: 8, height: 8)
            Text(r.name).foregroundStyle(palette.text)
            Spacer(minLength: 0)
            if let stats = r.stats {
                Text("\(percent(stats.loss)) lost").foregroundStyle(stats.loss > 0 ? palette.loss : palette.textWeak)
                Text("\(ms(stats.rttMs)) ms").foregroundStyle(palette.text).fontWeight(.semibold)
                    .frame(minWidth: 52, alignment: .trailing)
            } else {
                Text("no result").foregroundStyle(palette.textWeak)
            }
        }
        .font(.caption).monospacedDigit().lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let timing = SpecResources.defaults.verdict
        let settling: String? = row.mark == .pending
            ? "It has to last \(Int(timing.sustainS)) s before the Verdict says so."
            : row.held ? "The Verdict says it until this has passed for \(Int(timing.holdS)) s." : nil
        let raw = row.step.detail
        // A sentence gets its capital; a Probe's address ("dns://system 0% lost") stays as typed.
        let text = raw.prefix { $0 != " " }.contains("://") ? raw : raw.prefix(1).uppercased() + raw.dropFirst()
        return [text + ".", settling].compactMap { $0 }.joined(separator: " ")
    }
}

extension Role {
    /// A Diagnostics member's name in a narrow row.
    fileprivate var shortName: String {
        switch self {
        case .icmpIP4: "IPv4 · ICMP"
        case .icmpIP6: "IPv6 · ICMP"
        case .httpsIP4: "IPv4 · HTTPS"
        case .httpsIP6: "IPv6 · HTTPS"
        default: title
        }
    }
}

/// A step's Probes over the stats window the Verdict judged, on one scale. Losses are marks in a
/// strip under the lines, so they never cut through them.
private struct StepGraph: View {
    struct Line {
        var color: Color
        var results: [ProbeResult]
    }

    let lines: [Line]
    let now: Double
    /// The stats window.
    let span: Double
    let live: Bool
    @Environment(\.graphsHeld) private var held
    @State private var width = 0.0
    @Environment(\.displayScale) private var displayScale
    @Environment(\.palette) private var palette

    var body: some View {
        let peak = lines.flatMap(\.results).compactMap(\.rttMs).max()
        let top = GraphScale.niceCeiling(max(peak ?? 0, 1) * 1.1)
        let grid = palette.cardEdge, loss = palette.loss, stroke = palette.lineWidth, now = now, animate = live && !held
        // Oldest first, cut into runs at each loss.
        let drawn = lines.map { line in
            let results = line.results.sorted { $0.at < $1.at }
            let runs = results.split { $0.rttMs == nil }.map { $0.map { (t: $0.at, v: $0.rttMs ?? 0) } }
            return (color: line.color, runs: runs, lost: results.filter { $0.rttMs == nil }.map(\.at))
        }
        // The window drops a result the moment it is this old, which would pull the line in from the
        // left edge each second: a live graph shows two seconds less.
        let shown = live && span <= 60 ? span - 2 : span
        let interval = ChartMotion.frameInterval(span: shown, pixels: width * displayScale)
        VStack(spacing: 2) {
            EasedScale(top: top) { top in
                TimelineView(.animation(minimumInterval: interval, paused: !animate)) { @Sendable context in
                    let edge = animate ? max(context.date.timeIntervalSince1970, now) : now
                    Canvas { @Sendable ctx, size in
                        ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
                        let strip = 6.0, plot = CGRect(x: 0, y: 1, width: size.width, height: max(1, size.height - strip - 5))
                        for y in [plot.minY, plot.midY, plot.maxY] {
                            ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                                       with: .color(grid), lineWidth: 0.5)
                        }
                        let x = { (at: Double) in size.width * (1 - (edge - at) / max(shown, 1)) }
                        for line in drawn {
                            for run in line.runs {
                                let points = ChartMotion.cut(run, at: edge - ChartMotion.hold).map {
                                    CGPoint(x: x($0.t), y: plot.maxY - plot.height * min($0.v / top, 1))
                                }
                                if points.count > 1 {
                                    ctx.stroke(Path { $0.addLines(points) }, with: .color(line.color),
                                               style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                                } else if let p = points.first {
                                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(line.color))
                                }
                            }
                            for at in line.lost {
                                let mark = CGRect(x: min(x(at) - 1.5, size.width - 3), y: size.height - strip, width: 3, height: strip)
                                ctx.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(loss))
                            }
                        }
                    }
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .topLeading) {
                if peak != nil {
                    Text("\(Int(top)) ms").padding(.horizontal, 3).background(palette.background.opacity(0.8)).padding(.top, 2)
                }
            }
            .overlay {
                if lines.allSatisfy(\.results.isEmpty) { Text("No results yet").font(.footnote) }
            }
            HStack {
                Text("\(Int(shown)) s ago")
                Spacer()
                Text("now")
            }
        }
        .font(.caption2).foregroundStyle(palette.textWeak).monospacedDigit()
        .frame(maxHeight: .infinity)
        // The rows under it say it in numbers.
        .accessibilityHidden(true)
    }
}
#endif
