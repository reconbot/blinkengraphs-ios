import BlinkengraphsCore

/// How the target's checks stand on one Link.
public struct TargetReading: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public enum State: Equatable, Sendable {
            /// It has never answered here. It keeps trying, and counts for nothing until it does.
            case waiting
            /// It sent nothing, and why.
            case notSent(Measurements.NotSent)
            /// It has answered, so its stats count, all lost included.
            case measured(ProbeStats)
        }

        public var item: TargetPlan.Item
        public var state: State
        public var id: Probe { item.probe }
        public var stats: ProbeStats? { if case .measured(let s) = state { s } else { nil } }
    }

    public var target: PingTarget
    public var rows: [Row]

    /// `answered` says whether a Probe has had a reply on this Link since the app opened.
    public init(_ plan: TargetPlan, stats: [Probe: ProbeStats], notSent: [Probe: Measurements.NotSent],
                answered: (Probe) -> Bool) {
        target = plan.target
        rows = plan.items.map { item in
            let state: Row.State = if let why = notSent[item.probe] { .notSent(why) }
                else if let s = stats[item.probe], answered(item.probe) { .measured(s) }
                else { .waiting }
            return Row(item: item, state: state)
        }
    }

    /// The row that speaks for the target on the Path: the first that has answered, and still does
    /// where any does.
    public var lead: Row? {
        let counted = rows.filter { $0.stats != nil }
        return counted.first { $0.stats!.loss < 0.5 } ?? counted.first
    }

    /// The target's own fault as this moment has it, the network aside; nil when every check that
    /// has answered still does. The thresholds are the spec's (rules/verdict.md): 5% and 50% lost.
    var fault: Finding? {
        let counted = rows.compactMap { row in row.stats.map { (row.item, $0.loss) } }
        guard let worst = counted.max(by: { $0.1 < $1.1 }), worst.1 >= 0.05 else { return nil }
        func finding(_ severity: Severity, _ headline: String) -> Finding {
            Finding(rule: .remoteLoss, domain: .remote, severity: severity, headline: headline)
        }
        let down = counted.filter { $0.1 >= 0.5 }
        if down.count == counted.count {
            return finding(.crit, counted.allSatisfy { $0.1 >= 1 } ? "\(target.name) stopped answering"
                : "\(target.name) is losing \(Self.percent(worst.1))")
        }
        if !down.isEmpty {
            return finding(.warn, "\(target.name) stopped answering \(down.map(\.0.label).joined(separator: ", "))")
        }
        if let family = losingFamily {
            let (bad, good) = family == .ip6 ? ("IPv6", "IPv4") : ("IPv4", "IPv6")
            return finding(.warn, "\(bad) to \(target.name) is losing \(Self.percent(worst.1)); \(good) is fine")
        }
        return finding(.warn, "\(target.name) is losing \(Self.percent(worst.1)) of \(worst.0.label)")
    }

    /// The one IP version that loses while the other is fine. Only ping and web run over both, so a
    /// loss in any other check doesn't compare them.
    private var losingFamily: Probe.Family? {
        let losing = rows.filter { ($0.stats?.loss ?? 0) >= 0.05 }
        guard let family = losing.first?.item.probe.family,
              losing.allSatisfy({ [.ping, .web].contains($0.item.check) && $0.item.probe.family == family }),
              rows.contains(where: { [.ping, .web].contains($0.item.check) && $0.stats != nil && $0.item.probe.family != family })
        else { return nil }
        return family
    }

    private static func percent(_ loss: Double) -> String { "\(Int((loss * 100).rounded()))%" }
}

/// Puts the target beside the network's Verdict: a target's silence is its own fault only while
/// the network is fine (ADR 0035).
public struct TargetJudge: Sendable {
    public enum Shown: Equatable, Sendable {
        /// The network's Verdict is the answer: it has a fault that would silence the target, or
        /// nothing can be judged yet.
        case network
        /// The network is fine and nothing at the target has answered.
        case waiting
        /// Everything that has answered still does.
        case fine
        case fault(Finding)
    }

    private var settler = Settler()
    private var target: PingTarget?

    public init() {}

    /// Once per refresh. `findings` are the network's, as shown; `clock` is seconds that only move
    /// forward. A fault shows and clears with the Verdict's own Settling.
    public mutating func judge(_ reading: TargetReading, state: VerdictState, findings: [Finding], clock: Double,
                               timing: SettlingTiming) -> Shown {
        if target != reading.target { settler.reset(); target = reading.target }
        guard state == .judged, !findings.contains(where: { Self.explains($0, reading.target) }) else {
            settler.reset()
            return .network
        }
        if let shown = settler.settle(at: clock, findings: reading.fault.map { [$0] } ?? [], timing: timing).first(where: { $0.rule != nil }) {
            return .fault(shown)
        }
        return reading.rows.contains { $0.stats != nil } ? .fine : .waiting
    }

    /// Whether a network fault would silence the target too.
    private static func explains(_ f: Finding, _ target: PingTarget) -> Bool {
        switch f.rule {
        // `remoteLoss` is a reference's own loss.
        case nil, .remoteLoss, .icmpFiltered, .uploadSaturated, .cpuPinned, .memoryExhausted, .paging, .diskSaturated: false
        case .offline, .resuming, .checking, .gatewayUnreachable, .lanUnstable: true
        // Past the router, or the DNS that finds a name: neither stops a host on the LAN by address.
        case .dns: target.isName
        case .captivePortal, .ipv6Broken, .ipv4Broken, .internetUnreachable, .ispLoss: !target.isLocal
        }
    }
}
