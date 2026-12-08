import BlinkengraphsCore
import SwiftUI

extension Role {
    /// What Settings calls a Diagnostics member.
    var title: String {
        switch self {
        case .gateway: "Gateway"
        case .icmpIP4: "Ping, IPv4"
        case .icmpIP6: "Ping, IPv6"
        case .httpsIP4: "HTTPS, IPv4"
        case .httpsIP6: "HTTPS, IPv6"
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

/// Settings → Probes: Diagnostics, whose members are fixed, and the user's Probe Groups
/// (spec rules/probe-group.md).
struct ProbesView: View {
    enum Edit: Identifiable {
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

    @AppStorage(ProbeConfigSetting.key) private var stored = ""
    @Environment(\.palette) private var palette
    @State private var editing: Edit?

    private var config: ProbeConfig { ProbeConfigSetting.decode(stored) }

    var body: some View {
        let config = self.config
        Form {
            Section {
                Toggle("Diagnostics", isOn: binding(\.diagnostics.enabled))
                if config.diagnostics.enabled {
                    Stepper("Every \(seconds(config.diagnostics.intervalMs))", value: binding(\.diagnostics.intervalMs),
                            in: 500...10_000, step: 500)
                    // iOS runs no local Probes (ADR 0014), so those members aren't listed.
                    ForEach(config.diagnostics.members.filter { !$0.role.isLocal }) { member in
                        Button { editing = .member(member.role) } label: {
                            EntryLabel(title: member.role.title, entry: member.entry)
                        }
                        .foregroundStyle(palette.text)
                    }
                }
            } footer: {
                Text("The Probes the Verdict reads. Each can be changed or switched off, not removed. With Diagnostics off there is no Verdict.")
            }
            .listRowBackground(palette.card)
            ForEach(Array(config.groups.enumerated()), id: \.offset) { g, group in
                Section {
                    Toggle("Measure", isOn: binding(\.groups[g].enabled))
                    Stepper("Every \(seconds(group.intervalMs))", value: binding(\.groups[g].intervalMs), in: 500...10_000, step: 500)
                    ForEach(Array(group.probes.enumerated()), id: \.offset) { i, entry in
                        Button { editing = .probe(group: g, row: i) } label: {
                            EntryLabel(title: entry.name, entry: entry)
                        }
                        .foregroundStyle(palette.text)
                    }
                    .onDelete { offsets in update { $0.groups[g].probes.remove(atOffsets: offsets) } }
                    .onMove { from, to in update { $0.groups[g].probes.move(fromOffsets: from, toOffset: to) } }
                    Button("Add Probe", systemImage: "plus.circle.fill") { editing = .probe(group: g, row: nil) }
                } header: {
                    Text(group.name)
                } footer: {
                    Text("Your own Probes, each a URL: icmp, tcp, dns, http, https or trace. Names are looked up again every 60 seconds.")
                }
                .listRowBackground(palette.card)
            }
            Section {
                Button("Reset to defaults", role: .destructive) { stored = "" }
                    .disabled(stored.isEmpty)
            }
            .listRowBackground(palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .navigationTitle("Probes")
        .toolbar { EditButton() }
        .sheet(item: $editing) { edit in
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
    }

    /// The group's other rows by URL, which the editor refuses, naming the row
    /// (spec rules/probe-group.md, "User groups").
    private func others(in group: ProbeGroup, than row: Int?) -> [Probe: Int] {
        var out: [Probe: Int] = [:]
        for (i, entry) in group.probes.enumerated() where i != row && out[entry.url] == nil { out[entry.url] = i }
        return out
    }

    private func update(_ change: (inout ProbeConfig) -> Void) {
        var c = config
        change(&c)
        stored = ProbeConfigSetting.encode(c)
    }

    private func binding<T>(_ key: WritableKeyPath<ProbeConfig, T>) -> Binding<T> {
        Binding(get: { config[keyPath: key] }, set: { v in update { $0[keyPath: key] = v } })
    }

    private func seconds(_ ms: Int) -> String {
        ms % 1000 == 0 ? "\(ms / 1000) s" : String(format: "%.1f s", Double(ms) / 1000)
    }
}

private struct EntryLabel: View {
    let title: String
    let entry: ProbeEntry
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(entry.url.url).font(.caption).foregroundStyle(palette.textWeak).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if !entry.isOn { Text("Off").font(.caption).foregroundStyle(palette.textWeak) }
        }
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

    /// Why iOS can't run a Probe the spec allows (ADR 0014).
    private func unsupported(_ probe: Probe) -> String {
        if probe.scheme.isLocal { return "iOS doesn't let an app read this." }
        if probe.via != nil { return "On iOS every Probe follows the default route; via isn't supported." }
        if probe.traceTCPPort != nil { return "On iOS a Hop Trace uses ICMP." }
        return "This DNS record type isn't supported."
    }

    /// A bare host as each kind of Probe, offered while the text isn't a URL yet.
    private var suggestions: [String] {
        guard role == nil, !text.isEmpty, !text.contains("://"), !text.contains("/") else { return [] }
        let host = text.contains(":") && !text.hasPrefix("[") ? "[\(text)]" : text
        return ["icmp://\(host)", "https://\(host)/", "tcp://\(host):443", "dns://\(host)", "trace://\(host)"]
            .filter { SpecResources.defaults.probe($0).map(SpecResources.supports) == true }
    }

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
                            .foregroundStyle(palette.text)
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
                Section {
                    TextField(probe.map { ProbeEntry(url: $0).name } ?? "Label", text: $label)
                    Toggle("Measure", isOn: $enabled)
                    if graphable { Toggle("Show on the Latency graph", isOn: $graphed) }
                } header: {
                    Text("Options")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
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
                    .disabled(probe == nil)
                }
            }
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
