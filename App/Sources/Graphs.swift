import BlinkengraphsCore
import SwiftUI

extension GraphRange {
    /// Gridlines, counted back from now: the step of the shortest fixed range that covers `span`.
    static func axisStep(span: Double) -> Double {
        switch span {
        case ...60: 20
        case ...900: 300
        case ...3600: 900
        case ...86_400: 21_600
        default: 86_400 * max(1, (span / 86_400 / 7).rounded(.up))
        }
    }
}

/// One graphed Probe's line (ProbeLayout), drawn from one source per range
/// (spec rules/history.md, "Graph ranges").
struct Series: Identifiable {
    var probe: Probe
    var color: Color
    /// The legend's name: the Probe's label, or in Compare the label and its Link
    /// ("Cloudflare IPv4 · Wi-Fi").
    var label: String
    var link: BlinkengraphsCore.Link
    /// One per bucket with results or Paused, oldest first; a point's time is its bucket's start.
    var points: [GraphPoint]
    /// The graphs' right edge, which moves every refresh; buckets don't.
    var now: Double
    var span: Double
    /// The range, by name: `span` of All grows with the clock.
    var zoom: String
    /// Seconds after a bucket ends before its point is closed (spec rules/history.md, "Provisional").
    var g: Int
    var id: String { label }

    /// A point's time against `now`: negative seconds, sliding left as time passes.
    func x(_ p: GraphPoint) -> Double { Double(p.at) - now }

    /// The points as runs (rules/history.md, "Drawing"): a run breaks at a bucket with no point, a
    /// Paused one, and one whose results were all lost, so an outage is a gap in every graph of
    /// this series. Provisional points, which can still change, are left out unless asked for.
    func runs(provisional: Bool = false) -> [[(t: Double, v: Double)]] {
        var runs: [[(t: Double, v: Double)]] = [], run: [(t: Double, v: Double)] = []
        var end = Int.min
        for p in points where provisional || !p.provisional {
            if p.at > end || p.state != .value, !run.isEmpty { runs.append(run); run = [] }
            end = p.at + p.width
            guard p.state == .value, let v = p.value else { continue }
            run.append((Double(p.at), v))
        }
        if !run.isEmpty { runs.append(run) }
        return runs
    }

    /// Over the whole range, for the legend, in the chosen aggregate.
    var summary: Double?
    var aggregate: Aggregate
    /// Nil with no result in the range: that is not 0%.
    var loss: Double?

    /// The span every series of `range` shares, so All lines up across Probes: from the
    /// oldest A3 Row to now, at least a day.
    static func span(_ d: Dashboard, range: GraphRange) -> Double {
        if let span = range.span { return Double(span) }
        let oldest = d.history?.oldestDay.map(Double.init) ?? d.now
        return max(86_400, d.now - oldest)
    }

    /// One line per graphed Probe on `link` (the default-route Link when nil); with `compare`,
    /// the first internet Probe on every measured Link instead, one color per Link (ADR 0014).
    static func all(_ d: Dashboard, range: GraphRange, palette: Palette, aggregate: Aggregate,
                    link: BlinkengraphsCore.Link? = nil, compare: Bool = false) -> [Series] {
        guard let history = d.history else { return [] }
        let span = span(d, range: range), now = Int(d.now.rounded(.down))
        // `keep`: a graphed Probe keeps its legend row before its first result, so rows don't pop
        // in one by one after a launch.
        func line(_ probe: Probe, on link: BlinkengraphsCore.Link, color: Color, label: String, keep: Bool = false) -> Series? {
            let source = history.source(HistoryKey(link: link, probe: probe))
            let points = Graph.points(range, now: now, source: source, aggregate: aggregate)
            guard keep || points.contains(where: { $0.state != .paused }) else { return nil }
            let summary = Graph.summary(range, now: now, source: source, aggregate: aggregate)
            return Series(probe: probe, color: color, label: label, link: link, points: points,
                          now: d.now, span: span, zoom: range.rawValue, g: history.g, summary: summary.value, aggregate: aggregate, 
                          loss: summary.value == nil && summary.loss == 0 ? nil : summary.loss)
        }
        if compare {
            guard let primary = d.primary else { return [] }
            let links = d.links.isEmpty ? [d.path.link] : d.links.map(\.link)
            return links.compactMap { l in
                line(primary.probe, on: l, color: palette.color(l.colorToken), label: "\(primary.name) · \(l.displayName)")
            }
        }
        let link = link ?? d.path.link
        let graphed = d.layout.graphed
        return graphed.compactMap { entry in
            // Two Probes of one host share its label; what they send tells them apart.
            let shared = graphed.filter { $0.label == entry.label }.count > 1
            return line(entry.probe, on: link, color: palette.series(entry.slot),
                        label: shared ? "\(entry.name) · \(entry.kind)" : entry.name, keep: d.live)
        }
    }

    /// When the default-route Link changed within the span, and to what, for markers on ranges
    /// drawn from Raw. The name tells a data-SIM switch from a switch to Wi-Fi.
    static func routeChanges(_ d: Dashboard, range: GraphRange) -> [RouteMarker] {
        guard range.level == 0, let span = range.span, let history = d.history else { return [] }
        return history.routes.dropFirst().map { RouteMarker(at: Double($0.at), to: $0.link?.markerName ?? "Offline") }
            .filter { $0.at > d.now - Double(span) }
    }
}

/// A dashed line where the default-route Link changed, labelled with what it changed to.
struct RouteMarker: Sendable {
    var at: Double
    var to: String
}

// MARK: - Latency

struct LatencyCard: View {
    let dashboard: Dashboard
    let series: [Series]
    @Binding var range: GraphRange
    /// Off while scrolling: the chart holds still under the finger.
    let animate: Bool
    /// The Link charted when not comparing.
    var link: BlinkengraphsCore.Link? = nil
    var compare: Binding<Bool>? = nil
    /// Taller on Apple TV, where the chart is the screen's centrepiece.
    var chartHeight: CGFloat = 190
    @State private var hidden: Set<String> = []
    @Environment(\.palette) private var palette

    var body: some View {
        let all = series
        let shown = all.filter { !hidden.contains($0.label) }
        // The Verdict's severity shows as the latency card's left edge (spec tokens/README.md).
        Card(title: "Latency", accent: dashboard.severity.map(palette.severity) ?? palette.color("color.section.latency")) {
            RangePicker(range: $range)
        } content: {
            if let compare, dashboard.links.count > 1 {
                Picker("Chart", selection: compare) {
                    Text(link?.displayName ?? "This network").tag(false)
                    Text("Compare networks").tag(true)
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: compare.wrappedValue)
            }
            LatencyChart(series: shown, now: dashboard.now, span: Series.span(dashboard, range: range),
                         label: range.rawValue, animate: animate && dashboard.live,
                         markers: Series.routeChanges(dashboard, range: range))
                .frame(height: chartHeight)
                .overlay {
                    if !all.contains(where: { s in s.points.contains { $0.state != .paused } }) {
                        Text(dashboard.path.satisfied ? "Collecting…" : "Paused: no network path")
                            .font(.footnote).foregroundStyle(palette.textWeak)
                    }
                }
            VStack(spacing: 2) {
                ForEach(all) { s in
                    LegendRow(series: s, jitter: s.link == dashboard.path.link ? dashboard.stats[s.probe]?.jitterMs : nil,
                              hidden: hidden.contains(s.label))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.smooth) {
                                if hidden.remove(s.label) == nil { hidden.insert(s.label) }
                            }
                        }
                        .sensoryFeedback(.selection, trigger: hidden.contains(s.label))
                }
            }
        }
    }
}

/// The gping-style chart, drawn with Canvas. A TimelineView moves the right edge with the clock,
/// so every point scrolls at one speed, frame by frame, however often data arrives. Swift Charts
/// animated mark by mark instead: points changed identity as gaps scrolled off and flew in and
/// out, and each 1 s animation stalled when a refresh took longer.
private struct LatencyChart: View {
    let series: [Series]
    /// When the data was taken.
    let now: Double
    let span: Double
    let label: String
    /// Scroll with the clock; off while the user scrolls and for fixed demo data.
    let animate: Bool
    /// Where the default-route Link changed (spec rules/history.md, "Graph ranges").
    var markers: [RouteMarker] = []
    @Environment(\.palette) private var palette

    var body: some View {
        // The area under a line is filled only when it is the one line shown: several fills hide each other.
        let frame = ChartFrame(lines: lines, paused: paused, loss: worstLoss, markers: markers, yMax: yMax, span: span,
                               firstAt: series.compactMap { $0.points.first?.at }.min().map(Double.init),
                               grid: palette.cardEdge, weak: palette.textWeak, card: palette.card, lossColor: palette.loss,
                               lineWidth: palette.lineWidth, dash: palette.dash("latency"), glow: palette.style.glow,
                               fill: series.count == 1 ? palette.style.fillOpacity : 0)
        MovingChart(frame: frame, now: now, animate: animate, zoom: label)
        .accessibilityElement()
        .accessibilityLabel("Latency over \(label == "All" ? "all history" : "the last \(label)")")
    }

    private var lines: [ChartLine] { series.map(ChartLine.init) }

    private var paused: [(start: Double, width: Double)] {
        Set(series.flatMap { $0.points.filter { $0.state == .paused }.map { [$0.at, $0.width] } })
            .map { (Double($0[0]), Double($0[1])) }
    }

    private var worstLoss: [(start: Double, width: Double, loss: Double)] {
        var worst: [Int: (width: Int, loss: Double)] = [:]
        for s in series {
            for p in s.points where (p.loss ?? 0) > 0 {
                worst[p.at] = (p.width, max(worst[p.at]?.loss ?? 0, p.loss!))
            }
        }
        return worst.map { (Double($0.key), Double($0.value.width), $0.value.loss) }
    }

    /// Room above the busiest line, ignoring its rarest spikes; a round number, so the scale
    /// changes only when the data crosses one.
    private var yMax: Double {
        let values = series.flatMap { $0.points.compactMap(\.value) }.sorted()
        guard !values.isEmpty else { return 50 }
        let p98 = values[Int(Double(values.count - 1) * 0.98)]
        return GraphScale.niceCeiling(max(10, p98 * 1.15))
    }
}

/// Draws a ChartFrame against the clock. A new range zooms to its span and a new scale eases to
/// its top, where both used to snap (ADR 0030).
private struct MovingChart: View {
    let frame: ChartFrame
    /// When the data was taken.
    let now: Double
    let animate: Bool
    /// The range shown: a new one zooms. Not the span, which for All grows every second.
    let zoom: String
    @State private var width = 0.0
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Target: Equatable {
        var zoom: String
        var yMax: Double
    }

    var body: some View {
        ScaledChart(frame: frame, now: now, animate: animate,
                    interval: ChartMotion.frameInterval(span: frame.span, pixels: width * displayScale),
                    yMax: frame.yMax, logSpan: log(frame.span))
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: Target(zoom: zoom, yMax: frame.yMax))
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}

/// The part SwiftUI interpolates: the scale's top, and the span by ratio, so 1m to 7d zooms evenly.
private struct ScaledChart: View, Animatable {
    let frame: ChartFrame
    let now: Double
    let animate: Bool
    let interval: Double
    var yMax: Double
    var logSpan: Double

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(yMax, logSpan) }
        set { yMax = newValue.first; logSpan = newValue.second }
    }

    var body: some View {
        let frame = frame, now = now, animate = animate, view = (yMax: yMax, span: exp(logSpan))
        // SwiftUI may run this TimelineView and its Canvas on its async-render thread rather than the
        // main actor, so both closures are @Sendable and read only values; main-actor closures trap there.
        TimelineView(.animation(minimumInterval: interval, paused: !animate)) { @Sendable context in
            // Live data is stamped with the clock, so it never runs ahead of the edge.
            let edge = animate ? max(context.date.timeIntervalSince1970, now) : now
            Canvas { @Sendable ctx, size in frame.draw(&ctx, size: size, edge: edge, yMax: view.yMax, span: view.span) }
        }
    }
}

/// One Probe's line, as a ChartFrame draws it.
private struct ChartLine: Sendable {
    var color: Color
    var runs: [[(t: Double, v: Double)]]
    /// How long after its bucket's start a point can still change.
    var settles: Double

    init(_ s: Series) {
        color = s.color
        runs = s.runs(provisional: true)
        settles = Double((s.points.last?.width ?? 0) + s.g)
    }
}

/// Everything a chart draws, computed on the main actor, so drawing needs nothing else and
/// can run on whichever thread SwiftUI renders the Canvas.
private struct ChartFrame: Sendable {
    var lines: [ChartLine]
    var paused: [(start: Double, width: Double)] = []
    var loss: [(start: Double, width: Double, loss: Double)] = []
    /// Where the default-route Link changed (spec rules/history.md, "Graph ranges").
    var markers: [RouteMarker] = []
    var yMax: Double
    var span: Double
    /// The first point; before it there is no data (rules/history.md, "Drawing").
    var firstAt: Double?
    var grid: Color
    var weak: Color
    /// What the chart is drawn on, for the gap around a line's dot.
    var card: Color
    var lossColor: Color
    /// The Theme's Style (spec tokens/README.md, "Style").
    var lineWidth: CGFloat
    var dash: [CGFloat]
    var glow = 0.0
    var fill: Double
    /// Off for a Probe card's small graph: no scale, and a fill that fades out at the floor.
    var axes = true

    static let bottom = 18 * Platform.textScale

    /// Adjacent Paused buckets as one band, so each band is filled and named once.
    static func merged(_ buckets: [(start: Double, width: Double)]) -> [(start: Double, width: Double)] {
        var bands: [(start: Double, width: Double)] = []
        for b in buckets.sorted(by: { $0.start < $1.start }) {
            if let last = bands.last, b.start <= last.start + last.width {
                bands[bands.count - 1].width = max(last.width, b.start + b.width - last.start)
            } else {
                bands.append(b)
            }
        }
        return bands
    }

    /// `yMax` and `span` are the frame's own, or on the way there from the ones before.
    func draw(_ ctx: inout GraphicsContext, size: CGSize, edge: Double, yMax: Double, span: Double) {
        let levels = axes ? gridLevels(ctx) : []
        // As wide as the widest label: "1,500" was cut off at a fixed width.
        let leading = max(30 * Platform.textScale, 6 + (levels.map { $0.label.measure(in: size).width }.max() ?? 0))
        // Room right of "now" for the dot at a line's end, which the edge cut in half.
        let dot = max(2, lineWidth * (axes ? 1.4 : 1.2)), gap = axes ? 1.5 : 1, right = dot + gap
        let plot = axes
            ? CGRect(x: leading, y: 4, width: max(1, size.width - leading - right), height: max(1, size.height - Self.bottom - 4))
            : CGRect(x: 0, y: dot, width: max(1, size.width - right), height: max(1, size.height - 2 * dot))
        if axes { drawGrid(&ctx, plot, levels: levels, yMax: yMax, span: span) }
        var clipped = ctx
        clipped.clip(to: Path(axes ? plot : CGRect(origin: .zero, size: size)))
        var tips: [(at: CGPoint, color: Color)] = []
        let x = { (t: Double) in plot.maxX - CGFloat((edge - t) / span) * plot.width }
        let y = { (v: Double) in plot.maxY - CGFloat(min(v, yMax) / yMax) * plot.height }
        // Before the first point there is no data (rules/history.md, "Drawing").
        // Counted from the range's own start, so a zoom doesn't shade what it is leaving.
        if let first = firstAt, first > edge - self.span {
            let start = max(plot.minX, x(edge - self.span))
            clipped.fill(Path(CGRect(x: start, y: plot.minY, width: max(0, x(first) - start), height: plot.height)),
                         with: .color(weak.opacity(0.04)))
        }
        // Paused: not measuring, never loss. A Pause is machine-wide, so every line shares it. A faint
        // wash between thin edges: after a launch it covers most of the chart (ADR 0030).
        for (start, width) in Self.merged(paused) {
            let band = CGRect(x: x(start), y: plot.minY, width: max(1, x(start + width) - x(start)), height: plot.height)
            clipped.fill(Path(band), with: .color(weak.opacity(0.08)))
            for side in [band.minX, band.maxX] where side > plot.minX + 1 && side < plot.maxX - 1 {
                clipped.fill(Path(CGRect(x: side - 0.5, y: plot.minY, width: 1, height: plot.height)), with: .color(weak.opacity(0.3)))
            }
            // Named, so a band isn't read as loss: the app wasn't measuring then (rules/history.md, "Pauses").
            let shown = band.intersection(plot)
            if shown.width >= 48 {
                clipped.draw(clipped.resolve(Text("Paused").font(.caption2).foregroundStyle(weak)),
                             at: CGPoint(x: shown.midX, y: plot.maxY - 4), anchor: .bottom)
            }
        }
        var nextLabel = CGFloat.infinity
        for m in markers.sorted(by: { $0.at > $1.at }) {
            let mx = x(m.at)
            var line = Path()
            line.move(to: CGPoint(x: mx, y: plot.minY))
            line.addLine(to: CGPoint(x: mx, y: plot.maxY))
            clipped.stroke(line, with: .color(weak), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            // Close switches would print over each other; the last one's name says where the route ended up.
            guard mx >= plot.minX, mx <= plot.maxX, nextLabel - mx > 56 * Platform.textScale else { continue }
            nextLabel = mx
            // Right of the line, or left of it near the right edge, so "now" doesn't clip it.
            let right = mx < plot.maxX - 56 * Platform.textScale
            clipped.draw(clipped.resolve(Text(m.to).font(.caption2).foregroundStyle(weak)),
                         at: CGPoint(x: mx + (right ? 3 : -3), y: plot.minY + 1), anchor: right ? .topLeading : .topTrailing)
        }
        // Loss along the floor, one tick per bucket at its worst Probe's loss.
        for (start, width, l) in loss {
            let r = CGRect(x: x(start), y: plot.maxY - plot.height * 0.06,
                           width: max(1, x(start + width) - x(start)), height: plot.height * 0.06)
            clipped.fill(Path(r), with: .color(lossColor.opacity(0.25 + 0.75 * min(1, l * 2.5))))
        }
        for line in lines {
            let head = edge - ChartMotion.hold
            let runs = line.runs.map { ChartMotion.cut($0, at: head) }.filter { !$0.isEmpty }
            // The line's end can still change: marked with a dot (rules/history.md, "Drawing").
            let newest = line.runs.last { ($0.first?.t ?? .infinity) <= head }
            let open = newest.map { ChartMotion.canChange($0, at: head, clock: edge, settles: line.settles) } ?? false
            let tip = open ? runs.last?.last : nil
            if let p = tip, p.t >= edge - span { tips.append((CGPoint(x: x(p.t), y: y(p.v)), line.color)) }
            for run in runs {
                if run.count == 1, let p = run.first {
                    // The end's dot already marks it.
                    if p.t == tip?.t { continue }
                    let c = CGPoint(x: x(p.t), y: y(p.v))
                    clipped.fill(Path(ellipseIn: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)), with: .color(line.color))
                    continue
                }
                var path = Path()
                for (i, p) in run.enumerated() {
                    let pt = CGPoint(x: x(p.t), y: y(p.v))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                let stroke = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dash)
                if fill > 0, let first = run.first, let last = run.last {
                    var area = path
                    area.addLine(to: CGPoint(x: x(last.t), y: plot.maxY))
                    area.addLine(to: CGPoint(x: x(first.t), y: plot.maxY))
                    area.closeSubpath()
                    clipped.fill(area, with: axes ? .color(line.color.opacity(fill)) : .linearGradient(
                        Gradient(colors: [line.color.opacity(fill), line.color.opacity(0)]),
                        startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
                }
                if glow > 0 {
                    // A halo in the line's own color.
                    var halo = clipped
                    halo.addFilter(.blur(radius: glow))
                    halo.stroke(path, with: .color(line.color), style: stroke)
                }
                clipped.stroke(path, with: .color(line.color), style: stroke)
            }
        }
        // Over every line, each in a gap of the card's color, so they stay apart where lines meet.
        for (p, color) in tips {
            let r = CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2)
            ctx.fill(Path(ellipseIn: r.insetBy(dx: -gap, dy: -gap)), with: .color(card))
            ctx.fill(Path(ellipseIn: r), with: .color(color))
        }
    }

    /// The horizontal gridlines' values, with their labels.
    private func gridLevels(_ ctx: GraphicsContext) -> [(value: Double, label: GraphicsContext.ResolvedText)] {
        // A step of 2.5 makes 2.5 and 7.5, which `Int` would label 2 and 7.
        stride(from: 0, through: yMax + 0.001, by: GraphScale.niceCeiling(yMax / 4)).map { v in
            (v, ctx.resolve(Text(v.formatted(.number.precision(.fractionLength(0...1)))).font(.caption2).foregroundStyle(weak)))
        }
    }

    /// Fixed gridlines: ages are measured back from the edge, so they hold still as data scrolls.
    /// The ages fade while a zoom is far from its range, where they would crowd together.
    private func drawGrid(_ ctx: inout GraphicsContext, _ plot: CGRect,
                          levels: [(value: Double, label: GraphicsContext.ResolvedText)], yMax: Double, span: Double) {
        let shading = GraphicsContext.Shading.color(grid)
        for (v, label) in levels where v <= yMax * 1.001 {
            let y = plot.maxY - CGFloat(v / yMax) * plot.height
            ctx.stroke(Path { $0.move(to: CGPoint(x: plot.minX, y: y)); $0.addLine(to: CGPoint(x: plot.maxX, y: y)) },
                       with: shading, lineWidth: 0.5)
            ctx.draw(label, at: CGPoint(x: plot.minX - 4, y: y), anchor: .trailing)
        }
        var ages = ctx
        ages.opacity = max(0, 1 - 2 * abs(log(span / self.span)))
        let ageStep = GraphRange.axisStep(span: self.span)
        var age = 0.0
        while age <= self.span + 0.001 {
            let x = plot.maxX - CGFloat(age / span) * plot.width
            ages.stroke(Path { $0.move(to: CGPoint(x: x, y: plot.minY)); $0.addLine(to: CGPoint(x: x, y: plot.maxY)) },
                       with: shading, style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
            ages.draw(Text(axisLabel(-age)).font(.caption2).foregroundStyle(weak),
                     at: CGPoint(x: x, y: plot.maxY + 3), anchor: age == 0 ? .topTrailing : age >= self.span - 0.001 ? .topLeading : .top)
            age += ageStep
        }
    }

    /// In the unit of the range's gridline step, so 7d reads -1d, not -24h.
    private func axisLabel(_ s: Double) -> String {
        let a = -s
        if a == 0 { return "now" }
        switch GraphRange.axisStep(span: span) {
        case ..<60: return "-\(Int(a))s"
        case ..<3600: return "-\(Int(a / 60))m"
        case ..<86_400: return "-\(Int(a / 3600))h"
        default: return "-\(Int(a / 86_400))d"
        }
    }
}

private struct LegendRow: View {
    let series: Series
    let jitter: Double?
    let hidden: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(hidden ? Color.clear : series.color)
                .overlay(Circle().strokeBorder(series.color, lineWidth: 1.5))
                .frame(width: 9, height: 9)
            Text(series.label)
                .foregroundStyle(hidden ? palette.textWeak : palette.text)
                // Shrink before cutting: "Cloudflar…v4 · HTTPS" loses the name that tells lines apart.
                .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.middle)
            Spacer(minLength: 6)
            Text("\(series.aggregate.label) \(ms(series.summary)) ms").foregroundStyle(palette.text)
            let loss = series.loss.map(percent) ?? "—"
            Text(loss)
                .foregroundStyle(["0%", "—"].contains(loss) ? palette.textWeak : palette.loss)
                .frame(width: 38 * Platform.textScale, alignment: .trailing)
            Text(jitter.map { "±\(ms($0))" } ?? "")
                .foregroundStyle(palette.textWeak)
                .frame(width: 44 * Platform.textScale, alignment: .trailing)
        }
        .font(.caption.weight(.medium))
        .monospacedDigit()
        .padding(.vertical, 3)
        .opacity(hidden ? 0.6 : 1)
    }
}

struct RangePicker: View {
    @Binding var range: GraphRange
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 2) {
            ForEach(GraphRange.allCases) { r in
                Button(r.rawValue) { withAnimation(.smooth) { range = r } }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(range == r ? palette.accentText : palette.textWeak)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    // The selected range is filled in the Theme's accent (spec tokens/README.md).
                    .background { if range == r { RoundedRectangle(cornerRadius: palette.cardRadius / 2).fill(palette.accent) } }
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: range)
    }
}

// MARK: - Probes

/// The Probes that time a round trip, one card per label: "Cloudflare IPv4" holds its ICMP and
/// its HTTPS Probe.
struct ProbeGrid: View {
    struct Group: Identifiable {
        var entries: [ProbeLayout.Entry]
        var id: String { entries[0].label }
    }

    let dashboard: Dashboard
    let series: [Series]
    /// A card's narrowest width; Apple TV's larger type needs wider cards.
    var minimum: CGFloat = 165
    /// Off while scrolling, as for the Latency chart.
    var animate = true

    /// Probes that have reported or said why they sent nothing, grouped by label in layout order.
    static func groups(_ d: Dashboard) -> [Group] {
        var out: [Group] = []
        for entry in d.layout.cards where d.stats[entry.probe] != nil || d.notSent[entry.probe] != nil {
            if let i = out.firstIndex(where: { $0.id == entry.label }) { out[i].entries.append(entry) }
            else { out.append(Group(entries: [entry])) }
        }
        return out
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 12)], spacing: 12) {
            ForEach(Self.groups(dashboard)) { group in
                ProbeCard(entries: group.entries, dashboard: dashboard,
                          series: series.first { s in group.entries.contains { $0.probe == s.probe } },
                          animate: animate && dashboard.live)
            }
        }
    }
}

private struct ProbeCard: View {
    @AppStorage(Aggregate.readoutStorageKey) private var aggregate = SpecResources.defaults.readoutAggregate
    let entries: [ProbeLayout.Entry]
    let dashboard: Dashboard
    let series: Series?
    let animate: Bool
    @Environment(\.palette) private var palette

    init(entries: [ProbeLayout.Entry], dashboard: Dashboard, series: Series?, animate: Bool) {
        self.entries = entries
        self.dashboard = dashboard
        self.series = series
        self.animate = animate
    }

    var body: some View {
        // The first Probe with stats leads the card.
        let lead = entries.first { dashboard.stats[$0.probe] != nil }?.probe
        let leadStats = lead.flatMap { dashboard.stats[$0] }
        let leadValue = lead.flatMap { shown($0) }
        let accent = series?.color ?? palette.series(entries[0].slot)
        Card(title: entries[0].name, accent: accent) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(ms(leadValue))
                    .font(.system(size: 30, weight: .semibold, design: palette.design))
                    .foregroundStyle(palette.text)
                    // p95 values reach three digits; shrink rather than wrap beside the loss badge.
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                // The shown latency names its aggregate unless it is the median (rules/probe-stats.md).
                Text(aggregate == .p50 ? "ms" : "ms \(aggregate.label)").font(.caption).foregroundStyle(palette.textWeak)
                Spacer()
                if let loss = leadStats?.loss, loss > 0 {
                    Text(percent(loss))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.loss)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(palette.loss.opacity(0.15)))
                }
            }
            .monospacedDigit()
            if entries[0].probe.isGateway, let gw = dashboard.path.gateway {
                Text(gw).font(.caption).foregroundStyle(palette.textWeak).lineLimit(1).padding(.top, -8)
            }
            if let series { Sparkline(series: series, animate: animate).frame(height: 34) }
            VStack(spacing: 4) {
                ForEach(entries) { entry in
                    HStack {
                        Text(entry.kind).foregroundStyle(palette.textWeak)
                        Spacer()
                        value(entry.probe)
                    }
                }
            }
            .font(.caption)
            .monospacedDigit()
        }
        .animation(.smooth, value: leadValue)
    }

    @ViewBuilder private func value(_ p: Probe) -> some View {
        if let why = dashboard.notSent[p] {
            // Not a failure: it sent nothing (spec rules/probe.md, "Results").
            switch why {
            case .denied: Text("LAN denied").foregroundStyle(palette.severity(.warn))
            case .unresolved: Text("No address").foregroundStyle(palette.severity(.warn))
            case .unreachable: Text("No route").foregroundStyle(palette.textWeak)
            }
        } else if let s = dashboard.stats[p] {
            HStack(spacing: 6) {
                if s.loss > 0 { Text(percent(s.loss)).foregroundStyle(palette.loss) }
                Text("\(ms(shown(p))) ms").foregroundStyle(palette.text)
            }
        }
    }

    /// spec rules/probe-stats.md, "Shown latency": the chosen aggregate of the Probe's window.
    private func shown(_ p: Probe) -> Double? {
        guard let stats = dashboard.stats[p] else { return nil }
        return ShownLatency.value(dashboard.window[p] ?? [], stats: stats, aggregate: aggregate, now: dashboard.now,
                                  windowSeconds: dashboard.windowSeconds(p))
    }
}

/// The card's small graph. It breaks where the Latency chart does, so an outage is a gap in
/// both; one unbroken line across lost Rounds read as a network that stayed up.
private struct Sparkline: View {
    let series: Series
    let animate: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let line = ChartLine(series)
        let highest = line.runs.joined().map { $0.v }.max() ?? 1
        MovingChart(frame: ChartFrame(lines: [line], yMax: GraphScale.niceCeiling(max(highest, 1) * 1.1), span: series.span,
                                      grid: palette.cardEdge, weak: palette.textWeak, card: palette.card, lossColor: palette.loss,
                                      lineWidth: palette.style.lineWidth, dash: palette.dash("latency"),
                                      // The Theme's fill, fading to nothing at the floor; 0 draws none.
                                      fill: min(1, palette.style.fillOpacity * 2), axes: false),
                    now: series.now, animate: animate, zoom: series.zoom)
            .accessibilityHidden(true)
    }
}

// MARK: - Hop Trace

struct HopTraceCard: View {
    /// The trace Probe's label.
    let title: String
    let rows: [HopRow]
    let names: [String: String]
    /// Seconds between sweeps, for the graphs to slide at; nil holds them at the newest (fixed demo data).
    var period: Double?
    @State private var reading: HopReading?
    @State private var motion = HopMotion()
    @Environment(\.graphsHeld) private var held
    @Environment(\.hopReadingPreview) private var preview
    @Environment(\.palette) private var palette

    var body: some View {
        // Runs of silent hops fold into one line (spec rules/hop-trace.md, "Silent hops").
        let lines = HopTrace.foldingSilentHops(rows)
        let top = HopTrace.latencyTop(rows)
        let window = SpecResources.defaults.hopTrace.hopWindow
        let shown = reading ?? preview.map { HopReading(ttl: 0, age: $0) }
        Card(title: "Hop Trace", accent: palette.color("color.section.network")) {
            Text(title).font(.caption).foregroundStyle(palette.textWeak).lineLimit(1).truncationMode(.middle)
        } content: {
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("#")
                    Text("Host").gridColumnAlignment(.leading)
                    Text("Loss"); Text("Avg"); Text("Best"); Text("Wrst")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(palette.textWeak)
                ForEach(lines, id: \.ttl) { line in
                    switch line {
                    case .hop(let row):
                        GridRow {
                            Text("\(row.ttl)").foregroundStyle(palette.textWeak)
                            host(row, top: top, window: window, shown: shown)
                            Text(row.addr == nil ? "" : percent(row.loss))
                                .foregroundStyle(row.loss > 0 ? palette.loss : palette.textWeak)
                            Text(ms(row.avgMs)); Text(ms(row.bestMs)); Text(ms(row.worstMs))
                        }
                        .foregroundStyle(palette.text)
                    case .silent(let ttls):
                        GridRow {
                            Text("hops \(ttls.lowerBound)–\(ttls.upperBound) · no reply")
                                .foregroundStyle(palette.textWeak)
                                .gridCellColumns(6)
                                .gridCellAnchor(.leading)
                        }
                    }
                }
            }
            .font(.caption)
            .monospacedDigit()
            .onChange(of: rows.map(\.rtts), initial: true) {
                guard let period else { return }
                motion.update(Dictionary(rows.map { ($0.ttl, $0.rtts) }) { a, _ in a },
                              at: Date().timeIntervalSince1970, period: period, window: window)
            }
            .onChange(of: held) {
                guard let period else { return }
                let now = Date().timeIntervalSince1970
                if held { motion.hold(at: now) } else { motion.release(at: now, period: period) }
            }
            Text("\(shown?.when ?? "Each graph: last \(window) rounds"), 0–\(ms(top)) ms")
                .font(.caption2).foregroundStyle(palette.textWeak)
        }
    }

    /// Like mtr: the name when reverse DNS has one, the address beneath it, and its latency graph.
    private func host(_ row: HopRow, top: Double, window: Int, shown: HopReading?) -> some View {
        let name = row.addr.flatMap { names[$0] }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name ?? row.addr ?? "no reply")
                .foregroundStyle(row.addr == nil ? palette.textWeak : palette.text)
                .lineLimit(1).truncationMode(.middle)
            if name != nil, let addr = row.addr {
                Text(addr).font(.caption2).foregroundStyle(palette.textWeak).lineLimit(1).truncationMode(.middle)
            }
            if row.addr != nil {
                HopLatencyGraph(
                    // Before the first update, and while reading, the table's own: a guide marks a sweep where it is.
                    rtts: shown == nil ? motion.rtts[row.ttl] ?? row.rtts : row.rtts,
                    motion: shown == nil && period != nil ? motion : nil, still: held, top: top, window: window,
                    color: row.loss > 0 ? palette.loss : palette.color("color.section.network"),
                    age: shown?.age
                )
                .frame(height: 16 * Platform.textScale)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .readsHops(row, window: window, reading: $reading, shown: shown)
    }
}

/// A Hop's latency over the last sweeps (spec rules/hop-trace.md, "Latency graph"): the same
/// sweep sits at the same x, and the same RTT at the same height, in every row of the table.
struct HopLatencyGraph: View {
    let rtts: [Double?]
    /// Slides the graph as sweeps arrive; nil draws the newest at the edge.
    var motion: HopMotion?
    var still = false
    /// The top of the table's one scale, in ms.
    let top: Double
    /// Sweeps across the full width.
    let window: Int
    let color: Color
    /// The sweep being read, counted back from the newest.
    var age: Int?
    @Environment(\.palette) private var palette

    var body: some View {
        let style = palette.style, weak = palette.textWeak
        let rtts = rtts, motion = motion, window = window, color = color, age = age, scale = Platform.textScale
        // Half a pixel a frame at one sweep a second, on the widest phone.
        EasedScale(top: top) { top in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motion == nil || still)) { @Sendable context in
                let lag = motion?.lag(at: max(context.date.timeIntervalSince1970, motion?.since ?? 0)) ?? 0
                Canvas { @Sendable ctx, size in
                    Self.draw(&ctx, size: size, rtts: rtts, lag: lag, top: top, window: window, color: color, weak: weak,
                              lineWidth: min(style.lineWidth, 1.5) * scale, fill: style.fillOpacity, age: age, scale: scale)
                }
            }
        }
        // The row's average, best and worst say it in numbers.
        .accessibilityHidden(true)
    }

    private nonisolated static func draw(_ ctx: inout GraphicsContext, size: CGSize, rtts: [Double?], lag: Double, top: Double,
                                         window: Int, color: Color, weak: Color, lineWidth width: CGFloat, fill: Double,
                                         age: Int?, scale: CGFloat) {
        ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
        // Half a line in from each edge, so a peak and the newest dot aren't cut.
        let step = (size.width - width) / Double(max(window - 1, 1))
        let point = { (p: (sweep: Int, ms: Double)) in
            CGPoint(
                x: size.width - width / 2 - (Double(rtts.count - 1 - p.sweep) - lag) * step,
                y: size.height - width / 2 - (size.height - width) * min(p.ms / top, 1))
        }
        for run in HopTrace.latencyRuns(rtts) {
            let points = run.map(point)
            guard points.count > 1 else {
                let dot = CGRect(x: points[0].x - width, y: points[0].y - width, width: width * 2, height: width * 2)
                ctx.fill(Path(ellipseIn: dot), with: .color(color))
                continue
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: points[points.count - 1].x, y: size.height))
            area.addLine(to: CGPoint(x: points[0].x, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .color(color.opacity(fill)))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
        }
        if let age, age < rtts.count {
            let sweep = rtts.count - 1 - age
            let x = point((sweep, 0)).x
            var guide = Path()
            guide.move(to: CGPoint(x: x, y: 0))
            guide.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(guide, with: .color(weak), lineWidth: 1 * scale)
            if let ms = rtts[sweep] {
                let at = point((sweep, ms)), r = 3 * scale
                ctx.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)), with: .color(color))
            }
        }
    }
}

/// Draws a graph with its scale's top easing to a new value, where it snapped (ADR 0030).
struct EasedScale<Content: View>: View {
    let top: Double
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Eased(top: top, content: content).animation(reduceMotion ? nil : .smooth(duration: 0.4), value: top)
    }

    private struct Eased: View, Animatable {
        var top: Double
        let content: (Double) -> Content

        nonisolated var animatableData: Double {
            get { top }
            set { top = newValue }
        }

        var body: some View { content(top) }
    }
}

/// The sweep being read across a Hop Trace, counted back from the newest, and the row the
/// pointer is on. Counted back, so it stays under a still pointer as new sweeps arrive.
struct HopReading: Equatable {
    var ttl: Int
    var age: Int

    /// "Latest round", "1 round ago", "12 rounds ago".
    var when: String {
        switch age {
        case 0: "Latest round"
        case 1: "1 round ago"
        default: "\(age) rounds ago"
        }
    }

    /// The sweep under `x` in a graph `width` wide, or nil left of the oldest one.
    static func age(at x: Double, width: Double, sweeps: Int, window: Int) -> Int? {
        guard width > 0, window > 1 else { return nil }
        let age = max(0, Int(((width - x) / width * Double(window - 1)).rounded()))
        return age < sweeps ? age : nil
    }
}

extension View {
    /// Makes a Hop's cell read its table: the pointer over any row picks the sweep every row marks
    /// (spec rules/hop-trace.md, "Latency graph"), and this row's RTT then shows at its top right.
    func readsHops(_ row: HopRow, window: Int, reading: Binding<HopReading?>, shown: HopReading?) -> some View {
        modifier(HopReader(row: row, window: window, reading: reading, shown: shown))
    }
}

private struct HopReader: ViewModifier {
    let row: HopRow
    let window: Int
    @Binding var reading: HopReading?
    let shown: HopReading?
    @State private var width = 0.0
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if let shown, row.addr != nil {
                    // Over a long host name rather than beside it, so nothing moves while reading.
                    Text(row.rtt(at: shown).map { "\(ms($0)) ms" } ?? "—")
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.text)
                        .padding(.leading, 6)
                        .background(palette.card)
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            // Half the gap to the next row, so crossing it doesn't drop the reading.
            .contentShape(Rectangle().inset(by: -4))
            #if os(iOS)
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): read(at: p.x)
                case .ended: end()
                }
            }
            .gesture(SidewaysDrag(changed: read(at:), ended: end))
            #endif
    }

    private func read(at x: Double) {
        reading = HopReading.age(at: x, width: width, sweeps: row.rtts.count, window: window)
            .map { HopReading(ttl: row.ttl, age: $0) }
    }

    /// Only this row's own reading: the next row may have begun its own already.
    private func end() {
        if reading?.ttl == row.ttl { reading = nil }
    }
}

extension HopRow {
    /// The RTT in the sweep being read; nil where the hop timed out or wasn't sent to.
    fileprivate func rtt(at reading: HopReading) -> Double? {
        reading.age < rtts.count ? rtts[rtts.count - 1 - reading.age] : nil
    }
}

#if os(iOS)
/// A drag that begins sideways, leaving a vertical one to the screen's scroll view. A SwiftUI
/// DragGesture can't refuse by direction, and one on a row stops the screen scrolling from there.
private struct SidewaysDrag: UIGestureRecognizerRepresentable {
    let changed: (Double) -> Void
    let ended: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: changed(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
}
#endif

extension EnvironmentValues {
    /// The screen is scrolling: graphs hold still under the finger.
    @Entry var graphsHeld = false
    /// Screenshots only: read this many sweeps back, since CI has no finger.
    @Entry var hopReadingPreview: Int?
}

// MARK: - Networks

/// Every Link the app can see: the one carrying your traffic first, each with its own state.
/// Tapping one charts it; cellular while on Wi-Fi waits for the switch below (ADR 0017).
struct NetworksCard: View {
    let dashboard: Dashboard
    let selected: BlinkengraphsCore.Link
    let compare: Bool
    let select: (BlinkengraphsCore.Link) -> Void
    @AppStorage(Monitor.measureCellularKey) private var measureCellular = false
    @State private var nudge = false
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Networks", accent: palette.color("color.section.network")) {
            EmptyView()
        } content: {
            VStack(spacing: 0) {
                ForEach(Array(dashboard.links.enumerated()), id: \.offset) { i, state in
                    if i > 0 { Divider().overlay(palette.cardEdge) }
                    row(state, isDefault: i == 0)
                }
                if dashboard.unmeasuredCellular {
                    if !dashboard.links.isEmpty { Divider().overlay(palette.cardEdge) }
                    Button { nudge.toggle() } label: {
                        HStack(spacing: 10) {
                            Circle().fill(palette.cardEdge).frame(width: 9, height: 9)
                            Text("Cellular").font(.subheadline.weight(.semibold)).foregroundStyle(palette.textWeak)
                            Spacer()
                            Text("Not measured").font(.caption).foregroundStyle(palette.textWeak)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            #if os(iOS)
            Toggle(isOn: $measureCellular) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Measure cellular while on Wi-Fi").font(.subheadline)
                    Text("Uses your data plan while the app is open.").font(.caption).foregroundStyle(palette.textWeak)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.color("color.section.network").opacity(nudge ? 0.15 : 0)))
            .animation(.smooth, value: nudge)
            .sensoryFeedback(.selection, trigger: measureCellular)
            .task(id: nudge) {
                guard nudge else { return }
                try? await Task.sleep(for: .seconds(1))
                nudge = false
            }
            #endif
        }
    }

    private func row(_ state: Measurements.LinkState, isDefault: Bool) -> some View {
        let lead = state.findings.min { $0.severity < $1.severity }
        let gateway = state.stats.first { $0.key.isGateway }?.value
        let primary = dashboard.primary.flatMap { state.stats[$0.probe] }
        // The worst Probe on the Link, named: it may be one the chart doesn't graph, such as DNS.
        let worst = state.stats.max { $0.value.loss < $1.value.loss }
        let loss = worst?.value.loss ?? 0
        let lossName = loss > 0 ? worst.flatMap { w in dashboard.layout.entries.first { $0.probe == w.key } }.map(\.name) : nil
        let judged = lead.map { ![.paused, .checking].contains($0.domain) } ?? false
        let chosen = !compare && state.link == selected
        return Button { select(state.link) } label: {
            HStack(spacing: 10) {
                Circle().fill(judged ? palette.severity(lead?.severity ?? .ok) : palette.textWeak)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    let name = Text(state.link.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                        .lineLimit(1)
                    // With no network up there is no traffic to carry.
                    if isDefault && state.link.interface != "none" {
                        // Beside a long name, "Cellular · SIM 2", the capsule had no room and shrank to a
                        // smudge; the first row is your traffic with or without it.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                name
                                Text("your traffic").font(.caption2.weight(.medium)).foregroundStyle(palette.textWeak)
                                    .lineLimit(1)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .overlay(Capsule().strokeBorder(palette.cardEdge))
                            }
                            name
                        }
                    } else {
                        name
                    }
                    Text((lead?.headline ?? (state.stats.isEmpty ? "Measuring…" : ""))
                         + (lossName.map { " · loss on \($0)" } ?? ""))
                        .font(.caption).foregroundStyle(palette.textWeak).lineLimit(1)
                }
                // Before the Spacer, which otherwise took half the room and cut the name's row short.
                .layoutPriority(1)
                Spacer(minLength: 6)
                // Closer than the row's spacing, for "Cellular" and "your traffic" to fit beside them.
                HStack(spacing: 4) {
                    figure(gateway?.rttMs, "gateway")
                    figure(primary?.rttMs, "internet")
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(state.stats.isEmpty || state.link.interface == "none" ? "—" : percent(loss)).foregroundStyle(loss > 0 ? palette.loss : palette.text)
                        Text("loss").font(.caption2).foregroundStyle(palette.textWeak)
                    }
                    .font(.caption.monospacedDigit())
                    .frame(width: 40 * Platform.textScale, alignment: .trailing)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(chosen ? palette.cardEdge.opacity(0.6) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(state.link.displayName)\(isDefault ? ", your traffic" : ""): \(lead?.headline ?? "measuring")")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func figure(_ value: Double?, _ caption: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(ms(value)).foregroundStyle(palette.text)
            // A monospaced Theme font broke "internet" across two lines at this width.
            Text(caption).font(.caption2).foregroundStyle(palette.textWeak).lineLimit(1).minimumScaleFactor(0.6)
        }
        .font(.caption.monospacedDigit())
        .frame(width: 48 * Platform.textScale, alignment: .trailing)
    }
}
