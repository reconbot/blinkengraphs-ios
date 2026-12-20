#if os(iOS)
import ActivityKit
import Foundation

/// The Verdict as a Live Activity, which iOS 26 also draws on the CarPlay Dashboard (ADR 0024).
/// Compiled into the app and the widget extension; the extension doesn't link the kit, so the
/// state carries text and a color, not Findings.
struct VerdictActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// `ok`, `warn`, `crit`, or `off` with Diagnostics off.
        var severity: String
        /// "Wi-Fi · ISP": the Link the Verdict speaks for, and the lead Finding's domain.
        var title: String
        var headline: String
        /// Findings shown besides the lead one.
        var more: Int
        /// The Dark Theme's severity color, as sRGB 0–1. CarPlay draws Live Activities dark.
        var red: Double
        var green: Double
        var blue: Double
        var at: Date
    }
}
#endif
