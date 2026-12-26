#if os(iOS)
import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI
import Target

/// The text box at the top: any name, address or link. While it is being typed in, `typing` lets
/// the screen offer the recent targets instead of the measurements.
struct TargetField: View {
    let target: PingTarget
    /// Screenshots only: what is being typed.
    var draft: String?
    @Binding var typing: Bool
    let use: (PingTarget) -> Void
    @State private var text = ""
    @State private var refused = false
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                TextField("Host, address or link", text: $text)
                    .font(.system(.title3, design: palette.design, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused($focused)
                    .onSubmit(submit)
                    .accessibilityLabel("Target")
                Button {
                    if focused { text = "" } else { focused = true }
                } label: {
                    Image(systemName: typing || draft != nil ? "xmark.circle.fill" : "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.textWeak)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(typing ? "Clear" : "Recent targets")
            }
            .padding(.leading, 16).padding(.trailing, 4)
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: min(16, palette.cardRadius), style: .continuous).fill(palette.card))
            .overlay {
                RoundedRectangle(cornerRadius: min(16, palette.cardRadius), style: .continuous)
                    .strokeBorder(typing ? palette.accent : palette.cardEdge, lineWidth: typing ? 2 : 1)
            }
            if typing || draft != nil, let note {
                Text(note).font(.footnote).foregroundStyle(refused ? palette.severity(.warn) : palette.textWeak)
                    .padding(.horizontal, 4)
            }
        }
        .onAppear { text = draft ?? target.text }
        .onChange(of: target) { _, new in text = new.text }
        .onChange(of: text) { refused = false }
        .onChange(of: focused) { _, on in
            typing = on
            // Left without a Go: what is measured didn't change, so neither does the box.
            if !on { text = target.text }
        }
        .onChange(of: typing) { _, on in if !on { focused = false } }
    }

    /// What a pasted link comes down to, or why it was refused.
    private var note: String? {
        if refused { return "That isn't a name, an address or a link." }
        guard let read = PingTarget(text), read.text.caseInsensitiveCompare(text.trimmingCharacters(in: .whitespaces)) != .orderedSame
        else { return nil }
        return "Will check \(read.text)"
    }

    private func submit() {
        if let read = PingTarget(text) {
            use(read)
            typing = false
        } else if text.trimmingCharacters(in: .whitespaces).isEmpty {
            typing = false
        } else {
            refused = true
            focused = true
        }
    }
}

/// The targets offered while typing: the last used first, then the ones the app starts with.
struct RecentTargets: View {
    let recents: Recents
    let use: (PingTarget) -> Void
    let forget: (PingTarget) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Card(title: "Recent", accent: palette.color("color.section.network")) {
            VStack(spacing: 0) {
                ForEach(Array(recents.list.enumerated()), id: \.element) { i, target in
                    if i > 0 { Divider().overlay(palette.cardEdge) }
                    Button { use(target) } label: {
                        HStack {
                            Text(target.name).foregroundStyle(palette.text)
                            Spacer()
                            Text(detail(target)).font(.footnote).foregroundStyle(palette.textWeak)
                        }
                        .lineLimit(1)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if recents.used.contains(target) {
                            Button("Remove", systemImage: "trash", role: .destructive) { forget(target) }
                        }
                    }
                }
            }
        }
    }

    private func detail(_ target: PingTarget) -> String {
        if target == .router { return "" }
        if target.name != target.host { return target.host }
        return target.text == target.host ? "" : target.text
    }
}

/// Everything about how the target is checked, closed until asked for.
struct AdvancedPanel: View {
    let plan: TargetPlan
    /// The adapters that are up; Ethernet is offered only while there is one.
    let adapters: Set<String>
    let reading: TargetReading?
    @State var open = false
    let change: (TargetOptions) -> Void
    @State private var port = ""
    @FocusState private var typingPort: Bool
    @Environment(\.palette) private var palette

    private var options: TargetOptions { plan.options }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(.smooth) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Text("Advanced").foregroundStyle(palette.color("color.section.network"))
                    Spacer(minLength: 8)
                    if !open { Text(summary).font(.footnote).foregroundStyle(palette.textWeak).lineLimit(1).minimumScaleFactor(0.8) }
                    Image(systemName: "chevron.down").font(.footnote.weight(.bold))
                        .foregroundStyle(palette.color("color.section.network"))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .font(.subheadline)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Open" : summary)
            if open { controls }
        }
    }

    private var summary: String {
        [options.via == "auto" ? "Automatic" : options.via, "every \(Self.seconds(options.intervalMs))", Self.name(options.ipVersion)]
            .joined(separator: ", ")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            choice("Connection", ["auto"] + connections, \.via) { $0 == "auto" ? "Automatic" : $0 }
            if options.via == LinkKind.cellular.rawValue {
                Text("Uses your data plan, even while on Wi-Fi.").font(.caption).foregroundStyle(palette.textWeak)
            }
            choice("Check every", TargetOptions.intervals, \.intervalMs, name: Self.seconds)
            choice("IP version", TargetOptions.IPVersion.allCases, \.ipVersion) { $0 == .both ? "Both" : Self.name($0) }
            Divider().overlay(palette.cardEdge)
            ForEach([Check.ping, .web, .dns], id: \.self) { check in
                Toggle(isOn: on(check)) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(check.name(plan.target)).foregroundStyle(palette.text)
                        Text(state(check)).font(.caption).foregroundStyle(palette.textWeak)
                    }
                }
                // With no check left there would be nothing to measure.
                .disabled(!options.off.contains(check) && plan.items.allSatisfy { $0.check == check })
            }
            HStack {
                Text("TCP port").foregroundStyle(palette.text)
                Spacer()
                TextField("None", text: $port)
                    .keyboardType(.numbersAndPunctuation)
                    .submitLabel(.done)
                    .multilineTextAlignment(.trailing)
                    .focused($typingPort)
                    .frame(width: 90)
            }
            .frame(minHeight: 32)
        }
        .font(.subheadline)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous).fill(palette.card))
        .overlay {
            RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous).strokeBorder(palette.cardEdge, lineWidth: palette.borderWidth)
        }
        .onAppear { port = options.port.map(String.init) ?? "" }
        .onChange(of: typingPort) { _, on in
            guard !on else { return }
            var new = options
            new.port = Int(port).flatMap { (1...65535).contains($0) ? $0 : nil }
            port = new.port.map(String.init) ?? ""
            if new != options { change(new) }
        }
    }

    private var connections: [String] {
        Platform.adapters.map(\.rawValue).filter { $0 != LinkKind.wired.rawValue || adapters.contains($0) || options.via == $0 }
    }

    private func choice<T: Hashable>(_ title: String, _ values: [T], _ key: WritableKeyPath<TargetOptions, T>,
                                     name: @escaping (T) -> String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote).foregroundStyle(palette.textWeak)
            Picker(title, selection: Binding(get: { options[keyPath: key] }, set: { v in
                var new = options
                new[keyPath: key] = v
                change(new)
            })) {
                ForEach(values, id: \.self) { Text(name($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func on(_ check: Check) -> Binding<Bool> {
        Binding(get: { !options.off.contains(check) }, set: { on in
            var new = options
            if on { new.off.remove(check) } else { new.off.insert(check) }
            change(new)
        })
    }

    private func state(_ check: Check) -> String {
        if options.off.contains(check) { return "Off" }
        let rows = reading?.rows.filter { $0.item.check == check } ?? []
        if rows.contains(where: { $0.stats != nil }) { return "Answered" }
        return rows.isEmpty ? "Not for this target" : "No answer yet"
    }

    private static func seconds(_ ms: Int) -> String { ms % 1000 == 0 ? "\(ms / 1000) s" : String(format: "%.1f s", Double(ms) / 1000) }

    private static func name(_ v: TargetOptions.IPVersion) -> String {
        switch v {
        case .both: "IPv4 + IPv6"
        case .ip4: "IPv4"
        case .ip6: "IPv6"
        }
    }
}
#endif
