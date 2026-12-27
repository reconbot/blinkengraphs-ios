import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI
import Target
import UIKit

/// `-capture YES`: one launch renders every screenshot the CI publishes and writes them to
/// Documents/shots, then Documents/shots/done. Relaunching per shot and `simctl io screenshot`
/// cost 5–25 s a shot on a hosted runner (docs/research/fast-simulator-screenshots.md); drawing
/// the window in-process takes well under one. The status bar isn't part of the app's window, so
/// it's not in these images.
@MainActor @Observable
final class ScreenshotRun {
    enum Screen {
        case dashboard, settings
        #if os(tvOS)
        /// Everything measured, behind the answer.
        case details
        /// The target's list in Settings.
        case target
        case probes
        /// A Diagnostics member's editor.
        case member(Role)
        /// A new Probe, with this text typed.
        case newProbe(String)
        /// Apple TV: Settings as the person sees it, presented over the dashboard. Drawn as a root
        /// view, Settings looked right while the real presentation was a cramped floating card.
        case settingsPresented
        /// Apple TV: a Theme list, pushed in presented Settings.
        case themeList(Theme.ColorSet)
        /// Apple TV: the Privacy Policy as Settings pushes it.
        case privacy
        #else
        /// The target box while typing this, and Advanced open.
        case typing(String), advanced
        /// Scrolled to the checks and the connection, between the other shots' top and bottom.
        case checks
        /// The target's Domain, Email and Services views, with made-up answers.
        case lookups(TargetView)
        /// Scrolled to "Built with", its rows closed or open.
        case builtWith(open: Bool)
        /// Scrolled to the target's addresses and the speed test.
        case address
        #endif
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
        /// The Verdict's steps are open.
        var steps = false
        /// The Hop Traces read this many sweeps back.
        var hopsRead: Int?
        /// Seconds since a Pause ended, so the chart shows its band.
        var resumed: Double?
        /// A speed test finished two minutes ago, at this many Mbps.
        var mbps: Double?
    }

    static var requested: Bool { UserDefaults.standard.bool(forKey: "capture") }

    /// This launch's share of the shots: `-captureParts 3 -capturePart 0` draws the first third, and
    /// without them one launch draws all. In CI a shot took 1 to 2 s early in a launch and over 30 s
    /// after 45 others, so the workflow starts afresh between parts.
    private static var part: (index: Int, shots: ArraySlice<Shot>) {
        let parts = max(1, UserDefaults.standard.integer(forKey: "captureParts"))
        let index = min(max(0, UserDefaults.standard.integer(forKey: "capturePart")), parts - 1)
        return (index, shots[(shots.count * index / parts)..<(shots.count * (index + 1) / parts)])
    }

    /// The order and names the workflow's index expects: scenarios in dark then light, top then
    /// bottom, then the longer ranges, then Settings and its Probes screens in dark then light,
    /// then a few Themes.
    static let shots: [Shot] = {
        var out: [Shot] = []
        #if os(tvOS)
        for dark in [true, false] {
            let look = dark ? "dark" : "light"
            for demo in [Demo.wifiLoss, .ispLoss, .wifi, .offline, .captive, .vpn, .checking, .lanAndISP, .targetDown, .targetWaiting] {
                out.append(Shot(name: "\(demo.rawValue)-\(look)", demo: demo, dark: dark, bottom: false, range: .fifteenMinutes))
            }
            for (name, mbps) in [("speed-slow", 3.4), ("speed-fast", 94)] {
                out.append(Shot(name: "\(name)-\(look)", demo: .wifi, dark: dark, bottom: false, range: .fifteenMinutes, mbps: mbps))
            }
            for bottom in [false, true] {
                out.append(Shot(name: "details-isp-loss-\(look)-\(bottom ? "bottom" : "top")", demo: .ispLoss, dark: dark, bottom: bottom,
                                range: .fifteenMinutes, screen: .details))
            }
        }
        #else
        let scenarios: [Demo] = [.ispLoss, .wifi, .cellular, .vpn, .offline, .captive]
        for dark in [true, false] {
            for demo in scenarios {
                for bottom in [false, true] {
                    out.append(Shot(name: "\(demo.rawValue)-\(dark ? "dark" : "light")-\(bottom ? "bottom" : "top")",
                                    demo: demo, dark: dark, bottom: bottom, range: .fifteenMinutes))
                }
            }
        }
        #endif
        #if os(tvOS)
        out.append(Shot(name: "range-1h-isp-loss-dark", demo: .ispLoss, dark: true, bottom: false, range: .oneHour, screen: .details))
        out.append(Shot(name: "range-24h-isp-loss-dark", demo: .ispLoss, dark: true, bottom: false, range: .oneDay, screen: .details))
        out.append(Shot(name: "range-7d-wifi-light", demo: .wifi, dark: false, bottom: false, range: .sevenDays, screen: .details))
        #else
        for (demo, dark) in [(Demo.targetDown, true), (.targetWaiting, false)] {
            out.append(Shot(name: "\(demo.rawValue)-\(dark ? "dark" : "light")", demo: demo, dark: dark, bottom: false, range: .fifteenMinutes))
            out.append(Shot(name: "checks-\(demo.rawValue)-\(dark ? "dark" : "light")", demo: demo, dark: dark, bottom: false,
                            range: .fifteenMinutes, screen: .checks))
        }
        out.append(Shot(name: "checks-isp-loss-dark", demo: .ispLoss, dark: true, bottom: false, range: .fifteenMinutes, screen: .checks))
        // All the light ones, then all the dark: a change of appearance is slow on a CI runner.
        for (dark, demos) in [(false, [Demo.wifi, .checking, .lanAndISP]), (true, [.ispLoss, .targetDown, .offline])] {
            for demo in demos {
                out.append(Shot(name: "steps-\(demo.rawValue)-\(dark ? "dark" : "light")", demo: demo, dark: dark, bottom: false,
                                range: .fifteenMinutes, steps: true))
            }
        }
        for dark in [false, true] {
            for (name, screen, bottom) in [("domain", Screen.lookups(.domain), false), ("domain", .lookups(.domain), true),
                                           ("email", .lookups(.email), false), ("email", .lookups(.email), true), ("address", .address, false),
                                           ("services", .lookups(.services), false)] {
                out.append(Shot(name: "\(name)-\(dark ? "dark" : "light")\(bottom ? "-bottom" : "")", demo: .targetDown, dark: dark, bottom: bottom,
                                range: .fifteenMinutes, screen: screen, mbps: 94))
            }
        }
        for (name, view) in [("domain-of-address", TargetView.domain), ("email-of-address", .email)] {
            out.append(Shot(name: "\(name)-dark", demo: .wifi, dark: true, bottom: false, range: .fifteenMinutes, screen: .lookups(view)))
        }
        for (name, open) in [("built-with", false), ("built-with-open", true)] {
            out.append(Shot(name: "\(name)-dark", demo: .targetDown, dark: true, bottom: false, range: .fifteenMinutes, screen: .builtWith(open: open)))
        }
        out.append(Shot(name: "hops-read-wifi-dark", demo: .wifi, dark: true, bottom: true, range: .fifteenMinutes, hopsRead: 19))
        #endif
        #if os(iOS)
        let screens: [(String, Screen)] = [
            ("settings", .settings), ("picking", .typing("")), ("typing", .typing("https://shop.example.com/cart?id=7")), ("advanced", .advanced),
        ]
        #else
        // A Diagnostics member, and a new Probe typed as a bare host so the suggestions show.
        let screens: [(String, Screen)] = [
            ("settings", .settings), ("probes", .probes), ("target", .target),
            ("probe-edit", .member(.httpsIP4)), ("probe-new", .newProbe("example.com")),
            ("probe-trace-via", .newProbe("trace://1.1.1.1?via=\(Platform.adapters[1].rawValue)")),
        ]
        #endif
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
        let paused = Screen.details
        #else
        let paused = Screen.dashboard
        #endif
        out.append(Shot(name: "paused-synthwave-84", demo: .wifi, dark: true, bottom: false, range: .oneMinute, screen: paused,
                        theme: "synthwave-84", resumed: 35))
        out.append(Shot(name: "paused-light", demo: .wifi, dark: false, bottom: false, range: .oneMinute, screen: paused, resumed: 35))
        #if os(tvOS)
        out.append(Shot(name: "privacy-dark", demo: .wifi, dark: true, bottom: false, range: .fifteenMinutes, screen: .privacy))
        out.append(Shot(name: "privacy-light", demo: .wifi, dark: false, bottom: false, range: .fifteenMinutes, screen: .privacy))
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
        let part = Self.part
        if part.index == 0 { try? fm.removeItem(at: dir) }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for shot in part.shots {
            // The range is read through @AppStorage, and Demo seeds Archives only for a long one.
            UserDefaults.standard.set(shot.range.rawValue, forKey: "range")
            for key in [ThemeStore.lightKey, ThemeStore.darkKey] {
                UserDefaults.standard.set(shot.theme ?? Theme.builtIn, forKey: key)
            }
            dashboard = shot.demo.dashboard(resumed: shot.resumed)
            SpeedTest.shared.preview(shot.mbps.map { mbps in
                let end = dashboard.now - 120
                return Speed(mbps: mbps, upload: mbps / 4, began: end - 16, at: end, link: dashboard.path.link,
                             pings: [ProbeResult(at: end - 20, rttMs: 4), ProbeResult(at: end - 4, rttMs: mbps < 8 ? 212 : 9)])
            })
            #if os(iOS)
            LookupStore.shared.preview(now: Date(timeIntervalSince1970: dashboard.now))
            if let plan = dashboard.plan { ServiceStore.shared.preview(plan.target) }
            #endif
            window?.overrideUserInterfaceStyle = shot.dark ? .dark : .light
            #if os(tvOS)
            let presents = switch shot.screen {
            case .settingsPresented, .themeList: true
            default: false
            }
            #else
            let presents = false
            let reads = if case .lookups(.email) = shot.screen { true } else { false }
            #endif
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
            #if os(iOS)
            // The Email rows are read from a table after the view appears; then WebKit starts, to draw the brand logo.
            if reads { try? await Task.sleep(for: .seconds(shot.bottom ? 5 : 1)) }
            #endif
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
        #if os(iOS)
        case .dashboard: DashboardView(dashboard: run.dashboard, anchorBottom: run.current?.bottom ?? false)
            .environment(\.hopReadingPreview, run.current?.hopsRead)
            .environment(\.verdictStepsPreview, run.current?.steps ?? false)
        case .settings: SettingsView(dashboard: run.dashboard)
        case .typing(let text): DashboardView(dashboard: run.dashboard, anchorBottom: false, draft: text).id(text)
        case .checks: DashboardView(dashboard: run.dashboard, anchorBottom: false, scrolled: 0.42)
        case .lookups(let view):
            DashboardView(dashboard: run.dashboard, anchorBottom: run.current?.bottom ?? false, view: view).id(run.current?.name)
        case .builtWith(let open):
            DashboardView(dashboard: run.dashboard, anchorBottom: false, scrolled: open ? 0.3 : 0.34, view: .domain)
                .environment(\.builtWithOpenPreview, open).id(run.current?.name)
        case .address: DashboardView(dashboard: run.dashboard, anchorBottom: false, scrolled: 0.72)
        case .advanced: DashboardView(dashboard: run.dashboard, anchorBottom: false, advancedOpen: true)
        #else
        case .dashboard: DashboardView(dashboard: run.dashboard)
        case .details: DetailsView(dashboard: run.dashboard, anchorBottom: run.current?.bottom ?? false)
        case .target: NavigationStack { TargetList() }
        case .settings: SettingsView()
        case .probes: SettingsView(probesFirst: true)
        case .member(let role):
            ProbeEditor(title: role.title, entry: SpecResources.defaults.diagnostics.member(role)?.entry, role: role) { _ in }
        case .newProbe(let text): ProbeEditor(title: "New Probe", entry: nil, draft: text) { _ in }
        case .settingsPresented:
            // A new identity per shot, so the cover is presented afresh in the shot's Appearance;
            // left up from the dark shot, its section headers kept dark-mode colors.
            DashboardView(dashboard: run.dashboard, cover: .settings)
                .id(run.current?.name)
        case .privacy: NavigationStack { PrivacyPolicyView() }
        case .themeList(let set):
            DashboardView(dashboard: run.dashboard, cover: .settings, settingsPath: [set])
                .id(run.current?.name)
        #endif
        }
    }
}
