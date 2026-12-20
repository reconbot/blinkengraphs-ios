import SwiftUI

/// What differs between the iPhone and Apple TV builds of the one target (ADR 0023).
enum Platform {
    #if os(tvOS)
    static let name = "tvOS"
    static let isTV = true
    #else
    static let name = "iOS"
    static let isTV = false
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
        Picker(title(ms), selection: $ms) {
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
