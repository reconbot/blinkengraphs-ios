import SwiftUI

/// Its content in a row, or in a column at the accessibility text sizes, where a name and its value each need the
/// whole width (ADR 0056).
struct Beside<Content: View>: View {
    var alignment = VerticalAlignment.center
    var spacing: CGFloat?
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

extension View {
    /// One line, or as many as it takes at the accessibility text sizes. Before `glowingToFit`, as `lineLimit` is.
    func oneLine() -> some View { modifier(OneLine()) }

    /// Never wrapped or cut, except at the accessibility text sizes, where in a monospaced Theme it made the page wider than the screen.
    func unbroken() -> some View { modifier(Unbroken()) }

    /// This wide, or as wide as it is at the accessibility text sizes.
    func column(_ width: CGFloat) -> some View { modifier(Column(width: width)) }

    /// A symbol beside text stops growing where it would cover the text or leave its button.
    func symbolSize() -> some View { dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
}

private struct OneLine: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View { content.lineLimit(size.isAccessibilitySize ? nil : 1) }
}

private struct Column: ViewModifier {
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View { content.frame(width: size.isAccessibilitySize ? nil : width, alignment: .leading) }
}

private struct Unbroken: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View { content.lineLimit(size.isAccessibilitySize ? nil : 1).fixedSize(horizontal: !size.isAccessibilitySize, vertical: true) }
}
