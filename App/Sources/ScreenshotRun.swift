#if DEBUG
import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI
import Target
import UIKit
#if os(iOS)
import WebKit
#endif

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
        /// Scrolled this far down, 0 to 1.
        case details(Double)
        /// The target's list in Settings.
        case target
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
        /// The target box just tapped: its text selected.
        case selected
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
        var screen = Screen.dashboard
        /// The Theme drawn, as both the Light and the Dark Theme; nil is blinkengraphs.
        var theme: String?
        /// The Verdict's steps are open.
        var steps = false
        /// The Hop Traces read this many sweeps back.
        var hopsRead: Int?
        /// The Latency chart is scrolled to here.
        var chartAnchor: UnitPoint?
        /// Seconds since a Pause ended, so the chart shows its band.
        var resumed: Double?
        /// A speed test finished two minutes ago, at this many Mbps.
        var mbps: Double?
        /// On a CRT, the page has just scrolled up this many points.
        var trail: Double?
        /// Drawn a screenful at a time, up to this many: `name-0`, `name-1` and so on.
        var pages: Int?
    }

    static var requested: Bool { UserDefaults.standard.bool(forKey: "capture") }

    /// This launch's share of the shots: `-captureParts 3 -capturePart 0` draws the first third, and
    /// without them one launch draws all. In CI a shot took 1 to 2 s early in a launch and over 30 s
    /// after 45 others, so the workflow starts afresh between parts.
    private static var part: (index: Int, shots: ArraySlice<Shot>) {
        let parts = max(1, UserDefaults.standard.integer(forKey: "captureParts"))
        if UserDefaults.standard.bool(forKey: "captureHostile") { return (parts, shots[...]) }
        let index = min(max(0, UserDefaults.standard.integer(forKey: "capturePart")), parts - 1)
        return (index, shots[(shots.count * index / parts)..<(shots.count * (index + 1) / parts)])
    }

    /// The order and names the workflow's index expects: scenarios in dark then light, top then
    /// bottom, then Settings in dark then light,
    /// then a few Themes.
    static let shots: [Shot] = {
        var out: [Shot] = []
        #if os(iOS)
        // In a launch of their own, `-captureHostile YES`, which keeps the shots already made.
        if UserDefaults.standard.bool(forKey: "captureHostile") {
            return [("connection", Screen.dashboard), ("domain", .lookups(.domain)), ("email", .lookups(.email)), ("services", .lookups(.services))].map {
                Shot(name: "hostile-\($0)", demo: .hostile, dark: true, bottom: false, screen: $1, mbps: 99_999, pages: 12)
            }
        }
        #endif
        #if os(tvOS)
        out.append(Shot(name: "hostile", demo: .hostile, dark: true, bottom: false, mbps: 99_999))
        out.append(Shot(name: "hostile-details", demo: .hostile, dark: true, bottom: false, screen: .details(0), pages: 6))
        for dark in [true, false] {
            let look = dark ? "dark" : "light"
            for demo in [Demo.wifiLoss, .ispLoss, .wifi, .offline, .captive, .vpn, .checking, .lanAndISP, .targetDown, .targetWaiting] {
                out.append(Shot(name: "\(demo.rawValue)-\(look)", demo: demo, dark: dark, bottom: false))
            }
            for (name, mbps) in [("speed-slow", 3.4), ("speed-fast", 94)] {
                out.append(Shot(name: "\(name)-\(look)", demo: .wifi, dark: dark, bottom: false, mbps: mbps))
            }
            for (place, scrolled) in [("middle", 0.55), ("bottom", 1.0)] {
                out.append(Shot(name: "details-isp-loss-\(look)-\(place)", demo: .ispLoss, dark: dark, bottom: false, screen: .details(scrolled)))
            }
        }
        #else
        let scenarios: [Demo] = [.ispLoss, .wifi, .cellular, .vpn, .offline, .captive]
        for dark in [true, false] {
            for demo in scenarios {
                for bottom in [false, true] {
                    out.append(Shot(name: "\(demo.rawValue)-\(dark ? "dark" : "light")-\(bottom ? "bottom" : "top")",
                                    demo: demo, dark: dark, bottom: bottom))
                }
            }
        }
        #endif
        #if os(iOS)
        for (demo, dark) in [(Demo.targetDown, true), (.targetWaiting, false)] {
            out.append(Shot(name: "\(demo.rawValue)-\(dark ? "dark" : "light")", demo: demo, dark: dark, bottom: false))
            out.append(Shot(name: "checks-\(demo.rawValue)-\(dark ? "dark" : "light")", demo: demo, dark: dark, bottom: false, screen: .checks))
        }
        out.append(Shot(name: "checks-isp-loss-dark", demo: .ispLoss, dark: true, bottom: false, screen: .checks))
        // All the light ones, then all the dark: a change of appearance is slow on a CI runner.
        for (dark, demos) in [(false, [Demo.wifi, .checking, .lanAndISP]), (true, [.ispLoss, .targetDown, .offline])] {
            for demo in demos {
                out.append(Shot(name: "steps-\(demo.rawValue)-\(dark ? "dark" : "light")", demo: demo, dark: dark, bottom: false, steps: true))
            }
        }
        for dark in [false, true] {
            for (name, screen, bottom) in [("domain", Screen.lookups(.domain), false), ("domain", .lookups(.domain), true),
                                           ("email", .lookups(.email), false), ("email", .lookups(.email), true), ("address", .address, false),
                                           ("services", .lookups(.services), false)] {
                out.append(Shot(name: "\(name)-\(dark ? "dark" : "light")\(bottom ? "-bottom" : "")", demo: .targetDown, dark: dark, bottom: bottom, screen: screen, mbps: 94))
            }
        }
        // The top and bottom shots miss the cards between them.
        out.append(Shot(name: "domain-page", demo: .targetDown, dark: true, bottom: false, screen: .lookups(.domain), mbps: 94, pages: 11))
        for (name, view) in [("domain-of-address", TargetView.domain), ("email-of-address", .email)] {
            out.append(Shot(name: "\(name)-dark", demo: .address, dark: true, bottom: false, screen: .lookups(view)))
        }
        for (name, open) in [("built-with", false), ("built-with-open", true)] {
            out.append(Shot(name: "\(name)-dark", demo: .targetDown, dark: true, bottom: false, screen: .builtWith(open: open)))
        }
        out.append(Shot(name: "hops-read-wifi-dark", demo: .wifi, dark: true, bottom: true, hopsRead: 19))
        #endif
        #if os(iOS)
        let screens: [(String, Screen)] = [
            ("settings", .settings), ("picking", .typing("")), ("typing", .typing("https://shop.example.com/cart?id=7")), ("advanced", .advanced),
        ]
        #else
        let screens: [(String, Screen)] = [("settings", .settings), ("target", .target)]
        #endif
        for dark in [true, false] {
            for (name, screen) in screens {
                out.append(Shot(name: "\(name)-\(dark ? "dark" : "light")", demo: .wifi, dark: dark, bottom: false, screen: screen))
            }
        }
        for (theme, dark, demo) in [("synthwave-84", true, Demo.ispLoss), ("hacker", true, .wifi), ("crt", true, .wifi),
                                    ("windows-95", false, .wifi), ("gruvbox", false, .ispLoss)] {
            out.append(Shot(name: "theme-\(theme)", demo: demo, dark: dark, bottom: false, theme: theme))
        }
        out.append(Shot(name: "theme-crt-scrolling", demo: .wifi, dark: true, bottom: false, theme: "crt", trail: 30))
        out.append(Shot(name: "paused-synthwave-84", demo: .wifi, dark: true, bottom: false, theme: "synthwave-84", resumed: 20))
        out.append(Shot(name: "paused-light", demo: .wifi, dark: false, bottom: false, resumed: 20))
        #if os(iOS)
        out.append(Shot(name: "latency-scrolled-dark", demo: .wifi, dark: true, bottom: false, chartAnchor: UnitPoint(x: 0.75, y: 0.5)))
        // Last, so no other shot is laid out around its keyboard.
        out.append(Shot(name: "picking-selected-dark", demo: .targetDown, dark: true, bottom: false, screen: .selected))
        #endif
        #if os(tvOS)
        out.append(Shot(name: "privacy-dark", demo: .wifi, dark: true, bottom: false, screen: .privacy))
        out.append(Shot(name: "privacy-light", demo: .wifi, dark: false, bottom: false, screen: .privacy))
        // Last, so no later shot catches the cover's dismissal.
        for dark in [true, false] {
            out.append(Shot(name: "settings-presented-\(dark ? "dark" : "light")", demo: .wifi, dark: dark, bottom: false, screen: .settingsPresented))
            out.append(Shot(name: "theme-list-\(dark ? "dark" : "light")", demo: .wifi, dark: dark, bottom: false, screen: .themeList(dark ? .dark : .light)))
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
        // What the whole set holds, whichever part this is: the workflow fails if one is missing.
        // How many pages a paged shot has shows only once it is drawn, so its first stands for it.
        let expected = Self.shots.map { $0.pages == nil ? "\($0.name).png\n" : "\($0.name)-0.png\n" }.joined()
        let hostile = UserDefaults.standard.bool(forKey: "captureHostile")
        try? expected.write(to: dir.appendingPathComponent(hostile ? "expected-hostile.txt" : "expected.txt"), atomically: true, encoding: .utf8)
        for shot in part.shots {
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
            let now = Date(timeIntervalSince1970: dashboard.now), hostile = shot.demo == .hostile
            if hostile { LookupStore.shared.previewHostile(now: now) } else { LookupStore.shared.preview(now: now) }
            if let plan = dashboard.plan { ServiceStore.shared.preview(plan.target, hostile: hostile) }
            #endif
            window?.overrideUserInterfaceStyle = shot.dark ? .dark : .light
            #if os(tvOS)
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
            #else
            let types = if case .selected = shot.screen { true } else { false }
            let reads = if case .lookups(.email) = shot.screen { true } else { false }
            #endif
            current = shot
            // Lay out and draw the new state before capturing it; a presentation also has to finish animating.
            #if os(tvOS)
            try? await Task.sleep(for: .milliseconds(presents ? 2500 : 250))
            #else
            try? await Task.sleep(for: .milliseconds(250))
            // The keyboard's first appearance in a new simulator is slow.
            if types { try? await Task.sleep(for: .seconds(4)) }
            // The Email rows are read from a table after the view appears.
            if reads { try? await Task.sleep(for: .seconds(1)) }
            if reads, shot.bottom { await logoDrawn() }
            #endif
            if let pages = shot.pages {
                await capture(shot.name, pages: pages, in: dir)
                continue
            }
            #if os(tvOS)
            await settle()
            // Focus lands on some card and scrolls to it, so the scroll is set once that is over.
            if case .details(let place) = shot.screen, let window, let scroll = Self.scrollView(in: window) {
                let top = -scroll.adjustedContentInset.top, end = scroll.contentSize.height - scroll.bounds.height
                scroll.setContentOffset(CGPoint(x: 0, y: top + (max(top, end) - top) * place), animated: false)
                await settle()
            }
            #endif
            if let png = capture() { try? png.write(to: dir.appendingPathComponent("\(shot.name).png")) }
        }
        fm.createFile(atPath: dir.appendingPathComponent("done").path, contents: nil)
    }

    #if os(iOS)
    /// Waits for WebKit to draw the brand logo, or 30 s. On a busy CI Mac it took from 1 s to over 10 s to start.
    private func logoDrawn() async {
        let end = ContinuousClock.now + .seconds(30)
        while ContinuousClock.now < end {
            if let window, let web = Self.webView(in: window), !web.isLoading { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        // It says it has loaded a moment before the picture is on screen.
        try? await Task.sleep(for: .seconds(1))
    }

    private static func webView(in view: UIView) -> WKWebView? {
        (view as? WKWebView) ?? view.subviews.lazy.compactMap { webView(in: $0) }.first
    }
    #endif

    private var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first
    }

    /// Every screenful from the top, and how long each took to draw: text that is slow to lay out would freeze the app.
    private func capture(_ name: String, pages: Int, in dir: URL) async {
        guard let window, let scroll = Self.scrollView(in: window) else { return }
        var times: [String] = []
        for page in 0..<pages {
            let began = ContinuousClock.now
            window.layoutIfNeeded()
            let top = -scroll.adjustedContentInset.top, end = scroll.contentSize.height - scroll.bounds.height
            let y = top + Double(page) * scroll.bounds.height * 0.9
            // The rest is spread over a page longer than this many screenfuls.
            let last = max(top, end), spread = top + (last - top) * Double(page) / Double(max(1, pages - 1))
            scroll.setContentOffset(CGPoint(x: 0, y: min(last, max(y, page > pages / 2 ? spread : y))), animated: false)
            try? await Task.sleep(for: .milliseconds(150))
            if let png = capture() { try? png.write(to: dir.appendingPathComponent("\(name)-\(page).png")) }
            times.append("\(name)-\(page): \(ContinuousClock.now - began), at \(Int(scroll.contentOffset.y)) of \(Int(scroll.contentSize.height)), wide \(Int(scroll.contentSize.width)) of \(Int(scroll.bounds.width))")
            if y >= last { break }
        }
        try? (times.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    }

    /// The largest one is the screen's.
    private static func scrollView(in view: UIView) -> UIScrollView? {
        var found: [UIScrollView] = [], rest = [view]
        while let next = rest.popLast() {
            if let s = next as? UIScrollView { found.append(s) }
            rest += next.subviews
        }
        return found.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    private func capture() -> Data? {
        guard let window else { return nil }
        return UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    #if os(tvOS)
    /// Waits until two looks a moment apart are the same, or 5 s. Focus moves after a view appears,
    /// and its fade and scroll were caught part way: the same commit drew 7 different pictures in two runs.
    private func settle() async {
        let end = ContinuousClock.now + .seconds(5)
        var last = look()
        while ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(300))
            let next = look()
            if next == last { return }
            last = next
        }
    }

    /// The window's pixels at a quarter of the 4K render's size: enough to see movement, and quick to compare.
    private func look() -> Data? {
        guard let window else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return image.cgImage?.dataProvider?.data as Data?
    }
    #endif
}

/// The screen a shot shows. Settings screens are drawn as the window's root, not as sheets, so a
/// shot needs no presentation to settle.
struct ShotView: View {
    let run: ScreenshotRun

    var body: some View {
        screen.environment(\.trailPreview, run.current?.trail)
    }

    @ViewBuilder private var screen: some View {
        switch run.current?.screen ?? .dashboard {
        #if os(iOS)
        case .dashboard: DashboardView(dashboard: run.dashboard, anchorBottom: run.current?.bottom ?? false)
            .environment(\.hopReadingPreview, run.current?.hopsRead)
            .environment(\.verdictStepsPreview, run.current?.steps ?? false)
            .environment(\.chartAnchorPreview, run.current?.chartAnchor)
            // Scrolled through a page at a time, it starts as a new screen, or it kept drawing the top.
            .id(run.current?.pages == nil ? "" : run.current?.name)
        case .settings: SettingsView(dashboard: run.dashboard)
        case .typing(let text): DashboardView(dashboard: run.dashboard, anchorBottom: false, draft: text).id(text)
        case .selected: DashboardView(dashboard: run.dashboard, anchorBottom: false, picking: true).id(run.current?.name)
        case .checks: DashboardView(dashboard: run.dashboard, anchorBottom: false, scrolled: 0.42)
        case .lookups(let view):
            DashboardView(dashboard: run.dashboard, anchorBottom: run.current?.bottom ?? false, view: view).id(run.current?.name)
        case .builtWith(let open):
            DashboardView(dashboard: run.dashboard, anchorBottom: false, scrolled: open ? 0.3 : 0.34, view: .domain)
                .environment(\.builtWithOpenPreview, open).id(run.current?.name)
        case .address: DashboardView(dashboard: run.dashboard, anchorBottom: false, scrolled: 0.72)
        case .advanced: DashboardView(dashboard: run.dashboard, anchorBottom: false, advancedOpen: true)
        #else
        // A new identity per shot, so each opens as the app does, with focus on Test speed: kept, focus
        // stayed on a card further down and scrolled the answer off.
        case .dashboard: DashboardView(dashboard: run.dashboard).id(run.current?.name)
        case .details(let place): DashboardView(dashboard: run.dashboard, scrolled: place).id(run.current?.name)
        case .target: NavigationStack { TargetList() }
        case .settings: SettingsView()
        case .settingsPresented:
            // A new identity per shot, so the cover is presented afresh in the shot's Appearance;
            // left up from the dark shot, its section headers kept dark-mode colors.
            DashboardView(dashboard: run.dashboard, showingSettings: true)
                .id(run.current?.name)
        case .privacy: NavigationStack { PrivacyPolicyView() }
        case .themeList(let set):
            DashboardView(dashboard: run.dashboard, showingSettings: true, settingsPath: [set])
                .id(run.current?.name)
        #endif
        }
    }
}
#else
/// A release build has no screenshot mode and no Demo: the App Store's rule 2.5.19 wants nothing hidden in one (ADR 0055).
enum ScreenshotRun {
    static var requested: Bool { false }
}
#endif
