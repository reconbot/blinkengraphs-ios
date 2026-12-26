import AppIntents
import BlinkengraphsCore
import Foundation
import Target
import UIKit

/// "Check the network with blinkengraphs": Siri says the Verdict without opening the app (ADR 0024).
/// Never opening the app matters under CarPlay, where an intent that continues in the app is
/// refused while driving (docs/research/carplay.md).
struct CheckNetworkIntent: AppIntent {
    static let title: LocalizedStringResource = "Check the network"
    static let description = IntentDescription("Says the Verdict: where the network is failing, or All clear.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let verdict = await NetworkCheck.run()
        return .result(value: verdict, dialog: "\(verdict)")
    }
}

struct BlinkengraphsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckNetworkIntent(),
                    phrases: ["Check the network with \(.applicationName)",
                              "Check my internet with \(.applicationName)",
                              "Ask \(.applicationName) what's wrong with the network",
                              "\(.applicationName) verdict"],
                    shortTitle: "Check the network",
                    systemImageName: "network")
    }
}

@MainActor
enum NetworkCheck {
    /// Long enough from cold for a fault to show: the settle after a resume, one Diagnostics Round,
    /// and the Verdict's `sustain_s` (spec rules/verdict.md, "Settling"). Siri waits roughly 10 s;
    /// Apple publishes no number (docs/research/carplay.md).
    static var needed: Double {
        let d = SpecResources.defaults
        return Monitor.shared.settle + Double(d.diagnostics.intervalMs) / 1000 + d.verdict.sustainS
    }

    /// Reads the Verdict now if the app has measured long enough, else measures until it has.
    static func run() async -> String {
        let monitor = Monitor.shared
        let began = ContinuousClock.now
        let phase = UIApplication.shared.applicationState == .active ? "foreground" : "background"
        let startedHere = !monitor.isRunning
        if startedHere { monitor.start() }
        let wait = needed - monitor.measuredFor
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        let said = speech(monitor.dashboard)
        // Launched in the background for this: stop, as leaving the app would.
        if startedHere && UIApplication.shared.applicationState != .active { monitor.stop() }
        let took = ContinuousClock.now - began
        FieldTest.shared.siri(seconds: Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18,
                              measuringBefore: !startedHere, phase: phase, said: said)
        return said
    }

    static func speech(_ d: Dashboard) -> String {
        if d.diagnosticsOff { return "Diagnostics are off in blinkengraphs, so there's no Verdict." }
        let sorted = d.findings.sorted { $0.severity < $1.severity }
        guard let lead = sorted.first else { return "Still measuring. Try again in a few seconds." }
        #if os(iOS)
        if d.targetShown == .waiting { return "\(d.verdictTitle). \(d.verdictNote)" }
        #endif
        let link = d.path.satisfied ? d.path.link.displayName : nil
        #if os(iOS)
        let say = PlainVerdict.headline
        #else
        let say = { (f: Finding) in d.layout.plain(f.headline) }
        #endif
        switch lead.domain {
        case .clear: return link.map { "All clear on \($0)." } ?? "All clear."
        case .paused, .checking: return "Still measuring. Try again in a few seconds."
        default:
            let head = [link, lead.domain.name].compactMap { $0 }.joined(separator: ", ")
            let rest = sorted.dropFirst().map { say($0) }
            return "\(head): \(say(lead))." + (rest.isEmpty ? "" : " Also: " + rest.joined(separator: ". ") + ".")
        }
    }
}
