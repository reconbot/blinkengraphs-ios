import BlinkengraphsCore
import Foundation
import Target

/// Everything the screen shows, as one value: from the live Monitor or a demo scenario.
struct Dashboard: Sendable {
    var findings: [Finding] = []
    /// The Verdict's one state (spec rules/verdict-state.md).
    var state = VerdictState.paused
    /// The steps the Verdict was reached by, for the list of them.
    var walk: [RuleStep] = []
    /// Diagnostics is switched off: there is no Verdict (spec rules/probe-group.md, "Off").
    var diagnosticsOff: Bool { state == .off }
    /// What colors the Verdict: nil while it judges nothing, so Paused and Checking never look like "All clear".
    /// Nor does a target that has never answered.
    var severity: Severity? { state.isVerdict && targetShown != .waiting ? findings.map(\.severity).min() : nil }
    var stats: [Probe: ProbeStats] = [:]
    /// What the Verdict read for each Diagnostics role.
    var judged: [Role: ProbeStats] = [:]
    /// Probes that sent nothing, and why: never a failure (spec rules/probe.md, "Results").
    var notSent: [Probe: Measurements.NotSent] = [:]
    var path = PathState()
    var hops: [Probe: [HopRow]] = [:]
    var hopNames: [String: String] = [:]
    /// Each Probe's results in its stats window, for the shown latency.
    var window: [Probe: [ProbeResult]] = [:]
    /// The graphs' right edge, in the results' clock (seconds since 1970).
    var now: Double = Date().timeIntervalSince1970
    /// Raw, Archives and Pauses, for the graphs.
    var history: History?
    /// The Probes running, with their intervals.
    var schedule: [ScheduledProbe] = []
    /// The Probes as shown: labels, order, graphed ones, colour slots.
    var layout = ProbeLayout([])
    /// Measured now, stamped with the clock; demo data is fixed and doesn't scroll.
    var live = false
    var captivePortal = false
    var publicAddress: [IPFamily: PublicAddressReading] = [:]
    /// Every measured Link, the default-route one first, each judged on its own Probes.
    var links: [Measurements.LinkState] = []
    /// The Links that are up, by the adapter name a Probe's `via` takes.
    var adapters: [String: Link] = [:]
    /// The target, how its checks stand, and its part in the Verdict (ADR 0035).
    var plan: TargetPlan?
    var reading: TargetReading?
    var targetShown = TargetJudge.Shown.network
    /// The Wi-Fi network's name, while the checks go out on it and the person lets the app know it.
    var wifiName: String?
    /// The addresses its checks are sent to now.
    var targetAddresses: Set<String> = []

    /// A Probe's stats window: `max(recent_window_s, 3 × interval)` (spec rules/probe-stats.md).
    func windowSeconds(_ probe: Probe) -> Double {
        windowSeconds(probe, recent: SpecResources.defaults.history.recentWindowS)
    }

    /// The shorter window its latency reads, from `latency_window_s`.
    func latencySeconds(_ probe: Probe) -> Double {
        windowSeconds(probe, recent: SpecResources.defaults.history.latencyWindowS)
    }

    private func windowSeconds(_ probe: Probe, recent: Int) -> Double {
        let recent = Double(recent)
        return schedule.first { $0.probe == probe }?.windowSeconds(recent: recent) ?? recent
    }

    /// Seconds between a Probe's Rounds; nil for demo data, which doesn't move.
    func period(_ probe: Probe) -> Double? {
        guard live else { return nil }
        return schedule.first { $0.probe == probe }.map { Double($0.intervalMs) / 1000 }
    }

    /// The adapter `probe` is set to, when it isn't connected: the Probe then sends nothing.
    func missingAdapter(_ probe: Probe) -> String? { probe.via.flatMap { adapters[$0] == nil ? $0 : nil } }

    /// The Hop Traces to show: those with hops, and those that say why they have none.
    var traces: [ProbeLayout.Entry] {
        layout.traced.filter { hops[$0.probe] != nil || (live && missingAdapter($0.probe) != nil) }
    }

    /// The first graphed Probe past the Gateway: what "internet" means in the Networks strip
    /// and in Compare.
    var primary: ProbeLayout.Entry? { layout.graphed.first { !$0.probe.isGateway } }

    /// The Public Address members that are on.
    var publicFamilies: [IPFamily] {
        schedule.filter { $0.probe.scheme == .public }.map { $0.probe.family == .ip6 ? .ipv6 : .ipv4 }
    }
}

extension ProbeLayout.Entry {
    /// The name a card or a legend shows: the label, with the two reserved hosts spelled out.
    var name: String {
        switch label {
        case Probe.gateway: "Gateway"
        case Probe.system: "System DNS"
        default: label
        }
    }

    /// What the Probe sends, beside its name: `ICMP`, `TCP 443`, `DNS`, `HTTPS`, and the adapter it
    /// is set to: `ICMP · Cellular`.
    var kind: String { [sends, probe.via].compactMap { $0 }.joined(separator: " · ") }

    private var sends: String {
        switch probe.scheme {
        case .tcp: "TCP \(probe.port.map(String.init) ?? "")"
        case .dns: probe.recordType == "A" ? "DNS" : "DNS \(probe.recordType)"
        default: probe.scheme.rawValue.uppercased()
        }
    }
}

extension Link {
    /// What a person calls this Link: the kind Network.framework reported for its interface, else a
    /// guess from the BSD name. BSD names aren't API (TN3179): an Apple TV's Wi-Fi isn't `en0`, and
    /// the guess named it Ethernet.
    var kindName: String {
        if let kind = InterfaceKinds.kind(of: String(interface.prefix { $0 != "#" })) { return kind }
        if interface.hasPrefix("pdp_ip") { return "Cellular" }
        if interface.hasPrefix("utun") || interface.hasPrefix("ipsec") { return "VPN" }
        if interface == "en0" { return "Wi-Fi" }
        if interface.hasPrefix("en") { return "Ethernet" }
        // The path's placeholder when no interface is up.
        if interface == "none" { return "No network" }
        return interface
    }

    /// The data SIM's service identifier, for a cellular Link (`PathState.linkName`).
    var sim: String? {
        interface.firstIndex(of: "#").map { String(interface[interface.index(after: $0)...]) }
    }

    /// `kindName` with the SIM's name when the phone has two lines or the person named it: "Cellular · Mint".
    var displayName: String {
        [kindName, sim.flatMap(SIMNames.name)].compactMap { $0 }.joined(separator: " · ")
    }

    /// What a route-change marker says the route changed to: the SIM's name alone when it has one.
    var markerName: String { sim.flatMap(SIMNames.name) ?? kindName }

    /// The Section color the Link's line takes in Compare.
    var colorToken: String {
        switch kindName {
        case "Wi-Fi": "color.section.network"
        case "Cellular": "color.section.upload"
        case "VPN": "color.section.memory"
        default: "color.section.cpu"
        }
    }
}
