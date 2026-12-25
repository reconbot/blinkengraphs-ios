import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI

extension Role {
    /// What Settings calls a Diagnostics member.
    var title: String {
        switch self {
        case .gateway: "Gateway"
        case .icmpIP4: "Internet ICMP, IPv4"
        case .icmpIP6: "Internet ICMP, IPv6"
        case .httpsIP4: "Internet HTTPS, IPv4"
        case .httpsIP6: "Internet HTTPS, IPv6"
        case .traceIP4: "Hop Trace, IPv4"
        case .traceIP6: "Hop Trace, IPv6"
        case .systemDNS: "System DNS"
        case .directDNS: "Direct DNS"
        case .captivePortal: "Captive portal"
        case .publicIP4: "Public Address, IPv4"
        case .publicIP6: "Public Address, IPv6"
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .net: "Network"
        }
    }
}

/// Which Probe Settings is editing.
enum ProbeEdit: Identifiable {
    case member(Role)
    /// A group's row, or a new one when `row` is nil.
    case probe(group: Int, row: Int?)

    var id: String {
        switch self {
        case .member(let role): role.rawValue
        case .probe(let group, let row): "\(group).\(row.map(String.init) ?? "new")"
        }
    }
}

/// The Network part of Settings: Diagnostics, whose members are fixed, and the user's Probe
/// Groups (spec rules/probe-group.md). Sections of the Settings form, laid out as the Windows
/// Settings pane is: every Probe on the page, each with its switch.
struct ProbeSections: View {
    @AppStorage(ProbeConfigSetting.key) private var stored = ""
    @Binding var editing: ProbeEdit?

    private var config: ProbeConfig { ProbeConfigSetting.decode(stored) }

    var body: some View {
        let config = self.config
        Section {
            Toggle("On", isOn: binding(\.diagnostics.enabled))
            if config.diagnostics.enabled {
                IntervalPicker(title: { "Every \(seconds($0))" }, ms: binding(\.diagnostics.intervalMs))
                ForEach(Array(config.diagnostics.members.enumerated()), id: \.offset) { i, member in
                    // iOS runs no local Probes (ADR 0014), so those members aren't listed.
                    if !member.role.isLocal {
                        ProbeRow(title: member.role.title, entry: member.entry, isOn: on(\.diagnostics.members[i].entry)) {
                            editing = .member(member.role)
                        }
                    }
                }
            }
        } header: {
            Text("Diagnostics")
        } footer: {
            Text("The Probes the Verdict reads. Select one to change its URL. With Diagnostics off there is no Verdict.")
        }
        ForEach(Array(config.groups.enumerated()), id: \.offset) { g, group in
            Section {
                Toggle("Enabled", isOn: binding(\.groups[g].enabled))
                IntervalPicker(title: { "Every \(seconds($0))" }, ms: binding(\.groups[g].intervalMs))
                ForEach(Array(group.probes.enumerated()), id: \.offset) { i, entry in
                    ProbeRow(title: entry.name, entry: entry, isOn: on(\.groups[g].probes[i])) {
                        editing = .probe(group: g, row: i)
                    }
                    #if os(tvOS)
                    // No swipe or Edit mode on tvOS: a long press on the row deletes or moves it.
                    .contextMenu {
                        if i > 0 {
                            Button("Move up", systemImage: "arrow.up") { update { $0.groups[g].probes.swapAt(i, i - 1) } }
                        }
                        if i < group.probes.count - 1 {
                            Button("Move down", systemImage: "arrow.down") { update { $0.groups[g].probes.swapAt(i, i + 1) } }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { update { _ = $0.groups[g].probes.remove(at: i) } }
                    }
                    #endif
                }
                #if os(iOS)
                .onDelete { offsets in update { $0.groups[g].probes.remove(atOffsets: offsets) } }
                .onMove { from, to in update { $0.groups[g].probes.move(fromOffsets: from, toOffset: to) } }
                #endif
                Button("Add Probe", systemImage: "plus") { editing = .probe(group: g, row: nil) }
            } header: {
                Text("Probe Group · \(group.name)")
            } footer: {
                Text("Your own Probes, as URLs such as tcp://example.com:22 or https://example.com/. The Verdict reads only Diagnostics.")
            }
        }
    }

    private func update(_ change: (inout ProbeConfig) -> Void) {
        var c = config
        change(&c)
        stored = ProbeConfigSetting.encode(c)
    }

    private func binding<T>(_ key: WritableKeyPath<ProbeConfig, T>) -> Binding<T> {
        Binding(get: { config[keyPath: key] }, set: { v in update { $0[keyPath: key] = v } })
    }

    /// A Probe's switch: off is stored, on is the default (spec rules/probe.md, "Options").
    private func on(_ entry: WritableKeyPath<ProbeConfig, ProbeEntry>) -> Binding<Bool> {
        Binding(get: { config[keyPath: entry].isOn }, set: { v in update { $0[keyPath: entry].enabled = v ? nil : false } })
    }

    private func seconds(_ ms: Int) -> String {
        ms % 1000 == 0 ? "\(ms / 1000) s" : String(format: "%.1f s", Double(ms) / 1000)
    }
}

/// One Probe in Settings: what it is, its URL, and its switch. Tapping the text edits it.
private struct ProbeRow: View {
    let title: String
    let entry: ProbeEntry
    @Binding var isOn: Bool
    let edit: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            // Plain, so the row's tap is the button's alone and the switch keeps its own.
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).foregroundStyle(isOn ? palette.text : palette.textWeak)
                        .lineLimit(1).truncationMode(.middle)
                    Text(entry.url.url).font(.caption.monospaced()).foregroundStyle(palette.textWeak)
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Toggle(title, isOn: $isOn).labelsHidden()
        }
    }
}

/// The editor for the Probe Settings is editing; saving writes the stored config.
struct ProbeEditSheet: View {
    let edit: ProbeEdit
    @AppStorage(ProbeConfigSetting.key) private var stored = ""

    var body: some View {
        let config = ProbeConfigSetting.decode(stored)
        switch edit {
        case .member(let role):
            ProbeEditor(title: role.title, entry: config.diagnostics.member(role)?.entry, role: role) { entry in
                update { c in
                    if let i = c.diagnostics.members.firstIndex(where: { $0.role == role }) { c.diagnostics.members[i].entry = entry }
                }
            }
        case .probe(let g, let row):
            ProbeEditor(title: row == nil ? "New Probe" : "Probe", entry: row.map { config.groups[g].probes[$0] },
                        others: others(in: config.groups[g], than: row)) { entry in
                update { c in
                    if let row { c.groups[g].probes[row] = entry } else { c.groups[g].probes.append(entry) }
                }
            }
        }
    }

    /// The group's other rows by URL, which the editor refuses, naming the row
    /// (spec rules/probe-group.md, "User groups").
    private func others(in group: ProbeGroup, than row: Int?) -> [Probe: Int] {
        var out: [Probe: Int] = [:]
        for (i, entry) in group.probes.enumerated() where i != row && out[entry.url] == nil { out[entry.url] = i }
        return out
    }

    private func update(_ change: (inout ProbeConfig) -> Void) {
        var c = ProbeConfigSetting.decode(stored)
        change(&c)
        stored = ProbeConfigSetting.encode(c)
    }
}

/// One Probe: its URL, and the options that sit outside it (spec rules/probe.md, "Options").
struct ProbeEditor: View {
    let title: String
    /// A Diagnostics member's role, which fixes its scheme and family; nil for a group's Probe.
    let role: Role?
    /// The URLs the group's other rows list, by row.
    let others: [Probe: Int]
    let save: (ProbeEntry) -> Void
    private let original: ProbeEntry?
    @State private var url: String
    @State private var label: String
    @State private var enabled: Bool
    @State private var graphed: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    /// `draft` prefills the URL of a new Probe.
    init(title: String, entry: ProbeEntry?, role: Role? = nil, others: [Probe: Int] = [:], draft: String = "",
         save: @escaping (ProbeEntry) -> Void) {
        self.title = title
        self.role = role
        self.others = others
        self.save = save
        original = entry
        _url = State(initialValue: entry?.url.url ?? draft)
        _label = State(initialValue: entry?.label ?? "")
        _enabled = State(initialValue: entry?.isOn ?? true)
        _graphed = State(initialValue: entry?.graphed.contains(Probe.latency) ?? true)
    }

    private enum Check {
        case ok(Probe)
        case empty
        case refused(String)
    }

    private var text: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var check: Check {
        if text.isEmpty { return .empty }
        guard var probe = SpecResources.defaults.probe(text) else {
            return .refused(suggestions.isEmpty ? "Not a Probe URL." : "Choose a kind of Probe for this host.")
        }
        if let role {
            guard let accepted = role.accepting(probe) else { return .refused(takes(role)) }
            probe = accepted
        }
        guard SpecResources.supports(probe) else { return .refused(unsupported(probe)) }
        if let row = others[probe] { return .refused("Row \(row + 1) already lists it.") }
        return .ok(probe)
    }

    private var probe: Probe? {
        if case .ok(let probe) = check { probe } else { nil }
    }

    /// What a member's role holds fixed: its scheme, and its family where the role names one.
    private func takes(_ role: Role) -> String {
        let scheme = SpecResources.defaults.diagnostics.member(role)?.entry.url.scheme.rawValue ?? "its"
        let family = switch role.family {
        case .ip4: " with an IPv4 host"
        case .ip6: " with an IPv6 host"
        default: ""
        }
        return "\(role.title) takes a \(scheme):// URL\(family), with no via."
    }

    /// Why iOS and tvOS can't run a Probe the spec allows (ADR 0014).
    private func unsupported(_ probe: Probe) -> String {
        if probe.scheme.isLocal { return "\(Platform.name) doesn't let an app read this." }
        if !SpecResources.takesVia(probe) {
            if probe.scheme == .public { return "A Public Address is looked up on the default route." }
            return "via is \(Platform.adapters.map(\.rawValue).formatted(.list(type: .or))) on \(Platform.name)."
        }
        if probe.traceTCPPort != nil { return "On \(Platform.name) a Hop Trace uses ICMP." }
        return "This DNS record type isn't supported."
    }

    /// A bare host as each kind of Probe, offered while the text isn't a URL yet.
    private var suggestions: [String] {
        guard role == nil, !text.isEmpty, !text.contains("://"), !text.contains("/") else { return [] }
        let host = text.contains(":") && !text.hasPrefix("[") ? "[\(text)]" : text
        return ["icmp://\(host)", "https://\(host)/", "tcp://\(host):443", "dns://\(host)", "trace://\(host)"]
            .filter { SpecResources.defaults.probe($0).map(SpecResources.supports) == true }
    }

    /// What the URL's `via` says; the picker rewrites the URL, so the two can't disagree.
    private var adapter: Binding<String> {
        Binding(get: { probe?.via ?? "auto" }, set: { if let p = probe { url = p.with(via: $0).url } })
    }

    /// A member runs where Diagnostics does, on the default route (ADR 0014).
    private var takesAdapter: Bool { role == nil && probe.map { $0.scheme != .public } == true }

    /// Whether this scheme's latency can be graphed: a Hop Trace and a Public Address have cards of their own.
    private var graphable: Bool {
        guard let scheme = probe?.scheme else { return false }
        return [.icmp, .tcp, .dns, .http, .https].contains(scheme)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("icmp://1.1.1.1", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) { url = suggestion }
                            #if os(iOS)
                            // tvOS rows keep the system's colors, which a Theme's text color can vanish against.
                            .foregroundStyle(palette.text)
                            #endif
                    }
                } header: {
                    Text("URL")
                } footer: {
                    if case .refused(let why) = check {
                        Text(why).foregroundStyle(palette.severity(.crit))
                    } else if role == nil {
                        Text("icmp://host, tcp://host:port, dns://host, https://host/path or trace://host. A host is an address, a name, or gateway.")
                    }
                }
                if takesAdapter {
                    Section {
                        Picker("Connection", selection: adapter) {
                            Text("Automatic").tag("auto")
                            ForEach(Platform.adapters, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                        }
                    } footer: {
                        switch probe?.via {
                        case nil: Text("Follows the connection your traffic uses.")
                        case LinkKind.cellular.rawValue?: Text("Runs on Cellular alone, even while on Wi-Fi, and uses your data plan.")
                        case let via?: Text("Runs on \(via) alone, and waits while it isn't connected.")
                        }
                    }
                }
                Section {
                    TextField(probe.map { ProbeEntry(url: $0).name } ?? "Label", text: $label)
                    Toggle("Measure", isOn: $enabled)
                    if graphable { Toggle("Show on the Latency graph", isOn: $graphed) }
                } header: {
                    Text("Options")
                }
            }
            #if os(tvOS)
            // Without it the editor drew dark-mode text over a light window.
            .background(palette.background.ignoresSafeArea())
            #endif
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: commit).disabled(probe == nil)
                }
            }
        }
    }

    private func commit() {
        guard let probe else { return }
        var entry = original ?? ProbeEntry(url: probe)
        entry.url = probe
        entry.label = label.trimmingCharacters(in: .whitespaces).nonEmpty
        entry.enabled = enabled ? nil : false
        if graphable {
            // Nil keeps the scheme's default (spec rules/probe.md, "Options").
            let wanted = graphed ? [Probe.latency, Probe.loss] : []
            entry.graph = wanted == ProbeEntry(url: probe).graphed ? nil : wanted
        }
        save(entry)
        dismiss()
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
