import BlinkengraphsCore
import SwiftUI
import UIKit

@main
struct BlinkengraphsApp: App {
    @State private var monitor = Monitor.shared
    #if os(tvOS)
    @AppStorage(ProbeConfigSetting.key) private var probeConfig = ""
    #endif
    @Environment(\.scenePhase) private var phase
    @AppStorage(Appearance.storageKey) private var appearance = SpecResources.defaults.appearance
    @AppStorage(KeepAwake.key) private var keepAwake = KeepAwake.defaultOn
    /// `-demo <name>` shows a fixed scenario instead of measuring (screenshots, previews).
    private let demo = Demo.fromLaunchArguments?.dashboard()
    /// `-capture YES`: render every CI screenshot in this one launch (ScreenshotRun).
    @State private var shots = ScreenshotRun.requested ? ScreenshotRun() : nil

    init() { CrashReports.shared.start() }

    var body: some Scene {
        WindowGroup {
            Themed {
                if let shots {
                    // The run lives on the container: the view inside is replaced for every shot.
                    ZStack {
                        // A fresh view per shot, so its scroll anchor and range apply from the start.
                        ShotView(run: shots).id(shots.current?.name)
                    }
                    .task { await shots.run() }
                } else {
                    dashboard
                }
            }
        }
        // Foreground-only diagnosis: iOS suspends us in the background anyway. Inactive (a
        // screenshot, Control Center, a notification) keeps measuring.
        .onChange(of: phase) { _, phase in
            guard demo == nil, shots == nil else { return }
            FieldTest.shared.phase("\(phase)")
            switch phase {
            case .active: monitor.start()
            case .background: monitor.stop()
            default: break
            }
        }
    }

    private var dashboard: some View {
        DashboardView(dashboard: demo ?? monitor.dashboard)
                .onAppear { apply(appearance) }
                .onChange(of: appearance) { _, new in apply(new) }
                #if os(iOS)
                .onChange(of: TargetStore.shared.plan) { _, plan in monitor.setPlan(plan) }
                #else
                .onChange(of: probeConfig) { _, json in monitor.setConfig(ProbeConfigSetting.decode(json)) }
                .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake }
                .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
                #endif
                .task { if demo != nil { await Demo.signalReady() } }
                #if os(iOS)
                .task(id: phase) { await followVerdict() }
                #endif
    }

    #if os(iOS)
    /// While Device Tests record, log the Verdict and the first results after each start.
    private func followVerdict() async {
        guard demo == nil, shots == nil, phase == .active else { return }
        while !Task.isCancelled {
            if FieldTest.shared.active { FieldTest.shared.tick(monitor.dashboard) }
            try? await Task.sleep(for: .seconds(1))
        }
    }
    #endif

    /// Set on the window, not with `preferredColorScheme`: that one didn't reach an open sheet,
    /// and setting it back to nil doesn't return to following the system.
    private func apply(_ appearance: Appearance) {
        let style: UIUserInterfaceStyle = switch appearance {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}
