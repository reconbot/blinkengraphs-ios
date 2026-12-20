import BlinkengraphsCore
import Observation
import SwiftUI

/// The colors and Style drawn now: those of the Light Theme in the light Appearance, of the Dark
/// Theme in the dark one (spec tokens/README.md, "Themes").
struct Palette: Sendable {
    var tokens: Tokens
    var style: Theme.Style

    func color(_ path: String) -> Color {
        guard let c = tokens.color(path) else { return .primary }
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    func severity(_ s: Severity) -> Color { color("color.severity.\(s.rawValue.lowercased())") }

    var background: Color { color("color.surface.background") }
    var card: Color { color("color.surface.card") }
    var cardEdge: Color { color("color.surface.card-edge") }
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

    private(set) var catalog: ThemeCatalog
    /// The user's own Themes, by id.
    private(set) var added: [String] = []

    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("themes", isDirectory: true)
    }

    private init() {
        catalog = ThemeCatalog(base: SpecResources.theme, shipped: SpecResources.shippedThemes)
        reload()
    }

    private func reload() {
        var catalog = ThemeCatalog(base: SpecResources.theme, shipped: SpecResources.shippedThemes)
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        var added: [String] = []
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if let data = try? Data(contentsOf: url), let theme = try? catalog.add(data) { added.append(theme.id) }
        }
        self.catalog = catalog
        self.added = added
    }

    /// Adds a Theme file the user picked; a file the spec's rules refuse throws `Theme.Refusal`.
    @discardableResult
    func add(_ file: Data) throws -> Theme {
        let theme = try catalog.add(file)
        // The id names the file, so it must be a plain file name.
        guard theme.id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            reload()
            throw Theme.Refusal.format
        }
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try file.write(to: Self.directory.appendingPathComponent("\(theme.id).tokens.json"), options: .atomic)
        reload()
        return theme
    }

    /// A setting still naming the removed Theme draws blinkengraphs.
    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent("\(id).tokens.json"))
        reload()
    }
}

/// Draws its content in the chosen Themes: the root of every window.
struct Themed<Content: View>: View {
    @AppStorage(ThemeStore.lightKey) private var light = SpecResources.defaults.theme.light
    @AppStorage(ThemeStore.darkKey) private var dark = SpecResources.defaults.theme.dark
    @Environment(\.colorScheme) private var scheme
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let set: Theme.ColorSet = scheme == .dark ? .dark : .light
        let theme = ThemeStore.shared.catalog.theme(set == .light ? light : dark)
        content
            .environment(\.palette, Palette(tokens: theme.colors(set), style: theme.style))
            .fontDesign(theme.style.monospace ? .monospaced : nil)
    }
}
