import BlinkengraphsCore
import Foundation
import Observation
import Target

/// What the person measures and how, kept between launches (ADR 0035).
@MainActor @Observable
final class TargetStore {
    static let shared = TargetStore()

    private(set) var target: PingTarget
    private(set) var options: TargetOptions
    private(set) var recents: Recents

    private enum Key { static let target = "target", options = "targetOptions", recents = "targetRecents" }

    var plan: TargetPlan { TargetPlan(target, options: options, defaults: SpecResources.defaults.probeConfig) }
    var isDefault: Bool { target == .cloudflare && options == TargetOptions() && recents == Recents() }

    private init() {
        // Also settable at launch: `-target example.com`.
        target = UserDefaults.standard.string(forKey: Key.target).flatMap { PingTarget($0) } ?? .cloudflare
        options = Self.load(Key.options) ?? TargetOptions()
        recents = Self.load(Key.recents) ?? Recents()
    }

    func use(_ new: PingTarget) {
        target = new
        recents.use(new)
        UserDefaults.standard.set(new.text, forKey: Key.target)
        Self.save(recents, Key.recents)
    }

    func set(_ new: TargetOptions) {
        options = new
        Self.save(new, Key.options)
    }

    func forget(_ old: PingTarget) {
        recents.remove(old)
        Self.save(recents, Key.recents)
    }

    func reset() {
        target = .cloudflare
        options = TargetOptions()
        recents = Recents()
        [Key.target, Key.options, Key.recents].forEach(UserDefaults.standard.removeObject)
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

extension Dashboard {
    /// Adds the target to what the network's own measurements say. `link` is the one its checks go
    /// out on; `clock` is seconds that only move forward.
    mutating func measure(_ plan: TargetPlan, on link: Link, judge: inout TargetJudge, clock: Double) {
        self.plan = plan
        #if os(iOS)
        layout = plan.layout(schedule)
        #else
        // Details lists the target's checks apart from the person's own Probes.
        layout.entries.removeAll { e in e.role == nil && plan.items.contains { $0.probe == e.probe } }
        #endif
        let raw = history?.raw ?? [:]
        let reading = TargetReading(plan, stats: stats, notSent: notSent) { probe in
            raw[HistoryKey(link: link, probe: probe)]?.contains { $0.rttMs != nil } == true
        }
        self.reading = reading
        targetShown = judge.judge(reading, state: state, findings: findings, clock: clock, timing: SpecResources.defaults.verdict)
        findings = PlainVerdict.relevant(findings, to: plan.target)
        if case .fault(let fault) = targetShown {
            findings = ([fault] + findings.filter { $0.rule != nil }).sorted { $0.severity < $1.severity }
        }
    }

    #if os(tvOS)
    /// The same moment with only the target's checks graphed, for the answer's screen.
    var aroundTarget: Dashboard {
        var d = self
        if let plan { d.layout = plan.layout(schedule) }
        return d
    }
    #endif

    /// Why the internet isn't working, in plain words (ADR 0036). Nil until something was read.
    @MainActor var answer: Answer? {
        guard let reading else { return nil }
        return Answer(state: state, findings: findings, shown: targetShown, reading: reading, device: Platform.deviceName,
                      connection: connection, stats: stats)
    }

    var connection: Answer.Connection {
        switch path.link.kindName {
        case "Wi-Fi": .wifi
        case "Ethernet": .ethernet
        default: .other
        }
    }

    /// The connection the checks go out on, as a person calls it.
    var connectionName: String? {
        if let via = plan?.options.via, via != "auto" { return via }
        return path.satisfied ? path.link.displayName : nil
    }

    /// The Verdict's words, with the target's part in them.
    var verdictTitle: String {
        guard targetShown == .waiting, let reading else {
            return findings.min { $0.severity < $1.severity }.map(PlainVerdict.headline) ?? "Taking measurements"
        }
        let unresolved = !reading.rows.isEmpty && reading.rows.allSatisfy { $0.state == .notSent(.unresolved) }
        return unresolved ? "No address found for \(reading.target.name)" : "No answer from \(reading.target.name) yet"
    }

    var verdictNote: String {
        let name = plan?.target.name ?? ""
        let route = [connectionName, name].compactMap { $0 }.joined(separator: " to ")
        let network = plan?.target.isLocal == true ? "Your network is fine" : "Your internet is fine"
        return switch targetShown {
        case .waiting: "\(network). Every check keeps trying."
        case .fault: "\(network), so the problem is at \(name)."
        case .network where !path.satisfied: "The checks start again when a network is back."
        case .network, .fine: route
        }
    }

    /// How the network is reached, for a person: "Wi-Fi", "Cellular".
    var connectionKind: String {
        if let via = plan?.options.via, via != "auto" { return via }
        guard path.satisfied else { return "No connection" }
        // The first past the tunnel is what carries it.
        guard path.vpn else { return path.link.displayName }
        return path.shownInterfaces.first { $0 != "VPN" }.map { "\($0), through a VPN" } ?? "VPN"
    }

    /// This connection's public address of one IP version.
    func publicAddress(_ family: IPFamily) -> AddressField {
        let blocked: AddressField.Blocked? = if !path.satisfied { .offline }
            else if publicFamilies.isEmpty || (plan?.options.via ?? "auto") != "auto" { .pinned }
            else if captivePortal || findings.contains(where: { $0.domain == .captivePortal }) { .signIn }
            else { nil }
        return AddressField(publicAddress[family], supported: family == .ipv4 ? path.ipv4 : path.ipv6, blocked: blocked)
    }

    /// The Probe that stands for a Diagnostics role, with its stats.
    func stats(_ role: Role) -> ProbeStats? {
        layout.entries.first { $0.role == role }.flatMap { stats[$0.probe] }
    }
}
