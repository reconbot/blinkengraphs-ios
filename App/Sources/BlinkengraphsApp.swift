import BlinkengraphsCore
import SwiftUI
import UIKit

@main
struct BlinkengraphsApp: App {
    @State private var monitor = Monitor.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage(Appearance.storageKey) private var appearance = SpecResources.defaults.appearance
    @AppStorage(KeepAwake.key) private var keepAwake = KeepAwake.defaultOn
    #if DEBUG
    /// `-demo <name>` shows a fixed scenario instead of measuring (screenshots, previews).
    private let demo = Demo.fromLaunchArguments?.dashboard()
    /// `-capture YES`: render every CI screenshot in this one launch (ScreenshotRun).
    @State private var shots = ScreenshotRun.requested ? ScreenshotRun() : nil
    #else
    private let demo: Dashboard? = nil
    #endif

    init() {
        CrashReports.shared.start()
        #if os(iOS)
        LastRun.shared.launched()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Themed {
                #if DEBUG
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
                #else
                dashboard
                #endif
            }
        }
        // Foreground-only diagnosis: iOS suspends us in the background anyway. Inactive (a
        // screenshot, Control Center, a notification) keeps measuring.
        .onChange(of: phase) { _, phase in
            guard demo == nil, !ScreenshotRun.requested else { return }
            #if os(iOS)
            LastRun.shared.isActive(phase == .active)
            #endif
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
                .onChange(of: TargetStore.shared.plan) { _, plan in monitor.setPlan(plan) }
                #if os(tvOS)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake }
                .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
                #endif
                #if DEBUG
                .task { if demo != nil { await Demo.signalReady() } }
                #endif
    }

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
