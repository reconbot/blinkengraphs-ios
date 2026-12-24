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

/// Apple TV: hold off the screen saver so the dashboard can be left up as a monitor. Settings → Display.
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

/// A Stepper on iOS; tvOS has none, so a menu of the same steps.
struct IntervalPicker: View {
    let title: (Int) -> String
    @Binding var ms: Int
    var range: ClosedRange<Int> = 500...10_000
    var step = 500

    var body: some View {
        #if os(tvOS)
        Picker("Interval", selection: $ms) {
            ForEach(Array(stride(from: range.lowerBound, through: range.upperBound, by: step)), id: \.self) { v in
                Text(title(v)).tag(v)
            }
        }
        .pickerStyle(.navigationLink)
        #else
        Stepper(title(ms), value: $ms, in: range, step: step)
        #endif
    }
}

extension View {
    /// A sheet on iOS; on tvOS a full-screen cover, since a tvOS sheet is a narrow card floating
    /// over the dashboard that truncated Settings' rows.
    func presented<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }

    func presented<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item, content: content)
        #else
        sheet(item: item, content: content)
        #endif
    }
}
