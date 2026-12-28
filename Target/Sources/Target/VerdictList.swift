import BlinkengraphsCore

/// The kit's walk as a list a person reads (ADR 0035): steps that read the same numbers are one
/// row, and one that only says the app is running shows only while it isn't.
public struct VerdictList: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public enum Mark: Equatable, Sendable {
            case passed
            /// Failing, and part of the Verdict.
            case fault(Severity)
            /// Failing, but not for long enough to count.
            case pending
            /// Nothing to judge yet.
            case waiting
            case skipped
        }

        public var id: String { check }
        public var check: String
        public var mark: Mark
        public var detail: String
    }

    public var rows: [Row]

    /// `findings` are the network's and the target's, as shown. `stats` gives a Diagnostics member's, and
    /// `references` names the hosts the internet is judged by.
    public init(_ walk: [RuleStep], findings: [Finding], judging: Bool, connection: String?, reading: TargetReading,
                shown: TargetJudge.Shown, references: [String], timing: SettlingTiming, stats: (Role) -> ProbeStats?) {
        // The target's own fault borrows a network rule; it belongs to the last row alone.
        let network = Set(findings.compactMap(\.rule).filter { $0 != .remoteLoss }.map(\.step))
        let sustain = "It has to last \(Int(timing.sustainS)) s to count."
        let hold = "The Verdict keeps it until this has passed for \(Int(timing.holdS)) s."

        /// One row for the steps `ids`; `detail` when they were checked, `missing` when they had nothing to read.
        func row(_ ids: [RuleStep.ID], _ check: String, _ detail: String, missing: String = "No answer yet.") -> Row? {
            let steps = walk.filter { ids.contains($0.id) }
            guard !steps.isEmpty else { return nil }
            let fired = steps.filter { $0.outcome == .fired }
            if let worst = fired.filter({ network.contains($0.id) }).compactMap(\.finding?.severity).min() {
                return Row(check: check, mark: judging ? .fault(worst) : .waiting, detail: detail)
            }
            if !fired.isEmpty { return Row(check: check, mark: .pending, detail: "\(detail) \(sustain)") }
            if steps.contains(where: { $0.outcome == .passed }) {
                return Row(check: check, mark: .passed, detail: network.isDisjoint(with: ids) ? detail : "\(detail) \(hold)")
            }
            let decided = steps.contains { $0.outcome == .unreached || $0.detail == "an earlier step decided" }
            return Row(check: check, mark: .skipped, detail: decided ? "Not checked: a step above decided it." : missing)
        }
        /// The lowest loss among the members `keep` picks: a rule about all of them reads the best.
        func best(_ keep: (Role) -> Bool) -> String {
            Role.allCases.filter(keep).compactMap { stats($0)?.loss }.min().map(Self.percent) ?? "—"
        }

        let internet = { (r: Role) in r.isInternet }
        // While the provider's loss shows, the row tells the number its headline tells (spec rules/network-view.md).
        let provider = findings.first { $0.rule == .ispLoss } ?? walk.first { $0.id == .isp && $0.outcome == .fired }?.finding
        let internetLoss = provider?.headline.firstMatch(of: /\d+%/).map { String($0.output) } ?? best(internet)
        let dns = stats(.systemDNS)
        let ignoresPing = (stats(.gateway)?.loss ?? 0) >= 0.05 && !walk.contains { [.gateway, .lan].contains($0.id) && $0.outcome == .fired }
        let connected = !walk.contains { $0.id == .connection && $0.outcome == .fired }
        let running = walk.first { ($0.id == .measuring || $0.id == .evidence) && $0.outcome == .fired }
        rows = [
            row([.connection], "Connected", connected ? connection.map { "\($0)." } ?? "" : "No network."),
            running.map { _ in Row(check: "Taking measurements", mark: .waiting, detail: "No results yet.") },
            row([.gateway, .lan], "Router answers", ignoresPing ? "It ignores ping, but traffic through it arrives."
                    : "\(best { $0 == .gateway }) lost. A fault from 5%.",
                missing: "This connection has no router to check."),
            row([.signIn], "No sign-in page", findings.contains { $0.rule == .captivePortal }
                ? "The network answers web requests with its own page." : "A test page came back unchanged."),
            row([.internet, .isp], "Internet works", "\(internetLoss) lost. A fault from 5% past your router. \(Self.about(references))"),
            row([.families], "IPv4 and IPv6 both work",
                "IPv4 \(best { $0.isInternet && $0.family == .ip4 }) lost, IPv6 \(best { $0.isInternet && $0.family == .ip6 }) lost. A fault from 50% on one.",
                missing: "Only one of them has answered."),
            row([.ping], "Ping isn't blocked",
                "Ping \(best { $0.isInternet && $0.isICMP }) lost, HTTPS \(best { $0.isInternet && !$0.isICMP }) lost.",
                missing: "Needs an answer to ping and to HTTPS."),
            row([.dns], "Your DNS server answers",
                "\(dns.map { Self.percent($0.loss) } ?? "—") lost\(dns?.rttMs.map { ", \(RTT.display($0)) ms" } ?? ""). A fault from 30%, or over 250 ms."),
        ].compactMap { $0 }
        rows.append(Self.target(reading, shown: shown, findings: findings))
    }

    private static func target(_ reading: TargetReading, shown: TargetJudge.Shown, findings: [Finding]) -> Row {
        let counted = reading.rows.compactMap { r in r.stats.map { "\(r.item.label) \(percent($0.loss))" } }
        let detail = counted.isEmpty ? "No check has answered yet." : "Lost: \(counted.joined(separator: ", "))."
        let check = "\(reading.target.name) answers"
        return switch shown {
        case .network: Row(check: check, mark: .skipped, detail: "Not judged: the network comes first. \(detail)")
        case .waiting: Row(check: check, mark: .waiting, detail: detail)
        case .fine: Row(check: check, mark: .passed, detail: detail)
        case .fault(let f): Row(check: check, mark: .fault(f.severity), detail: detail)
        }
    }

    /// Why hosts nobody typed are being checked.
    private static func about(_ references: [String]) -> String {
        guard let last = references.last else { return "" }
        let names = references.count > 1 ? "\(references.dropLast().joined(separator: ", ")) and \(last)" : last
        return references.count > 1 ? "Checked with \(names), not your target; one answering is enough."
            : "Checked with \(names), not your target."
    }

    private static func percent(_ loss: Double) -> String { "\(Int((loss * 100).rounded()))%" }
}
