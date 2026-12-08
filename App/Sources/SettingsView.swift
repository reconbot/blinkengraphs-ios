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

struct SettingsView: View {
    @AppStorage(Appearance.storageKey) private var appearance = SpecResources.defaults.appearance
    @AppStorage(Aggregate.storageKey) private var aggregate = SpecResources.defaults.graphAggregate
    @AppStorage(Aggregate.readoutStorageKey) private var readout = SpecResources.defaults.readoutAggregate
    @AppStorage(Monitor.measureCellularKey) private var measureCellular = false
    @AppStorage(ThemeStore.lightKey) private var lightTheme = SpecResources.defaults.theme.light
    @AppStorage(ThemeStore.darkKey) private var darkTheme = SpecResources.defaults.theme.dark
    @State private var importing = false
    @State private var refusal: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(palette.card)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System follows your iPhone's Light or Dark setting.")
                }
                themes
                Section {
                    Picker("Graphs show", selection: $aggregate) {
                        ForEach(Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(palette.card)
                } header: {
                    Text("Graphs show")
                } footer: {
                    Text("What each point of a graph shows when it covers several samples. p95 shows the slow tail a median hides.")
                }
                Section {
                    Picker("Numbers show", selection: $readout) {
                        ForEach(Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(palette.card)
                } header: {
                    Text("Numbers show")
                } footer: {
                    Text("The latency on each Probe's card, over its last \(SpecResources.defaults.history.recentWindowS) seconds. The Verdict always uses the median.")
                }
                Section {
                    Toggle("Measure cellular while on Wi-Fi", isOn: $measureCellular)
                        .listRowBackground(palette.card)
                } header: {
                    Text("Networks")
                } footer: {
                    // Estimated from packet counts (docs/research/multi-link-probing.md); a device reading replaces it.
                    Text("Compares your carrier with your Wi-Fi. It uses your data plan while the app is open; the HTTPS Probes use the most.")
                }
                Section {
                    NavigationLink("Probes") { ProbesView() }
                }
                .listRowBackground(palette.card)
                Section("About") {
                    LabeledContent("App", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
                    LabeledContent("Spec", value: SpecResources.specVersion)
                }
                .listRowBackground(palette.card)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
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

    /// The Light Theme and the Dark Theme, each from the Themes with that Appearance
    /// (spec tokens/README.md, "Themes"), and the user's own Theme files.
    @ViewBuilder private var themes: some View {
        let store = ThemeStore.shared
        Section {
            Picker("Light Theme", selection: $lightTheme) {
                ForEach(store.catalog.offered(.light)) { Text($0.name).tag($0.id) }
            }
            Picker("Dark Theme", selection: $darkTheme) {
                ForEach(store.catalog.offered(.dark)) { Text($0.name).tag($0.id) }
            }
            ForEach(store.added, id: \.self) { id in
                LabeledContent(store.catalog.theme(id).name, value: "Added")
            }
            .onDelete { offsets in offsets.map { store.added[$0] }.forEach { store.remove($0) } }
            Button("Add Theme…", systemImage: "plus.circle.fill") { importing = true }
        } header: {
            Text("Themes")
        } footer: {
            Text("Colors and how graphs are drawn. The Light Theme shows in the light Appearance, the Dark Theme in the dark one.")
        }
        .listRowBackground(palette.card)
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
