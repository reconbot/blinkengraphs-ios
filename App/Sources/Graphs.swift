import BlinkengraphsCore
import SwiftUI
import Target

/// One Probe's line (spec rules/history.md, "Drawing").
struct Series: Identifiable {
    var probe: Probe
    var color: Color
    var label: String
    /// One per bucket with results or Paused, oldest first; a point's time is its bucket's start.
    var points: [GraphPoint]
    /// The graphs' right edge, which moves every refresh; buckets don't.
    var now: Double
    var span: Double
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

    /// The target's checks (ProbeLayout), over the last 15 minutes.
    static func all(_ d: Dashboard, palette: Palette) -> [Series] {
        d.layout.graphed.compactMap { line(d, $0.probe, color: palette.series($0.slot), label: $0.name, range: .fifteenMinutes) }
    }

    /// One Probe's line on the Link it is measured on; nil until something has answered.
    private static func line(_ d: Dashboard, _ probe: Probe, color: Color, label: String, range: GraphRange) -> Series? {
        let link = probe.via.flatMap { d.adapters[$0] } ?? d.path.link
        guard let history = d.history, let span = range.span else { return nil }
        let points = Graph.points(range, now: Int(d.now.rounded(.down)), source: history.source(HistoryKey(link: link, probe: probe)),
                                  aggregate: .p95)
        guard points.contains(where: { $0.value != nil }) else { return nil }
        return Series(probe: probe, color: color, label: label, points: points, now: d.now, span: Double(span))
    }

    #if os(tvOS)
    /// Two lines tell where the trouble is: the way to the router, and all the way to the target.
    static func nearAndFar(_ d: Dashboard, seconds: Double, palette: Palette) -> [Series] {
        let router = d.layout.entries.first { $0.role == .gateway }?.probe
        let far = d.reading?.lead?.item.probe
        return [router.map { ($0, "Router", 1) }, far == router ? nil : far.map { ($0, d.plan?.target.name ?? "", 0) }]
            .compactMap { $0 }
            .compactMap { probe, label, slot in
                line(d, probe, color: palette.series(slot), label: label, range: .fifteenMinutes)?.last(seconds)
            }
    }
    #endif

    /// `probe`'s last minute, for a small graph.
    static func lastMinute(_ d: Dashboard, of probe: Probe, color: Color) -> Series? {
        line(d, probe, color: color, label: probe.url, range: .oneMinute)
    }

    /// The newest `seconds` of it.
    func last(_ seconds: Double) -> Series {
        var out = self
        out.span = seconds
        // One bucket more, so the line runs off the left edge.
        out.points = points.filter { x($0) > -seconds - Double($0.width) }
        return out
    }

    /// When the default-route Link changed, and to what. The name tells a data-SIM switch from a
    /// switch to Wi-Fi.
    static func routeChanges(_ d: Dashboard) -> [RouteMarker] {
        (d.history?.routes ?? []).dropFirst().map { RouteMarker(at: Double($0.at), to: $0.link?.markerName ?? "Offline") }
    }
}

/// A dashed line where the default-route Link changed, labelled with what it changed to.
struct RouteMarker: Sendable {
    var at: Double
    var to: String
}

// MARK: - Latency

/// The gping-style chart, drawn with Canvas. A TimelineView moves the right edge with the clock,
/// so every point scrolls at one speed, frame by frame, however often data arrives. Swift Charts
/// animated mark by mark instead: points changed identity as gaps scrolled off and flew in and
/// out, and each 1 s animation stalled when a refresh took longer.
struct LatencyChart: View {
    let series: [Series]
    /// When the data was taken.
    let now: Double
    /// Seconds of it there are.
    let span: Double
    /// Scroll with the clock; off for fixed demo data.
    let animate: Bool
    /// Where the default-route Link changed (spec rules/history.md, "Graph ranges").
    var markers: [RouteMarker] = []
    /// Seconds that fit the width, the rest a scroll back; nil fits all of `span`.
    var shown: Double?
    @Environment(\.palette) private var palette
    @Environment(\.tube) private var tube

    var body: some View {
        // The area under a line is filled only when it is the one line shown: several fills hide each other.
        let frame = ChartFrame(lines: lines, paused: paused, loss: worstLoss, markers: markers, yMax: yMax, span: shown ?? span,
                               grid: palette.cardEdge, weak: palette.textWeak, lossColor: palette.loss,
                               lineWidth: palette.lineWidth, dash: palette.dash("latency"), glow: palette.glow, fade: tube?.fade ?? 0,
                               fill: series.count == 1 ? palette.style.fillOpacity : 0)
        Group {
            if shown == nil { MovingChart(frame: frame, now: now, animate: animate) } else {
                ScrolledChart(frame: frame, now: now, span: span, animate: animate)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(span <= 60 ? "Latency over the last minute" : "Latency over the last \(Int(span / 60)) minutes")
    }

    private var lines: [ChartLine] { series.map(ChartLine.init) }

    /// From the first result on: a Pause before it broke no line here. Pauses are the app's, so a
    /// new target would otherwise show those from before it was picked.
    private var paused: [(start: Double, width: Double)] {
        let first = series.compactMap { $0.points.first { $0.state != .paused }?.at }.min() ?? .max
        return Set(series.flatMap { $0.points.filter { $0.state == .paused && $0.at > first }.map { [$0.at, $0.width] } })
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
/// A chart as wide as the screen, drawn as far back as an empty strip over it is scrolled. Drawing
/// the strip itself would take a picture 15 screens wide, more than a GPU texture holds on an iPad.
private struct ScrolledChart: View {
    let frame: ChartFrame
    let now: Double
    /// Seconds to scroll through; `frame` shows its own.
    let span: Double
    let animate: Bool
    @State private var back = 0.0
    @Environment(\.chartAnchorPreview) private var preview

    var body: some View {
        var frame = frame
        frame.back = back
        let shown = frame.span
        // The strip lies over the chart, so nothing in it can change the chart's size.
        return MovingChart(frame: frame, now: now, animate: animate).overlay {
            HStack(spacing: 0) {
                // As wide as the scale draws its labels (`ChartFrame.draw`), so the lines keep up with the finger.
                Text(ChartFrame.label(frame.yMax)).font(.caption2).padding(.horizontal, 3).hidden()
                    .frame(minWidth: ChartFrame.minLeading)
                ScrollView(.horizontal) {
                    // Only the width: a horizontal ScrollView is no container for heights, so a relative
                    // height was the page's.
                    Color.clear.contentShape(Rectangle())
                        .containerRelativeFrame(.horizontal) { width, _ in width * span / shown }
                        .frame(maxHeight: .infinity)
                }
                .defaultScrollAnchor(preview ?? .trailing)
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Double.self) { g in
                    g.containerSize.width > 0 ? (g.contentSize.width - g.containerSize.width - g.contentOffset.x) / g.containerSize.width : 0
                } action: { _, screens in
                    back = screens * shown
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// Screenshots only: where the Latency chart is scrolled to.
    @Entry var chartAnchorPreview: UnitPoint?
}

private struct MovingChart: View {
    let frame: ChartFrame
    /// When the data was taken.
    let now: Double
    let animate: Bool
    @State private var width = 0.0
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScaledChart(frame: frame, now: now, animate: animate,
                    interval: ChartMotion.frameInterval(span: frame.span, pixels: width * displayScale),
                    yMax: frame.yMax)
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: frame.yMax)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}

/// The part SwiftUI interpolates: the scale's top.
private struct ScaledChart: View, Animatable {
    let frame: ChartFrame
    let now: Double
    let animate: Bool
    let interval: Double
    var yMax: Double

    nonisolated var animatableData: Double {
        get { yMax }
        set { yMax = newValue }
    }

    var body: some View {
        let frame = frame, now = now, animate = animate, top = yMax
        // SwiftUI may run this TimelineView and its Canvas on its async-render thread rather than the
        // main actor, so both closures are @Sendable and read only values; main-actor closures trap there.
        TimelineView(.animation(minimumInterval: interval, paused: !animate)) { @Sendable context in
            // Live data is stamped with the clock, so it never runs ahead of the edge.
            let edge = animate ? max(context.date.timeIntervalSince1970, now) : now
            Canvas { @Sendable ctx, size in frame.draw(&ctx, size: size, edge: edge, yMax: top) }
        }
    }
}

/// One Probe's line, as a ChartFrame draws it.
private struct ChartLine: Sendable {
    var color: Color
    var runs: [[(t: Double, v: Double)]]

    init(_ s: Series) {
        color = s.color
        runs = s.runs(provisional: true)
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
    var grid: Color
    var weak: Color
    var lossColor: Color
    /// The Theme's Style (spec tokens/README.md, "Style").
    var lineWidth: CGFloat
    var dash: [CGFloat]
    var glow = 0.0
    /// How much of a line's light is gone by the left edge: on a tube, older marks have faded.
    var fade = 0.0
    var fill: Double
    /// How many seconds before the clock its right edge is.
    var back = 0.0
    var part = Part.all

    enum Part {
        case all
        /// A small graph: no scale or ages, and a fill that fades out at the floor.
        case small
    }

    static let bottom = 18 * Platform.textScale
    static let minLeading = 30 * Platform.textScale

    static func label(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }

    /// Adjacent Paused buckets as one band, so a Pause is one mark.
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

    /// `edge` is the clock; `yMax` the frame's own, or on the way there from the one before.
    func draw(_ ctx: inout GraphicsContext, size: CGSize, edge: Double, yMax: Double) {
        let axes = part != .small
        let levels = axes ? gridLevels(ctx) : []
        // As wide as the widest label: "1,500" was cut off at a fixed width.
        let leading = axes ? max(Self.minLeading, 6 + (levels.map { $0.label.measure(in: size).width }.max() ?? 0)) : 0
        // Half a label over the plot, or the scale's top one is cut in half.
        let above = max(4, (levels.first?.label.measure(in: size).height ?? 0) / 2)
        let plot = axes
            ? CGRect(x: leading, y: above, width: max(1, size.width - leading), height: max(1, size.height - Self.bottom - above))
            : CGRect(origin: .zero, size: size).insetBy(dx: 0, dy: lineWidth)
        drawLevels(&ctx, plot, levels: levels, yMax: yMax)
        if axes { drawAges(&ctx, plot) }
        var clipped = ctx
        clipped.clip(to: Path(axes ? plot : CGRect(origin: .zero, size: size)))
        let x = { (t: Double) in plot.maxX - CGFloat((edge - back - t) / span) * plot.width }
        let y = { (v: Double) in plot.maxY - CGFloat(min(v, yMax) / yMax) * plot.height }
        // Paused: not measuring, never loss. One background for the whole chart, and only a hairline on
        // the floor where a Pause was: bands read as damage after switching apps (ADR 0014).
        for (start, width) in Self.merged(paused) {
            let mark = CGRect(x: x(start), y: plot.maxY - 2, width: max(2, x(start + width) - x(start)), height: 2)
            clipped.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(weak.opacity(0.45)))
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
            // The end can still change, and isn't marked (ADR 0014).
            let runs = line.runs.map { ChartMotion.cut($0, at: edge - ChartMotion.hold) }.filter { !$0.isEmpty }
            for run in runs {
                if run.count == 1, let p = run.first {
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
                let ink = fade > 0 ? GraphicsContext.Shading.linearGradient(
                    // The middle stop sags the ramp: evenly spread, the fade barely shows.
                    Gradient(stops: [.init(color: line.color.opacity(1 - fade), location: 0),
                                     .init(color: line.color.opacity(1 - 0.72 * fade), location: 0.5),
                                     .init(color: line.color, location: 1)]),
                    startPoint: CGPoint(x: plot.minX, y: 0), endPoint: CGPoint(x: plot.maxX, y: 0)) : .color(line.color)
                if fill > 0, let first = run.first, let last = run.last {
                    var area = path
                    area.addLine(to: CGPoint(x: x(last.t), y: plot.maxY))
                    area.addLine(to: CGPoint(x: x(first.t), y: plot.maxY))
                    area.closeSubpath()
                    clipped.fill(area, with: axes ? .color(line.color.opacity(fill)) : .linearGradient(
                        Gradient(colors: [line.color.opacity(fill), line.color.opacity(0)]),
                        startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
                }
                clipped.glowing(glow) { $0.stroke(path, with: ink, style: stroke) }
            }
        }
    }

    /// The horizontal gridlines' values, with their labels.
    private func gridLevels(_ ctx: GraphicsContext) -> [(value: Double, label: GraphicsContext.ResolvedText)] {
        // A step of 2.5 makes 2.5 and 7.5, which `Int` would label 2 and 7.
        stride(from: 0, through: yMax + 0.001, by: GraphScale.niceCeiling(yMax / 4)).map { v in
            (v, ctx.resolve(Text(Self.label(v)).font(.caption2).foregroundStyle(weak)))
        }
    }

    private func drawLevels(_ ctx: inout GraphicsContext, _ plot: CGRect,
                            levels: [(value: Double, label: GraphicsContext.ResolvedText)], yMax: Double) {
        let shading = GraphicsContext.Shading.color(grid)
        for (v, label) in levels where v <= yMax * 1.001 {
            let y = plot.maxY - CGFloat(v / yMax) * plot.height
            ctx.stroke(Path { $0.move(to: CGPoint(x: plot.minX, y: y)); $0.addLine(to: CGPoint(x: plot.maxX, y: y)) },
                       with: shading, lineWidth: 0.5)
            ctx.draw(label, at: CGPoint(x: plot.minX - 4, y: y), anchor: .trailing)
        }
    }

    private var step: Double { span <= 60 ? 20 : span <= 300 ? 60 : 300 }

    /// Fixed gridlines: ages are measured back from the clock, so they hold still as data scrolls.
    private func drawAges(_ ctx: inout GraphicsContext, _ plot: CGRect) {
        let shading = GraphicsContext.Shading.color(grid)
        var age = max(0, (back / step).rounded(.up) * step)
        while age <= back + span + 0.001 {
            let x = plot.maxX - CGFloat((age - back) / span) * plot.width
            ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: plot.minY)); $0.addLine(to: CGPoint(x: x, y: plot.maxY)) },
                       with: shading, style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
            let label = ctx.resolve(Text(Self.age(age)).font(.caption2).foregroundStyle(weak))
            // Under its line, but whole at either edge.
            let half = label.measure(in: plot.size).width / 2
            ctx.draw(label, at: CGPoint(x: min(max(x, plot.minX + half), plot.maxX - half), y: plot.maxY + 3), anchor: .top)
            age += step
        }
    }

    private static func age(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return switch s {
        case 0: "now"
        case ..<60: "-\(s)s"
        case _ where s % 60 == 0: "-\(s / 60)m"
        default: "-\(s / 60):\(s % 60 < 10 ? "0" : "")\(s % 60)"
        }
    }
}

struct Sparkline: View {
    let series: Series
    let animate: Bool
    @Environment(\.palette) private var palette
    @Environment(\.tube) private var tube

    var body: some View {
        let line = ChartLine(series)
        let highest = line.runs.joined().map { $0.v }.max() ?? 1
        MovingChart(frame: ChartFrame(lines: [line], yMax: GraphScale.niceCeiling(max(highest, 1) * 1.1), span: series.span,
                                      grid: palette.cardEdge, weak: palette.textWeak, lossColor: palette.loss,
                                      lineWidth: palette.style.lineWidth, dash: palette.dash("latency"), glow: palette.glow, fade: tube?.fade ?? 0,
                                      // The Theme's fill, fading to nothing at the floor; 0 draws none.
                                      fill: min(1, palette.style.fillOpacity * 2), part: .small),
                    now: series.now, animate: animate)
            .accessibilityHidden(true)
    }
}

// MARK: - Hop Trace

struct HopTraceCard: View {
    /// The trace Probe's label.
    let title: String
    let rows: [HopRow]
    let names: [String: String]
    /// The adapter the trace is set to, while it isn't connected.
    var missing: String?
    /// Seconds between sweeps, for the graphs to slide at; nil holds them at the newest (fixed demo data).
    var period: Double?
    @State private var reading: HopReading?
    @State private var motion = HopMotion()
    @Environment(\.hopReadingPreview) private var preview
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        // Runs of silent hops fold into one line (spec rules/hop-trace.md, "Silent hops").
        let lines = HopTrace.foldingSilentHops(rows)
        let top = HopTrace.latencyTop(rows)
        let window = SpecResources.defaults.hopTrace.hopWindow
        let shown = reading ?? preview.map { HopReading(ttl: 0, age: $0) }
        Card(title: "Hop Trace", accent: palette.color("color.section.network")) {
            Text(title).font(.caption).foregroundStyle(palette.textWeak).oneLine().truncationMode(.middle).glowingToFit()
        } content: {
            if let missing {
                Text("\(missing) isn't connected.").font(.footnote).foregroundStyle(palette.textWeak)
            } else {
                Group {
                    if size.isAccessibilitySize {
                        list(lines, top: top, window: window, shown: shown)
                    } else {
                        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                            GridRow {
                                Text("#")
                                Text("Host").gridColumnAlignment(.leading)
                                Text("Loss"); Text("Avg"); Text("Best"); Text("Wrst")
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.textWeak)
                            .accessibilityHidden(true)
                            ForEach(lines, id: \.ttl) { line in
                                switch line {
                                case .hop(let row):
                                    GridRow {
                                        Text("\(row.ttl)").foregroundStyle(palette.textWeak).accessibilityHidden(true)
                                        host(row, top: top, window: window, shown: shown)
                                        Group {
                                            Text(row.addr == nil ? "" : percent(row.loss))
                                                .foregroundStyle(row.loss > 0 ? palette.loss : palette.textWeak)
                                            Text(ms(row.avgMs)); Text(ms(row.bestMs)); Text(ms(row.worstMs))
                                        }
                                        // Read with the host: alone, each is a number without its column's name.
                                        .accessibilityHidden(true)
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
                    }
                }
                .font(.caption)
                .monospacedDigit()
                .onChange(of: rows.map(\.rtts), initial: true) {
                    guard let period else { return }
                    motion.update(Dictionary(rows.map { ($0.ttl, $0.rtts) }) { a, _ in a },
                                  at: Date().timeIntervalSince1970, period: period, window: window)
                }
                Text("\(shown?.when ?? "Each graph: last \(window) rounds"), 0–\(ms(top)) ms")
                    .font(.caption2).foregroundStyle(palette.textWeak)
            }
        }
    }

    /// At the accessibility text sizes, where six columns leave none of them room.
    private func list(_ lines: [HopTrace.Line], top: Double, window: Int, shown: HopReading?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(lines, id: \.ttl) { line in
                switch line {
                case .hop(let row):
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hop \(row.ttl)").foregroundStyle(palette.textWeak).accessibilityHidden(true)
                        host(row, top: top, window: window, shown: shown)
                        if row.addr != nil {
                            Text("\(percent(row.loss)) loss").foregroundStyle(row.loss > 0 ? palette.loss : palette.textWeak).accessibilityHidden(true)
                            Text("\(ms(row.avgMs)) avg, \(ms(row.bestMs)) best, \(ms(row.worstMs)) worst").foregroundStyle(palette.text).accessibilityHidden(true)
                        }
                    }
                case .silent(let ttls):
                    Text("hops \(ttls.lowerBound)–\(ttls.upperBound) · no reply").foregroundStyle(palette.textWeak)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Like mtr: the name when reverse DNS has one, the address beneath it, and its latency graph.
    private func host(_ row: HopRow, top: Double, window: Int, shown: HopReading?) -> some View {
        let name = row.addr.flatMap { names[$0] }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name ?? row.addr ?? "no reply")
                .foregroundStyle(row.addr == nil ? palette.textWeak : palette.text)
                .oneLine().truncationMode(.middle).glowingToFit()
            if name != nil, let addr = row.addr {
                Text(addr).font(.caption2).foregroundStyle(palette.textWeak).oneLine().truncationMode(.middle).glowingToFit()
            }
            if row.addr != nil {
                HopLatencyGraph(
                    // Before the first update, and while reading, the table's own: a guide marks a sweep where it is.
                    rtts: shown == nil ? motion.rtts[row.ttl] ?? row.rtts : row.rtts,
                    motion: shown == nil && period != nil ? motion : nil, top: top, window: window,
                    color: row.loss > 0 ? palette.loss : palette.color("color.section.network"),
                    age: shown?.age
                )
                .frame(height: 16 * Platform.textScale)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .readsHops(row, window: window, reading: $reading, shown: shown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(row, name: name))
    }

    private func spoken(_ row: HopRow, name: String?) -> String {
        guard let addr = row.addr else { return "Hop \(row.ttl), no reply" }
        let times = [("average", row.avgMs), ("best", row.bestMs), ("worst", row.worstMs)].compactMap { word, v in v.map { "\(word) \(ms($0)) ms" } }
        return (["Hop \(row.ttl)"] + [name, addr].compactMap { $0 } + ["\(percent(row.loss)) loss"] + times).joined(separator: ", ")
    }
}

/// A Hop's latency over the last sweeps (spec rules/hop-trace.md, "Latency graph"): the same
/// sweep sits at the same x, and the same RTT at the same height, in every row of the table.
struct HopLatencyGraph: View {
    let rtts: [Double?]
    /// Slides the graph as sweeps arrive; nil draws the newest at the edge.
    var motion: HopMotion?
    /// The top of the table's one scale, in ms.
    let top: Double
    /// Sweeps across the full width.
    let window: Int
    let color: Color
    /// The sweep being read, counted back from the newest.
    var age: Int?
    /// Shades under the line, by the Theme.
    var filled = true
    @Environment(\.palette) private var palette

    var body: some View {
        let style = palette.style, weak = palette.textWeak, glow = palette.glow
        let rtts = rtts, motion = motion, window = window, color = color, age = age, filled = filled, scale = Platform.textScale
        // Half a pixel a frame at one sweep a second, on the widest phone.
        EasedScale(top: top) { top in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motion == nil)) { @Sendable context in
                let lag = motion?.lag(at: max(context.date.timeIntervalSince1970, motion?.since ?? 0)) ?? 0
                Canvas { @Sendable ctx, size in
                    Self.draw(&ctx, size: size, rtts: rtts, lag: lag, top: top, window: window, color: color, weak: weak,
                              lineWidth: min(style.lineWidth, 1.5) * scale, fill: filled ? style.fillOpacity : 0, glow: glow, age: age, scale: scale)
                }
            }
        }
        // The row's average, best and worst say it in numbers.
        .accessibilityHidden(true)
    }

    private nonisolated static func draw(_ ctx: inout GraphicsContext, size: CGSize, rtts: [Double?], lag: Double, top: Double,
                                         window: Int, color: Color, weak: Color, lineWidth width: CGFloat, fill: Double, glow: Double,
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
            if fill > 0 { ctx.fill(area, with: .color(color.opacity(fill))) }
            ctx.glowing(glow) {
                $0.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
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
                    Text(shown.rtt(in: row).map { "\(ms($0)) ms" } ?? "—")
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
        reading = HopReading(row, at: x, width: width, window: window)
    }

    /// Only this row's own reading: the next row may have begun its own already.
    private func end() {
        if reading?.ttl == row.ttl { reading = nil }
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
    /// Screenshots only: read this many sweeps back, since CI has no finger.
    @Entry var hopReadingPreview: Int?
}
