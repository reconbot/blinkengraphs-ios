#if os(iOS)
import Foundation

/// Whether the app ended while it was on screen. MetricKit hands over crash logs, but only counts the times iOS ends an
/// app for its memory (https://developer.apple.com/forums/thread/812269), so for those this note is all a report has.
@MainActor
struct LastRun {
    static let shared = LastRun(defaults: .standard, version: CrashReports.build)

    let defaults: UserDefaults
    let version: String

    private static let onScreen = "lastRunOnScreen", ended = "lastRunEnded"

    /// Call once, at launch. The note stays until the app is updated.
    func launched(now: Date = .now) {
        if let ended = defaults.string(forKey: Self.ended), !ended.hasPrefix("\(version),") { defaults.removeObject(forKey: Self.ended) }
        guard let run = defaults.string(forKey: Self.onScreen) else { return }
        defaults.removeObject(forKey: Self.onScreen)
        // An update ends the old version on screen too, and nothing is wrong then.
        guard run.hasPrefix("\(version),") else { return }
        defaults.set("\(run), opened again \(now.formatted(.iso8601))", forKey: Self.ended)
    }

    /// Only while active: the app switcher makes the app inactive, and swiping it away from there is no fault.
    func isActive(_ active: Bool, now: Date = .now) {
        if active {
            defaults.set("\(version), on screen since \(now.formatted(.iso8601))", forKey: Self.onScreen)
        } else {
            defaults.removeObject(forKey: Self.onScreen)
        }
    }

    /// For the report's header.
    var note: String? {
        defaults.string(forKey: Self.ended).map { "ended while on screen (a crash, or stopped by iOS, as for memory): \($0)" }
    }
}
#endif
