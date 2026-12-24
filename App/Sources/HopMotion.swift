import Foundation

/// Slides a Hop Trace's graphs as sweeps arrive (ADR 0031). A hop table has no times, only its
/// last sweeps in order, so this finds how many are new, starts the graphs that far back, and
/// lets them catch up at the pace sweeps come in. Every row shares it, so they stay lined up.
struct HopMotion: Sendable {
    /// Time to catch up, in sweeps. The graphs then trail by one to two sweeps, so a refresh that
    /// brings no sweep, or a slow one, doesn't stop them.
    static let lead = 2.0
    /// Sweeps kept past the graph's left edge, for the line to run off it while the graph trails.
    static let spare = 4

    /// Each row's RTTs by TTL, oldest first, `spare` more than the table has.
    private(set) var rtts: [Int: [Double?]] = [:]
    /// The table's own, from the last update.
    private var latest: [Int: [Double?]] = [:]
    /// How far back the graphs were, in sweeps, at `since`.
    private var behind = 0.0
    private(set) var since = 0.0
    /// Sweeps a second while catching up; 0 holds the graphs still.
    private var speed = 0.0

    /// Sweeps the graphs trail the newest one by, at `t`.
    func lag(at t: Double) -> Double { max(0, behind - max(0, t - since) * speed) }

    /// Takes the table at `t`; `period` is the seconds between sweeps.
    mutating func update(_ new: [Int: [Double?]], at t: Double, period: Double, window: Int) {
        guard new != latest else { return }
        defer { latest = new }
        guard let added = Self.added(from: latest, to: new) else {
            // Another trace, or too long since the last one to join up.
            rtts = new
            behind = 0
            return
        }
        let length = rtts.values.first?.count ?? 0
        let before = rtts
        rtts = [:]
        for (ttl, row) in new {
            let old = before[ttl] ?? Array(repeating: nil, count: length)
            rtts[ttl] = Array((old + row.suffix(added)).suffix(window + Self.spare))
        }
        behind = min(lag(at: t) + Double(added), Double(Self.spare) - 1)
        since = t
        speed = behind / (Self.lead * max(period, 0.1))
    }

    /// Stops the graphs where they are, under a scrolling finger.
    mutating func hold(at t: Double) {
        behind = lag(at: t)
        since = t
        speed = 0
    }

    /// Sets them moving again.
    mutating func release(at t: Double, period: Double) {
        since = t
        speed = behind / (Self.lead * max(period, 0.1))
    }

    /// How many sweeps `new` has after the ones in `old`; nil when they don't join up.
    static func added(from old: [Int: [Double?]], to new: [Int: [Double?]]) -> Int? {
        let shared = old.keys.filter { new[$0] != nil }
        guard let first = shared.first, let was = old[first]?.count, let now = new[first]?.count else { return nil }
        return (max(0, now - was)...max(0, now - was) + spare).first { k in
            let dropped = was + k - now
            return k <= now && dropped <= was && shared.allSatisfy { ttl in
                old[ttl]!.dropFirst(dropped).elementsEqual(new[ttl]!.dropLast(k))
            }
        }
    }
}
