import BlinkengraphsNet
import SwiftUI

/// What differs between the iPhone and Apple TV builds of the one target (ADR 0023).
enum Platform {
    #if os(tvOS)
    static let name = "tvOS"
    static let isTV = true
    /// tvOS text styles are about 1.9 times iOS's, so fixed widths that fit a phone's caption scale by it.
    static let textScale: CGFloat = 1.9
    /// The adapters a Probe can be set to (spec rules/probe.md, "via").
    static let adapters: [LinkKind] = [.wifi, .wired]
    /// The Path's first stop (spec rules/path.md).
    static var deviceName: String { "Apple TV" }
    #else
    static let name = "iOS"
    static let isTV = false
    static let textScale: CGFloat = 1
    static let adapters: [LinkKind] = [.wifi, .cellular, .wired]
    @MainActor static var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    #endif
}

/// Apple TV: hold off the screen saver so the app can be left up as a monitor. Settings → Display.
enum KeepAwake {
    static let key = "keepAwake"
    static let defaultOn = true
}

extension View {
    /// tvOS has no inline title mode: its titles sit above the content.
    func inlineNavigationTitle() -> some View {
        #if os(tvOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
