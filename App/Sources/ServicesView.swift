#if os(iOS)
import Lookups
import Observation
import SwiftUI
import Target

/// The services found on one target, looked for only when asked (ADR 0041).
@MainActor @Observable
final class ServiceStore {
    static let shared = ServiceStore()
    /// Few enough at once that a home router keeps up.
    private static let atOnce = 10

    private(set) var sweep: ServiceSweep?
    private(set) var target: PingTarget?
    private(set) var isRunning = false
    @ObservationIgnored private var task: Task<Void, Never>?

    /// The sweep, if it was of `target`.
    func sweep(of target: PingTarget) -> ServiceSweep? { self.target == target ? sweep : nil }

    /// `address` is where to connect: the target's host, or the router's own address.
    func start(_ target: PingTarget, address: String) {
        task?.cancel()
        let ports = ServicePort.list(typed: target.port)
        self.target = target
        sweep = ServiceSweep(total: ports.count)
        isRunning = true
        LookupLog.$scope.withValue(.init("Services", target.host)) {
            task = Task {
                await withTaskGroup(of: (UInt16, PortReading).self) { group in
                    var rest = ports[...]
                    func next() {
                        guard !Task.isCancelled, let port = rest.popFirst() else { return }
                        group.addTask { (port.port, await ServiceSockets.read(port, host: address)) }
                    }
                    for _ in 0..<Self.atOnce { next() }
                    for await (port, reading) in group {
                        // Another sweep may have taken over.
                        guard !Task.isCancelled else { continue }
                        sweep?.set(port, reading)
                        next()
                    }
                }
                if !Task.isCancelled { isRunning = false }
            }
        }
    }

    func stop() {
        task?.cancel()
        isRunning = false
        sweep = nil
    }

    /// Pulled down: again, if it was ever asked for.
    func again(_ target: PingTarget, address: String?) async {
        guard sweep(of: target) != nil, let address else { return }
        start(target, address: address)
        await task?.value
    }

    #if DEBUG
    /// Screenshots only: made-up replies, read by the same rules.
    func preview(_ target: PingTarget, hostile: Bool) {
        self.target = target
        if hostile { return sweep = Hostile.services(ServicePort.list(typed: target.port)) }
        let replies: [UInt16: String] = [
            22: "SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.5\r\n",
            25: "220 mail.example.com ESMTP Postfix\r\n",
            80: "HTTP/1.1 301 Moved Permanently\r\nServer: nginx/1.24.0 (Ubuntu)\r\nLocation: https://shop.example.com/\r\n\r\n",
            443: "HTTP/1.1 200 OK\r\nServer: nginx/1.24.0 (Ubuntu)\r\n\r\n<title>Example Shop</title>",
            5432: "S", 6379: "+PONG\r\n", 8080: "",
        ]
        let ports = ServicePort.list(typed: target.port)
        var made = ServiceSweep(total: ports.count)
        for p in ports {
            made.set(p.port, replies[p.port].map { .open(Service(p, reply: Array($0.utf8))) } ?? ([23, 445, 3389].contains(p.port) ? .silent : .closed))
        }
        sweep = made
    }
    #endif
}

struct ServicesView: View {
    let target: PingTarget
    /// Where to connect; nil for a router whose address isn't known.
    let address: String?
    @Environment(\.palette) private var palette

    private var store: ServiceStore { .shared }

    var body: some View {
        let sweep = store.sweep(of: target)
        let running = store.isRunning && sweep != nil
        VStack(alignment: .leading, spacing: 14) {
            if let sweep {
                LookupHeadline(headline: sweep.headline(target.name), waiting: "Trying \(sweep.readings.count) of \(sweep.total) ports…")
                open(sweep)
                if !running { shut(sweep) }
            } else {
                Card(title: "Services on \(target.name)", accent: palette.color("color.section.network")) {
                    note("Tries \(ServicePort.list(typed: target.port).count) common ports, such as web, mail, SSH, file sharing and databases, and reads what each says about itself. Only check a host you run or may test: its owner can see the attempts.")
                }
            }
            Button {
                if running { store.stop() } else if let address { store.start(target, address: address) }
            } label: {
                Text(running ? "Stop" : sweep == nil ? "Find services" : "Check again")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .disabled(address == nil)
            if address == nil { note("Your router's address isn't known on this connection.") }
        }
    }

    @ViewBuilder private func open(_ sweep: ServiceSweep) -> some View {
        let services = sweep.services
        if !services.isEmpty {
            Card(title: "Open", accent: palette.color("color.section.network")) {
                Text("\(services.count)").font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
            } content: {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(services, id: \.port, content: row)
                }
            }
        }
    }

    private func row(_ s: Service) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Copies(text: "\(s.port)") { Text(verbatim: "\(s.port)") }
                .font(.subheadline.monospacedDigit()).foregroundStyle(palette.textWeak)
                .frame(minWidth: 48, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Copies(text: s.name) { Text(s.name).lineLimit(3) }
                    .font(.subheadline.weight(.medium)).foregroundStyle(s.identified ? palette.text : palette.textWeak)
                ForEach(s.details, id: \.self) { detail in
                    Copies(text: detail) { Text(detail).lineLimit(4) }.font(.caption).foregroundStyle(palette.textWeak)
                }
                if let warning = s.warning { Text(warning).font(.caption).foregroundStyle(palette.severity(.warn)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "Port \(s.port), \(([s.name] + s.details + [s.warning].compactMap { $0 }).joined(separator: ", "))"))
    }

    @ViewBuilder private func shut(_ sweep: ServiceSweep) -> some View {
        let closed = sweep.ports(.closed), silent = sweep.ports(.silent), denied = sweep.ports(.denied)
        if !(closed + silent + denied).isEmpty {
            Card(title: "Not open", accent: palette.color("color.section.latency")) {
                VStack(alignment: .leading, spacing: 10) {
                    if !closed.isEmpty { ports("Closed", closed) }
                    if !silent.isEmpty {
                        ports("No answer", silent)
                        note("A firewall there, or this network, drops these. Many networks block port 25.")
                    }
                    if !denied.isEmpty { ports("Not tried", denied) }
                }
            }
        }
    }

    private func ports(_ name: String, _ list: [UInt16]) -> some View {
        FactRow(name: name, values: [list.map(String.init).joined(separator: ", ")])
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(palette.textWeak).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The notice Recog's license asks for.
struct LicensesView: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            Text(Recog.license).font(.footnote).foregroundStyle(palette.text).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
        .background(palette.background)
        .navigationTitle("Licenses")
        .inlineNavigationTitle()
    }
}
#endif
