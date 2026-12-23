import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI
import UIKit

/// `-capture YES`: one launch renders every screenshot the CI publishes and writes them to
/// Documents/shots, then Documents/shots/done. Relaunching per shot and `simctl io screenshot`
/// cost 5–25 s a shot on a hosted runner (docs/research/fast-simulator-screenshots.md); drawing
/// the window in-process takes well under one. The status bar isn't part of the app's window, so
/// it's not in these images.
@MainActor @Observable
final class ScreenshotRun {
    enum Screen {
        case dashboard, settings, probes
        /// A Diagnostics member's editor.
        case member(Role)
        /// A new Probe, with this text typed.
        case newProbe(String)
        /// Apple TV: Settings as the person sees it, presented over the dashboard. Drawn as a root
        /// view, Settings looked right while the real presentation was a cramped floating card.
        case settingsPresented
        /// Apple TV: a Theme list, pushed in presented Settings.
        case themeList(Theme.ColorSet)
    }

    struct Shot {
        var name: String
        var demo: Demo
        var dark: Bool
        var bottom: Bool
        var range: GraphRange
        var screen = Screen.dashboard
        /// The Theme drawn, as both the Light and the Dark Theme; nil is blinkengraphs.
        var theme: String?
        /// The Verdict's flow chart is open.
        var chart: VerdictChartPreview?
        /// The Hop Traces read this many sweeps back.
        var hopsRead: Int?
    }

    static var requested: Bool { UserDefaults.standard.bool(forKey: "capture") }

    /// The order and names the workflow's index expects: scenarios in dark then light, top then
    /// bottom, then the longer ranges, then Settings and its Probes screens in dark then light,
    /// then a few Themes.
    static let shots: [Shot] = {
        let scenarios: [Demo] = [.ispLoss, .wifi, .cellular, .vpn, .offline, .captive]
        var out: [Shot] = []
        for dark in [true, false] {
            for demo in scenarios {
                for bottom in [false, true] {
                    out.append(Shot(name: "\(demo.rawValue)-\(dark ? "dark" : "light")-\(bottom ? "bottom" : "top")",
                                    demo: demo, dark: dark, bottom: bottom, range: .fifteenMinutes))
                }
            }
        }
        out.append(Shot(name: "range-1h-isp-loss-dark", demo: .ispLoss, dark: true, bottom: false, range: .oneHour))
        out.append(Shot(name: "range-24h-isp-loss-dark", demo: .ispLoss, dark: true, bottom: false, range: .oneDay))
        out.append(Shot(name: "range-7d-wifi-light", demo: .wifi, dark: false, bottom: false, range: .sevenDays))
        #if os(iOS)
        // Every chart from its top, then every one scrolled to its step: a scrolled dashboard stays so.
        // One appearance each, to keep the run short.
        let charts: [(Demo, dark: Bool)] = [(.ispLoss, true), (.wifi, false), (.captive, true),
                                            (.checking, false), (.offline, true), (.lanAndISP, false)]
        for part in ["chart", "step"] {
            for (demo, dark) in charts {
                let name = "\(part)-\(demo.rawValue)-\(dark ? "dark" : "light")"
                out.append(Shot(name: name, demo: demo, dark: dark, bottom: false, range: .fifteenMinutes,
                                chart: part == "chart" ? .open : .detail(name)))
            }
        }
        out.append(Shot(name: "hops-read-wifi-dark", demo: .wifi, dark: true, bottom: true, range: .fifteenMinutes, hopsRead: 19))
        #endif
        // A Diagnostics member, and a new Probe typed as a bare host so the suggestions show.
        let screens: [(String, Screen)] = [
            ("settings", .settings), ("probes", .probes),
            ("probe-edit", .member(.httpsIP4)), ("probe-new", .newProbe("example.com")),
        ]
        for dark in [true, false] {
            for (name, screen) in screens {
                out.append(Shot(name: "\(name)-\(dark ? "dark" : "light")", demo: .wifi, dark: dark, bottom: false,
                                range: .fifteenMinutes, screen: screen))
            }
        }
        for (theme, dark, demo) in [("synthwave-84", true, Demo.ispLoss), ("hacker", true, .wifi),
                                    ("windows-95", false, .wifi), ("gruvbox", false, .ispLoss)] {
            out.append(Shot(name: "theme-\(theme)", demo: demo, dark: dark, bottom: false, range: .fifteenMinutes, theme: theme))
        }
        #if os(tvOS)
        // Last, so no later shot catches the cover's dismissal.
        for dark in [true, false] {
            out.append(Shot(name: "settings-presented-\(dark ? "dark" : "light")", demo: .wifi, dark: dark, bottom: false,
                            range: .fifteenMinutes, screen: .settingsPresented))
            out.append(Shot(name: "theme-list-\(dark ? "dark" : "light")", demo: .wifi, dark: dark, bottom: false,
                            range: .fifteenMinutes, screen: .themeList(dark ? .dark : .light)))
        }
        #endif
        return out
    }()

    private(set) var dashboard = Demo.wifi.dashboard()
    private(set) var current: Shot?

    func run() async {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let dir = docs.appendingPathComponent("shots", isDirectory: true)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for shot in Self.shots {
            // The range is read through @AppStorage, and Demo seeds Archives only for a long one.
            UserDefaults.standard.set(shot.range.rawValue, forKey: "range")
            for key in [ThemeStore.lightKey, ThemeStore.darkKey] {
                UserDefaults.standard.set(shot.theme ?? Theme.builtIn, forKey: key)
            }
            dashboard = shot.demo.dashboard()
            window?.overrideUserInterfaceStyle = shot.dark ? .dark : .light
            let presents = switch shot.screen {
            case .settingsPresented, .themeList: true
            default: false
            }
            if presents {
                // Let the last shot's cover finish dismissing: a cover presented during that went
                // unshown, and the shot caught the dashboard or the old cover.
                var bare = shot
                bare.screen = .dashboard
                current = bare
                try? await Task.sleep(for: .milliseconds(1500))
            }
            current = shot
            // Lay out and draw the new state before capturing it; a presentation also has to finish animating.
            try? await Task.sleep(for: .milliseconds(presents ? 2500 : 250))
            if case .detail = shot.chart {
                // The chart scrolls itself once it is laid out. Counted from here: a slow first draw
                // outlasted the wait above, and the shot caught the chart unscrolled.
                try? await Task.sleep(for: .milliseconds(700))
            }
            if let png = capture() { try? png.write(to: dir.appendingPathComponent("\(shot.name).png")) }
        }
        fm.createFile(atPath: dir.appendingPathComponent("done").path, contents: nil)
    }

    private var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first
    }

    private func capture() -> Data? {
        guard let window else { return nil }
        return UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }
}

/// The screen a shot shows. Settings screens are drawn as the window's root, not as sheets, so a
/// shot needs no presentation to settle.
struct ShotView: View {
    let run: ScreenshotRun

    var body: some View {
        switch run.current?.screen ?? .dashboard {
        case .dashboard: DashboardView(dashboard: run.dashboard, anchorBottom: run.current?.bottom ?? false)
            .environment(\.hopReadingPreview, run.current?.hopsRead)
            .environment(\.verdictChartPreview, run.current?.chart)
        case .settings: SettingsView()
        case .probes: SettingsView(probesFirst: true)
        case .member(let role):
            ProbeEditor(title: role.title, entry: SpecResources.defaults.diagnostics.member(role)?.entry, role: role) { _ in }
        case .newProbe(let text): ProbeEditor(title: "New Probe", entry: nil, draft: text) { _ in }
        case .settingsPresented:
            #if os(tvOS)
            // A new identity per shot, so the cover is presented afresh in the shot's Appearance;
            // left up from the dark shot, its section headers kept dark-mode colors.
            DashboardView(dashboard: run.dashboard, anchorBottom: false, showSettings: true)
                .id(run.current?.name)
            #else
            SettingsView()
            #endif
        case .themeList(let set):
            #if os(tvOS)
            DashboardView(dashboard: run.dashboard, anchorBottom: false, showSettings: true, settingsPath: [set])
                .id(run.current?.name)
            #else
            SettingsView()
            #endif
        }
    }
}
