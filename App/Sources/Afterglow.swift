import SwiftUI

/// On a tube, what `value` showed before lingers over the new and fades, as phosphor does; on a flat
/// Theme it is `content` alone. A shader can't do this: SwiftUI gives one no frame but the current one
/// (ADR 0048).
struct Afterglow<Value: Equatable, Content: View>: View {
    let value: Value
    var alignment = Alignment.topLeading
    @ViewBuilder let content: (Value) -> Content
    @Environment(\.tube) private var tube
    @State private var old: Value?
    /// Counts the changes, so each starts its own fade.
    @State private var change = 0

    var body: some View {
        content(value)
            .overlay(alignment: alignment) {
                if let tube, let old {
                    Fading(from: 0.6 * tube.strength) { content(old) }.id(change)
                }
            }
            .onChange(of: value) { before, _ in
                old = before
                change += 1
            }
    }
}

private struct Fading<Content: View>: View {
    let from: Double
    @ViewBuilder let content: Content
    @State private var faded = false

    var body: some View {
        content
            .opacity(faded ? 0 : from)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                // Most of it goes at once, so the new number reads, and the rest trails off.
                withAnimation(.timingCurve(0.1, 0.6, 0.3, 1, duration: 1.5)) { faded = true }
            }
    }
}
