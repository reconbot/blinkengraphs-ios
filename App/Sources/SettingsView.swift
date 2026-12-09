import BlinkengraphsCore
import SwiftUI
import UniformTypeIdentifiers

extension Appearance {
    /// The key Settings stores the choice under; also settable at launch (`-appearance dark`).
    static let storageKey = "appearance"

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension Aggregate {
    static let storageKey = "graphAggregate"
    static let readoutStorageKey = "readoutAggregate"

    var label: String {
        switch self {
        case .p50: "p50"
        case .p95: "p95"
        case .p99: "p99"
        case .avg: "avg"
        case .max: "max"
        }
    }
}

/// One page, grouped as the Windows Settings pane is: Look, the Probes, then the app itself.
/// Each setting is one labelled row; the earlier page gave each its own section and paragraph.
struct SettingsView: View {
    /// A row to open on (`ProbeSections.anchor`), for screenshots.
    var scrollTo: String?

    @AppStorage(Appearance.storageKey) private var appearance = SpecResources.defaults.appearance
    @AppStorage(Aggregate.storageKey) private var aggregate = SpecResources.defaults.graphAggregate
    @AppStorage(Aggregate.readoutStorageKey) private var readout = SpecResources.defaults.readoutAggregate
    @AppStorage(Monitor.measureCellularKey) private var measureCellular = false
    @AppStorage(ThemeStore.lightKey) private var lightTheme = SpecResources.defaults.theme.light
    @AppStorage(ThemeStore.darkKey) private var darkTheme = SpecResources.defaults.theme.dark
    @AppStorage(ProbeConfigSetting.key) private var probes = ""
    @State private var importing = false
    @State private var refusal: String?
    @State private var editing: ProbeEdit?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Group {
                        look
                        ProbeSections(editing: $editing)
                        Section {
                            Toggle("Measure cellular while on Wi-Fi", isOn: $measureCellular)
                        } header: {
                            Text("Cellular")
                        } footer: {
                            // Estimated from packet counts (docs/research/multi-link-probing.md); a device reading replaces it.
                            Text("Compares your carrier with your Wi-Fi. Uses your data plan while the app is open; the HTTPS Probes use the most.")
                        }
                        Section("App") {
                            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
                            LabeledContent("Spec", value: SpecResources.specVersion)
                            Button("Reset Probes to defaults", role: .destructive) { probes = "" }
                                .disabled(probes.isEmpty)
                        }
                    }
                    .listRowBackground(palette.card)
                }
                .scrollContentBackground(.hidden)
                .background(palette.background)
                .task {
                    guard let scrollTo else { return }
                    // The form lays out after it appears; scrolling at once does nothing.
                    try? await Task.sleep(for: .milliseconds(200))
                    proxy.scrollTo(scrollTo, anchor: .top)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { ProbeEditSheet(edit: $0) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            add(url)
        }
        .alert("Theme not added", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(refusal ?? "")
        }
        .sensoryFeedback(.selection, trigger: appearance)
        .sensoryFeedback(.selection, trigger: aggregate)
        .sensoryFeedback(.selection, trigger: readout)
    }

    /// Appearance, the Light Theme and the Dark Theme, each from the Themes with that Appearance
    /// (spec tokens/README.md, "Themes"), the user's own Theme files, and what the numbers show.
    @ViewBuilder private var look: some View {
        let store = ThemeStore.shared
        Section {
            LabeledContent("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 220)
            }
            theme("Light Theme", $lightTheme, .light)
            theme("Dark Theme", $darkTheme, .dark)
            ForEach(store.added, id: \.self) { id in
                LabeledContent(store.catalog.theme(id).name, value: "Added")
            }
            .onDelete { offsets in offsets.map { store.added[$0] }.forEach { store.remove($0) } }
            Button("Add Theme…", systemImage: "plus") { importing = true }
            Picker("Graph values", selection: $aggregate) {
                ForEach(Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Card values", selection: $readout) {
                ForEach(Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        } header: {
            Text("Look")
        } footer: {
            Text("Graph values: what a point shows when it covers several samples. Card values: the latency on each Probe's card. The Verdict always uses the median.")
        }
    }

    /// A Theme choice with its colors beside it, as the Windows pane shows them.
    private func theme(_ title: String, _ choice: Binding<String>, _ set: Theme.ColorSet) -> some View {
        let catalog = ThemeStore.shared.catalog
        let chosen = catalog.theme(choice.wrappedValue)
        return LabeledContent(title) {
            HStack(spacing: 6) {
                Swatches(palette: Palette(tokens: chosen.colors(set), style: chosen.style))
                Picker(title, selection: choice) {
                    ForEach(catalog.offered(set)) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
            }
        }
    }

    private func add(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try ThemeStore.shared.add(Data(contentsOf: url))
        } catch Theme.Refusal.shippedID(let id) {
            refusal = "A built-in Theme is already called \(id)."
        } catch Theme.Refusal.noColors {
            refusal = "The file has neither a dark nor a light color set."
        } catch {
            refusal = "Not a blinkengraphs Theme file, or a format this version doesn't know."
        }
    }
}

/// A Theme at a glance: its background, accent and four Section colors.
private struct Swatches: View {
    let palette: Palette

    var body: some View {
        let colors = [palette.background, palette.accent] + ["cpu", "memory", "network", "latency"].map { palette.color("color.section.\($0)") }
        HStack(spacing: 0) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                Rectangle().fill(color).frame(width: 9, height: 14)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.gray.opacity(0.4), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}
