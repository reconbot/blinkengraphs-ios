#if os(iOS)
import ActivityKit
import BlinkengraphsCore
import Foundation
import UIKit

/// Keeps the Verdict Live Activity in step with the screen while the app measures (ADR 0024).
/// The Live Activity can't measure; when the app leaves the foreground it stops being updated,
/// and its stale date turns it to "Stale" instead of leaving an old Verdict on the CarPlay screen.
@MainActor
final class LiveVerdict {
    static let shared = LiveVerdict()
    /// Settings → "Show the Verdict on the Lock Screen and CarPlay".
    static let enabledKey = "liveVerdict"
    /// Settings → "Keep the screen on".
    static let screenKey = "keepScreenOn"

    private var activity: Activity<VerdictActivityAttributes>?
    private var last: VerdictActivityAttributes.ContentState?
    /// Content older than this reads as Stale: a few Diagnostics rounds plus the settle after a return.
    private static let staleAfter: TimeInterval = 30
    /// Re-sent this often when nothing changed, to push the stale date on.
    private static let refreshEvery: TimeInterval = 10

    var enabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }

    /// On each refresh of the Dashboard while measuring.
    func show(_ state: VerdictActivityAttributes.ContentState) {
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            FieldTest.shared.liveActivity(enabled ? "refused in iOS Settings" : "off in Settings")
            return end()
        }
        if let last, last.same(as: state), state.at.timeIntervalSince(last.at) < Self.refreshEvery { return }
        last = state
        let content = ActivityContent(state: state, staleDate: state.at.addingTimeInterval(Self.staleAfter))
        if activity == nil {
            // One left from an earlier launch is reused, so a relaunch doesn't stack a second one.
            activity = Activity<VerdictActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
        }
        if let activity {
            // Activity isn't Sendable: look it up again off the main actor rather than send it.
            let id = activity.id
            Task.detached { await Activity<VerdictActivityAttributes>.activities.first { $0.id == id }?.update(content) }
            FieldTest.shared.liveActivity("updating, state \(activity.activityState)")
        } else {
            // Starting needs the foreground; `show` runs only while measuring there.
            do {
                activity = try Activity.request(attributes: VerdictActivityAttributes(), content: content)
                FieldTest.shared.liveActivity("started")
            } catch {
                FieldTest.shared.liveActivity("start failed: \(error)")
            }
        }
    }

    /// The setting turned off, or Live Activities refused in iOS Settings.
    func end() {
        last = nil
        activity = nil
        Task.detached {
            for a in Activity<VerdictActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// While the app is open: never, while charging (on the dash), or always.
    func applyScreen() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let charging = device.batteryState == .charging || device.batteryState == .full
        let mode = ScreenOn(rawValue: UserDefaults.standard.string(forKey: Self.screenKey) ?? "") ?? .whileCharging
        UIApplication.shared.isIdleTimerDisabled = switch mode {
        case .never: false
        case .whileCharging: charging
        case .always: true
        }
        FieldTest.shared.screen(idleTimerOff: UIApplication.shared.isIdleTimerDisabled, battery: device.batteryState)
    }

    enum ScreenOn: String, CaseIterable {
        case never, whileCharging, always

        var label: String {
            switch self {
            case .never: "Never"
            case .whileCharging: "While charging"
            case .always: "Always"
            }
        }
    }
}

extension VerdictActivityAttributes.ContentState {
    /// What the Verdict banner shows, in the Dark Theme's colors.
    @MainActor
    init(_ dashboard: Dashboard, darkTheme: Theme) {
        let lead = dashboard.findings.min { $0.severity < $1.severity }
        let off = dashboard.diagnosticsOff
        let link = dashboard.path.satisfied ? dashboard.path.link.displayName : nil
        let domain = lead.map { $0.domain == .clear ? "Verdict" : $0.domain.name } ?? "Verdict"
        let severity = lead?.severity ?? .ok
        let color = darkTheme.colors(.dark).color(off ? "color.surface.text-weak" : "color.severity.\(severity.rawValue.lowercased())")
        self.init(severity: off ? "off" : severity.rawValue.lowercased(),
                  title: [link, domain].compactMap { $0 }.joined(separator: " · "),
                  headline: off ? "Diagnostics off" : lead?.headline ?? "Measuring…",
                  more: off ? 0 : max(0, dashboard.findings.count - 1),
                  red: color?.r ?? 1, green: color?.g ?? 1, blue: color?.b ?? 1, at: Date())
    }

    /// Equal but for the time.
    func same(as other: Self) -> Bool {
        var a = self
        a.at = other.at
        return a == other
    }
}
#endif
