#if os(iOS)
import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI
import Target

/// What is being typed while the person picks another target; nil in the screen that shows one.
struct TargetSearch: Equatable {
    var text: String
    /// Go was pressed on something that names no host.
    var refused = false
    /// The text as it was offered, which filters nothing until it is changed.
    private let offered: String
    /// The field opens with the keyboard up.
    let focuses: Bool

    /// A preset's name isn't text to edit, so its search starts empty.
    init(from target: PingTarget) {
        offered = target.isPreset ? "" : target.text
        text = offered
        focuses = true
    }

    /// Screenshots only: as if this had been typed.
    init(typed: String) { offered = ""; text = typed; focuses = false }

    var filter: String { untouched ? "" : text }
    var untouched: Bool { text == offered }
}

/// The box at the top: the target, and once tapped a text field for any name, address or link.
struct TargetField: View {
    let target: PingTarget
    @Binding var search: TargetSearch?
    let use: (PingTarget) -> Void
    @FocusState private var focused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Beside(spacing: 4) {
            // The field is never on the tube: even switched off, the effect draws a "no entry" sign over it.
            if search == nil {
                boxed(shown, edge: palette.cardEdge, width: 1).onTube()
            } else {
                boxed(field, edge: palette.accent, width: 2)
            }
            if search != nil {
                Button("Cancel") { withAnimation(.smooth) { search = nil } }
                    .foregroundStyle(palette.color("color.section.network"))
                    .padding(.leading, 8)
                    .frame(minHeight: 44)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    private func boxed(_ content: some View, edge: Color, width: Double) -> some View {
        content
            .frame(minHeight: 52)
            .background(shape.fill(palette.card))
            .overlay { shape.strokeBorder(edge, lineWidth: width) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: min(16, palette.cardRadius), style: .continuous) }

    private var shown: some View {
        Button { withAnimation(.smooth) { search = TargetSearch(from: target) } } label: {
            HStack(spacing: 10) {
                if target.isPreset { PresetIcon(target: target) }
                Text(target.isPreset ? target.name : target.text)
                    .font(.system(.title3, design: palette.design, weight: .semibold)).foregroundStyle(palette.text)
                    .oneLine().truncationMode(.middle).glowingToFit()
                Spacer(minLength: 8)
                Image(systemName: "chevron.down").font(.body.weight(.semibold)).symbolSize().foregroundStyle(palette.textWeak)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Target: \(target.name)")
        .accessibilityHint("Choose another")
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").symbolSize().foregroundStyle(palette.textWeak)
            TextField("Host, address or link", text: Binding(get: { search?.text ?? "" }, set: { new in
                // Also set as the field leaves, when there is no search to change.
                guard search != nil, search?.text != new else { return }
                search?.text = new
                search?.refused = false
            }))
            .font(.system(.title3, design: palette.design, weight: .semibold))
            .foregroundStyle(palette.text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .focused($focused)
            .onSubmit(submit)
            .accessibilityLabel("Target")
            if search?.text.isEmpty == false {
                Button { search?.text = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").symbolSize().foregroundStyle(palette.textWeak)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 14)
        .onAppear { focused = search?.focuses == true }
        // The offered target is selected, so typing replaces it; text the person has changed keeps its cursor.
        // Not `TextField(text:selection:)`: on iOS 18 it crashes when the text is set to something shorter,
        // as Clear does (https://github.com/expo/expo/issues/47434).
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard search?.untouched == true, let field = note.object as? UITextField else { return }
            // A turn later: UIKit puts the cursor at the end after this notification.
            Task { field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) }
        }
    }

    private func submit() {
        guard let text = search?.text.trimmingCharacters(in: .whitespaces) else { return }
        if let read = PingTarget(text) {
            use(read)
        } else if text.isEmpty {
            withAnimation(.smooth) { search = nil }
        } else {
            search?.refused = true
            focused = true
        }
    }
}

/// A preset's mark, so it reads as the app's own and not as something typed.
private struct PresetIcon: View {
    let target: PingTarget
    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(palette.color("color.section.network")).symbolSize().frame(width: 26)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch target {
        case .router: "wifi.router.fill"
        case .cloudflare: "cloud.fill"
        default: "globe"
        }
    }
}

/// The list that drops from the box: what was typed, the presets as tiles, then recent targets.
struct TargetPicker: View {
    let search: TargetSearch
    let recents: Recents
    let use: (PingTarget) -> Void
    let forget: (PingTarget) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let recent = recents.matching(search.filter)
        VStack(alignment: .leading, spacing: 14) {
            if !search.filter.isEmpty { typed }
            Beside(spacing: 8) { ForEach(PingTarget.presets, id: \.self, content: tile) }
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Recent").font(.footnote.weight(.semibold)).foregroundStyle(palette.textWeak)
                    ForEach(recent, id: \.self) { target in
                        row(target)
                        if target != recent.last { Divider().overlay(palette.cardEdge) }
                    }
                }
            }
        }
        .padding(14)
        .background(shape(palette.cardRadius).fill(palette.card).shadow(color: .black.opacity(0.4), radius: 18, y: 8))
        .overlay { shape(palette.cardRadius).strokeBorder(palette.cardEdge, lineWidth: 1) }
    }

    private func shape(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    @ViewBuilder private var typed: some View {
        if let read = PingTarget(search.text) {
            Button { use(read) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.right.circle.fill").symbolSize().foregroundStyle(palette.color("color.section.network"))
                    Text("Check \(read.isPreset ? read.name : read.text)").foregroundStyle(palette.text).oneLine().truncationMode(.middle).glowingToFit()
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if search.refused {
            Text("That isn't a name, an address or a link.").font(.footnote).foregroundStyle(palette.severity(.warn))
        }
    }

    private func tile(_ target: PingTarget) -> some View {
        Button { use(target) } label: {
            VStack(spacing: 4) {
                PresetIcon(target: target).frame(height: 24)
                Text(target.name).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                Text(target == .router ? "this network" : target.host).font(.caption2).monospacedDigit().foregroundStyle(palette.textWeak)
            }
            .lineLimit(1).minimumScaleFactor(0.8).glowingToFit()
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(shape(min(12, palette.cardRadius)).fill(palette.color("color.section.network").opacity(0.14)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func row(_ target: PingTarget) -> some View {
        HStack(spacing: 10) {
            Button { use(target) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "clock").font(.footnote).symbolSize().foregroundStyle(palette.textWeak)
                    Text(target.text).foregroundStyle(palette.text).oneLine().truncationMode(.middle).glowingToFit()
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { withAnimation(.smooth) { forget(target) } } label: {
                Image(systemName: "xmark").font(.footnote.weight(.semibold)).symbolSize().foregroundStyle(palette.textWeak)
                    .frame(width: 44, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(target.text)")
        }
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
                    Beside(spacing: 8) {
                        Text("Advanced").foregroundStyle(palette.color("color.section.network"))
                        Spacer(minLength: 8)
                        if !open { Text(summary).font(.footnote).foregroundStyle(palette.textWeak).oneLine().minimumScaleFactor(0.8).glowingToFit() }
                    }
                    Image(systemName: "chevron.down").font(.footnote.weight(.bold)).symbolSize()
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
                        if check == .dns { Text("Asks it to look up a name, as a DNS server would").font(.caption).foregroundStyle(palette.textWeak) }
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
                    .frame(minWidth: 90, maxWidth: 160)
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
