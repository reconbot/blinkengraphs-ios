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

/// One page: Look, then on Apple TV the Probes and on iPhone Debug, then the app itself.
/// Each setting is one labelled row; the earlier page gave each its own section and paragraph.
struct SettingsView: View {
    #if os(iOS)
    /// What Debug's reports describe.
    var dashboard: Dashboard
    #else
    /// Leaves Look out, so a screenshot shows the Probes; a List wouldn't scroll to them.
    var probesFirst = false
    #endif
    /// Apple TV: a Theme list to push once Settings is up, for its screenshot. Set as the
    /// path's initial value, the list never showed.
    var opening: Theme.ColorSet?
    @State private var path: [Theme.ColorSet] = []

    @AppStorage(Appearance.storageKey) private var appearance = SpecResources.defaults.appearance
    #if os(tvOS)
    @AppStorage(Aggregate.storageKey) private var aggregate = SpecResources.defaults.graphAggregate
    @AppStorage(Aggregate.readoutStorageKey) private var readout = SpecResources.defaults.readoutAggregate
    @AppStorage(ProbeConfigSetting.key) private var probes = ""
    @AppStorage(KeepAwake.key) private var keepAwake = KeepAwake.defaultOn
    @State private var editing: ProbeEdit?
    #endif
    @AppStorage(ThemeStore.lightKey) private var lightTheme = SpecResources.defaults.theme.light
    @AppStorage(ThemeStore.darkKey) private var darkTheme = SpecResources.defaults.theme.dark
    @State private var importing = false
    @State private var refusal: String?
    @State private var showingDeviceTests = false
    /// Read once: a SIM added while Settings is open shows next time.
    @State private var sims = DataSIM.shared.lines
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Group {
                    #if os(tvOS)
                    if !probesFirst {
                        Section {
                            NavigationLink { TargetList() } label: {
                                LabeledContent("Target", value: TargetStore.shared.target.name)
                            }
                        }
                        look
                    }
                    #else
                    look
                    #endif
                    #if os(tvOS)
                    ProbeSections(editing: $editing)
                    Section {
                        Toggle("Keep the screen on", isOn: $keepAwake)
                    } header: {
                        Text("Display")
                    } footer: {
                        Text("Leaves the dashboard up instead of the screen saver, so it can run as a monitor.")
                    }
                    #else
                    if sims.count > 1 {
                        Section {
                            ForEach(Array(sims.enumerated()), id: \.element) { i, id in
                                SIMNameField(id: id, number: i + 1, data: id == DataSIM.shared.id)
                            }
                        } header: {
                            Text("Cellular")
                        } footer: {
                            Text("iOS doesn't tell apps your carriers' names, so name each SIM here. Only the data SIM can be measured.")
                        }
                    }
                    DebugSection(dashboard: dashboard, showingSteps: $showingDeviceTests)
                    #endif
                    Section("App") {
                        LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
                        LabeledContent("Spec", value: SpecResources.specVersion)
                        #if os(tvOS)
                        NavigationLink("Privacy Policy") { PrivacyPolicyView() }
                        Button("Reset target, recents and Probes", role: .destructive) {
                            probes = ""
                            TargetStore.shared.reset()
                        }
                        .disabled(probes.isEmpty && TargetStore.shared.isDefault)
                        #else
                        Link("Privacy Policy", destination: PrivacyPolicy.url)
                        Button("Reset target, recents and Advanced", role: .destructive) { TargetStore.shared.reset() }
                            .disabled(TargetStore.shared.isDefault)
                        #endif
                    }
                }
                #if os(iOS)
                // tvOS keeps its own row fill: under a custom one its focus highlight drew stray bars.
                .listRowBackground(palette.card)
                #endif
            }
            #if os(iOS)
            .scrollContentBackground(.hidden)
            #endif
            .background(palette.background)
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            #if os(iOS)
            .toolbar {
                if !ThemeStore.shared.added.isEmpty { ToolbarItem(placement: .cancellationAction) { EditButton() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            #endif
            #if os(tvOS)
            .presented(item: $editing) { ProbeEditSheet(edit: $0) }
            .navigationDestination(for: Theme.ColorSet.self) { set in
                ThemeList(set: set, choice: set == .light ? $lightTheme : $darkTheme)
            }
            #endif
            #if os(iOS)
            // On the Form, not the Section: a List spreads a Section's modifiers over its rows, so a
            // sheet there had several presenters and closed as soon as it opened.
            .sheet(isPresented: $showingDeviceTests) { DeviceTestsSteps() }
            #endif
        }
        #if os(iOS)
        // tvOS has no Files app to pick a Theme file from.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            add(url)
        }
        #endif
        .alert("Theme not added", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(refusal ?? "")
        }
        .task {
            guard let opening else { return }
            try? await Task.sleep(for: .milliseconds(400))
            path = [opening]
        }
        .sensoryFeedback(.selection, trigger: appearance)
        #if os(tvOS)
        .sensoryFeedback(.selection, trigger: aggregate)
        .sensoryFeedback(.selection, trigger: readout)
        #endif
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
                .frame(maxWidth: Platform.isTV ? 640 : 220)
            }
            theme("Light Theme", $lightTheme, .light)
            theme("Dark Theme", $darkTheme, .dark)
            #if os(iOS)
            ForEach(store.added, id: \.self) { id in
                LabeledContent(store.catalog.theme(id).name, value: "Added")
            }
            .onDelete { offsets in offsets.map { store.added[$0] }.forEach { store.remove($0) } }
            Button("Add Theme…", systemImage: "plus") { importing = true }
            #else
            Picker("Graph values", selection: $aggregate) {
                ForEach(Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .listPickerOnTV()
            Picker("Card values", selection: $readout) {
                ForEach(Aggregate.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .listPickerOnTV()
            #endif
        } header: {
            Text("Look")
        } footer: {
            #if os(tvOS)
            Text("Graph values: what a point shows when it covers several samples. Card values: the latency on each Probe's card. The Verdict and the Path always use p95 of the last 10 seconds.")
            #endif
        }
    }

    /// A Theme choice with its colors beside it, as the Windows pane shows them.
    private func theme(_ title: String, _ choice: Binding<String>, _ set: Theme.ColorSet) -> some View {
        let catalog = ThemeStore.shared.catalog
        let chosen = catalog.theme(choice.wrappedValue)
        #if os(tvOS)
        // A pushed list of our own: the default tvOS picker opened a blank card on a device.
        return NavigationLink(value: set) {
            LabeledContent(title, value: chosen.name)
        }
        #else
        return LabeledContent(title) {
            HStack(spacing: 6) {
                Swatches(palette: Palette(tokens: chosen.colors(set), style: chosen.style))
                Picker(title, selection: choice) {
                    ForEach(catalog.offered(set)) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
            }
        }
        #endif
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

/// A name for one SIM, saved as it is typed. The numbers follow identifier order, which may not
/// match Settings' Primary and Secondary; the data SIM is marked so the person can tell which is which.
private struct SIMNameField: View {
    let id: String
    let number: Int
    let data: Bool
    @State private var name: String

    init(id: String, number: Int, data: Bool) {
        self.id = id
        self.number = number
        self.data = data
        _name = State(initialValue: SIMNames.all[id] ?? "")
    }

    var body: some View {
        LabeledContent {
            TextField("SIM \(number)", text: $name)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .onChange(of: name) { SIMNames.set(name, for: id) }
        } label: {
            HStack(spacing: 6) {
                Text("SIM \(number)")
                if data { Text("data").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

#if os(tvOS)
/// Apple TV: every Theme offered for one Appearance, with its colors; choosing one goes back.
private struct ThemeList: View {
    let set: Theme.ColorSet
    @Binding var choice: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        let catalog = ThemeStore.shared.catalog
        List(catalog.offered(set)) { theme in
            Button {
                choice = theme.id
                dismiss()
            } label: {
                HStack(spacing: 24) {
                    Swatches(palette: Palette(tokens: theme.colors(set), style: theme.style))
                        .scaleEffect(Platform.textScale)
                        .frame(width: 54 * Platform.textScale)
                    Text(theme.name)
                    Spacer()
                    if theme.id == choice { Image(systemName: "checkmark") }
                }
            }
        }
        .background(palette.background)
        .navigationTitle(set == .light ? "Light Theme" : "Dark Theme")
    }
}
#endif

extension View {
    /// tvOS: a pushed list, as the Theme rows are, rather than the default picker, which opened a
    /// blank card on a device.
    func listPickerOnTV() -> some View {
        #if os(tvOS)
        pickerStyle(.navigationLink)
        #else
        self
        #endif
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

#if os(iOS)
/// What a bug report needs: the report, saved crash and hang reports, and Device Tests, with one
/// tap to read the steps and start and one to copy the result (spec rules/device-tests.md).
struct DebugSection: View {
    let dashboard: Dashboard
    @Binding var showingSteps: Bool
    @AppStorage(FieldTest.activeKey) private var recording = false
    @State private var copied: String?
    /// Bumped by Clear diagnostics, so the saved reports are read again.
    @State private var cleared = 0

    var body: some View {
        Section {
            copy("Copy report", "doc.on.doc") { dashboard.report(redact: false) }
            copy("Copy redacted report", "eye.slash") { dashboard.report(redact: true) }
            ShareLink(item: dashboard.report(redact: false)) { Label("Share report", systemImage: "square.and.arrow.up") }
            // MetricKit hang and crash reports, for diagnosing a freeze (CrashReports).
            let _ = cleared
            let saved = CrashReports.saved
            if !saved.isEmpty {
                ShareLink(items: saved) { Label("Share diagnostics (\(saved.count))", systemImage: "waveform.path.ecg") }
                Button("Clear diagnostics", systemImage: "trash", role: .destructive) {
                    CrashReports.clear()
                    cleared += 1
                }
            }
            if recording {
                copy("Copy device test report", "stethoscope") { FieldTest.shared.report() }
                Button("Stop device tests", systemImage: "stop.circle", role: .destructive) { FieldTest.shared.stop() }
            } else {
                Button("Device tests…", systemImage: "stethoscope") { showingSteps = true }
            }
        } header: {
            Text("Debug")
        } footer: {
            Text(recording ? "Recording. Use the app as usual, then copy the report and paste it back with what you noticed."
                 : "Device tests record what the app meets in real use, on this device only, for a report you copy and paste back.")
        }
    }

    private func copy(_ title: String, _ symbol: String, _ text: @escaping () -> String) -> some View {
        Button(copied == title ? "Copied" : title, systemImage: symbol) {
            UIPasteboard.general.string = text()
            copied = title
        }
    }
}

/// The steps, and Start.
struct DeviceTestsSteps: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(FieldTest.instructions).padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Device tests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        FieldTest.shared.start()
                        dismiss()
                    }
                }
            }
        }
    }
}
#endif
