import Foundation

/// How the Latency chart moves with the clock (ADR 0029).
enum ChartMotion {
    /// The line's end stays this far behind the clock. A 1 s bucket's value can take about this
    /// long to reach the screen: up to 1 s into the bucket for the Round, 1 s to the next Round,
    /// and 1 s to the next refresh. By then the next point is known, so the line extends without
    /// a jump.
    static let hold = 3.0

    /// Seconds between frames: half a pixel of movement each, at most 60 a second. Steps of more
    /// than a pixel read as stutter.
    static func frameInterval(span: Double, pixels: Double) -> Double {
        pixels > 0 ? max(1.0 / 60, span / (pixels * 2)) : 1.0 / 30
    }

    /// Whether the line's end at `head` can still move: it leans on the next point, or on the run's
    /// last one, which is provisional for `settles` seconds from its bucket's start (spec
    /// rules/history.md, "Provisional"). Judged by the clock, not by the points' own flags: those
    /// are up to a refresh old, and the mark would blink every second.
    static func canChange(_ run: [(t: Double, v: Double)], at head: Double, clock: Double, settles: Double) -> Bool {
        guard let leansOn = run.first(where: { $0.t > head }) ?? run.last else { return false }
        return clock.rounded(.down) < leansOn.t + settles
    }

    /// `run` up to `head`, ending on the line between the points either side of it.
    static func cut(_ run: [(t: Double, v: Double)], at head: Double) -> [(t: Double, v: Double)] {
        guard let next = run.firstIndex(where: { $0.t > head }) else { return run }
        guard next > 0 else { return [] }
        let a = run[next - 1], b = run[next]
        guard head > a.t else { return Array(run[..<next]) }
        return run[..<next] + [(head, a.v + (b.v - a.v) * (head - a.t) / (b.t - a.t))]
    }
}
