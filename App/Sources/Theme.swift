import BlinkengraphsCore
import Observation
import SwiftUI

/// The colors and Style drawn now: those of the Light Theme in the light Appearance, of the Dark
/// Theme in the dark one (spec tokens/README.md, "Themes").
struct Palette: Sendable {
    var tokens: Tokens
    var style: Theme.Style
    /// Apple TV: the built-in dark Theme on black (ADR 0042).
    var onBlack = false
    /// How much wider the glow spreads on a picture tube (`Tube`).
    var bloom = 1.0
    /// Increase Contrast is on in Settings > Accessibility: text and lines are at least 4.5:1.
    var highContrast = false

    func color(_ path: String) -> Color {
        guard let c = tokens.color(path) else { return .primary }
        guard highContrast, !Self.behind.contains(path) else { return Color(red: c.r, green: c.g, blue: c.b) }
        let backs = ["background", "card"].compactMap { tokens.color("color.surface.\($0)") }.map { (r: $0.r, g: $0.g, b: $0.b) }
        let read = Contrast.readable((c.r, c.g, c.b), on: backs)
        return Color(red: read.r, green: read.g, blue: read.b)
    }

    /// What text stands on, or is paired with it: moved alone, they would lose contrast.
    private static let behind: Set = ["color.surface.background", "color.surface.card", "color.surface.card-edge",
                                      "color.surface.accent", "color.surface.accent-text"]

    func severity(_ s: Severity) -> Color { color("color.severity.\(s.rawValue.lowercased())") }

    var background: Color { surface("background", onBlack: 0) }
    var card: Color { surface("card", onBlack: 0.55) }
    var cardEdge: Color { surface("card-edge", onBlack: 0.8) }

    private func surface(_ name: String, onBlack scale: Double) -> Color {
        guard onBlack, let c = tokens.color("color.surface.\(name)") else { return color("color.surface.\(name)") }
        return Color(red: c.r * scale, green: c.g * scale, blue: c.b * scale)
    }

    var text: Color { color("color.surface.text") }
    var textWeak: Color { color("color.surface.text-weak") }
    /// The selected range and network, with `accentText` on it.
    var accent: Color { color("color.surface.accent") }
    var accentText: Color { color("color.surface.accent-text") }
    var loss: Color { color("color.loss") }

    /// One color per scheduled Probe, in schedule order; borrowed from the Section colors. The
    /// default Diagnostics schedule ten Probes, so past the six Sections come halfway blends of
    /// two, picked so the DNS and Captive-portal cards (slots 7 to 9) don't repeat a line's color.
    func series(_ index: Int) -> Color {
        let order = ["network", "latency", "upload", "memory", "disk", "cpu"]
        let blends = [("upload", "disk"), ("cpu", "cpu"), ("latency", "upload"), ("memory", "cpu"),
                      ("network", "memory"), ("latency", "memory")]
        let i = index % (order.count + blends.count)
        if i < order.count { return color("color.section.\(order[i])") }
        let (a, b) = blends[i - order.count]
        guard let x = tokens.color("color.section.\(a)"), let y = tokens.color("color.section.\(b)") else {
            return color("color.section.\(a)")
        }
        return Color(red: (x.r + y.r) / 2, green: (x.g + y.g) / 2, blue: (x.b + y.b) / 2)
    }

    /// The spec's corner radius is sized for the desktop Panel's small cards; these are three
    /// times as wide (ADR 0014).
    var cardRadius: CGFloat { min(style.cornerRadius * 3, 28) }
    var borderWidth: CGFloat { style.borderWidth }
    /// Graph lines, a third wider than on the desktop for the same reason.
    var lineWidth: CGFloat { style.lineWidth * 4 / 3 }
    var glow: Double { style.glow * Platform.textScale * bloom }
    var textGlow: Double { style.textGlow * Platform.textScale * bloom }
    var design: Font.Design { style.monospace ? .monospaced : .rounded }

    /// The dash pattern of a Section's graph line.
    func dash(_ section: String) -> [CGFloat] {
        switch style.stroke(section) {
        case .solid: []
        case .dashed: [6, 4]
        case .dotted: [1, 4]
        }
    }
}

/// The ratio WCAG and Apple's Human Interface Guidelines ask of text
/// (https://developer.apple.com/design/human-interface-guidelines/accessibility).
enum Contrast {
    typealias RGB = (r: Double, g: Double, b: Double)
    static let least = 4.5

    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// `color`, moved toward black or white only as far as it takes to read on every one of `backs`.
    static func readable(_ color: RGB, on backs: [RGB]) -> RGB {
        guard !backs.isEmpty else { return color }
        func worst(_ c: RGB) -> Double { backs.map { ratio(c, $0) }.min() ?? 0 }
        let end: RGB = worst((0, 0, 0)) > worst((1, 1, 1)) ? (0, 0, 0) : (1, 1, 1)
        for step in 0...20 {
            let t = Double(step) / 20
            let c: RGB = (color.r + (end.r - color.r) * t, color.g + (end.g - color.g) * t, color.b + (end.b - color.b) * t)
            if worst(c) >= least { return c }
        }
        return end
    }

    private static func luminance(_ c: RGB) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }
}

extension EnvironmentValues {
    @Entry var palette = Palette(tokens: SpecResources.theme.colors(.dark), style: SpecResources.theme.style)
}

/// The Themes on offer: blinkengraphs, the shipped ones, and those the user added, kept as files
/// in Application Support/themes.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()
    static let lightKey = "themeLight"
    static let darkKey = "themeDark"

    private var library: ThemeLibrary

    var catalog: ThemeCatalog { library.catalog }
    /// The user's own Themes, by id.
    var added: [String] { library.added }

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        library = ThemeLibrary(base: SpecResources.theme, shipped: SpecResources.shippedThemes,
                               directory: support.appendingPathComponent("themes", isDirectory: true))
    }

    /// Adds a Theme file; one the spec's rules refuse throws `Theme.Refusal`.
    func add(_ file: Data) throws { try library.add(file) }

    /// A setting still naming the removed Theme draws blinkengraphs.
    func remove(_ id: String) { library.remove(id) }
}

/// Draws its content in the chosen Themes: the root of every window.
struct Themed<Content: View>: View {
    @AppStorage(ThemeStore.lightKey) private var light = SpecResources.defaults.theme.light
    @AppStorage(ThemeStore.darkKey) private var dark = SpecResources.defaults.theme.dark
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let set: Theme.ColorSet = scheme == .dark ? .dark : .light
        let theme = ThemeStore.shared.catalog.theme(set == .light ? light : dark)
        let onBlack = Platform.isTV && set == .dark && theme.id == Theme.builtIn
        let palette = Palette(tokens: theme.colors(set), style: theme.style, onBlack: onBlack, bloom: Tube.bloom(theme.style.crt),
                              highContrast: contrast == .increased)
        content
            .fontDesign(theme.style.monospace ? .monospaced : nil)
            .textRenderer(GlowingText(radius: palette.textGlow))
            .modifier(CRTScreen(strength: theme.style.crt))
            .environment(\.palette, palette)
    }
}
