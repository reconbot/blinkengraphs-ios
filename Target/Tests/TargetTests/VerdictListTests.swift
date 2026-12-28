import BlinkengraphsCore
import Testing
@testable import Target

private let timing = SettlingTiming(sustainS: 3, holdS: 10)

private func stats(_ loss: Double, _ rtt: Double = 20) -> ProbeStats {
    ProbeStats(loss: loss, rttMs: loss < 1 ? rtt : nil, baselineMs: 20, jitterMs: nil)
}

/// The list for a network whose members lose this much; every other member loses nothing.
private func list(_ lost: [Role: Double] = [:], without: Set<Role> = [], state: VerdictState = .judged, evidence: Bool = true,
                  findings: [Finding]? = nil, shown: TargetJudge.Shown = .fine, target: String = "shop.example.com") -> VerdictList {
    let p = plan(target) { $0.ipVersion = .ip4 }
    let roles = [Role.gateway, .icmpIP4, .icmpIP6, .httpsIP4, .httpsIP6, .systemDNS].filter { !without.contains($0) }
    let members = Dictionary(uniqueKeysWithValues: roles.map { ($0, stats(lost[$0] ?? 0, 33)) })
    let input = VerdictInput(diagnostics: roles.map { r in
        VerdictInput.Member(role: r, url: defaults.diagnostics.member(r)!.entry.url, stat: members[r]!)
    })
    let walk = Verdict.walk(input, state: state, evidence: evidence)
    let fired = walk.compactMap(\.finding)
    let reading = TargetReading(p, stats: Dictionary(uniqueKeysWithValues: p.items.map { ($0.probe, stats(0)) }), notSent: [:], answered: { _ in true })
    return VerdictList(walk, findings: findings ?? (fired.isEmpty ? [.allClear] : fired), judging: state.isVerdict, connection: "Wi-Fi",
                       reading: reading, shown: shown, references: ["Cloudflare", "Google"], timing: timing, stats: { members[$0] })
}

/// Pings through the router are lost as its own are, or it would only be ignoring ping.
private let unsteadyRouter: [Role: Double] = [.gateway: 0.12, .icmpIP4: 0.12, .icmpIP6: 0.12]

@Suite struct VerdictListTests {
    @Test func eachQuestionIsAskedOnce() {
        #expect(list().rows.map(\.check) == ["Connected", "Router answers", "No sign-in page", "Internet works", "IPv4 and IPv6 both work",
                                             "Ping isn't blocked", "Your DNS server answers", "shop.example.com answers"])
        #expect(list().rows.first { $0.check == "Router answers" }?.detail == "0% lost. A fault from 5%.")
        #expect(list().rows.first { $0.check == "Your DNS server answers" }?.detail == "0% lost, 33 ms. A fault from 30%, or over 250 ms.")
    }

    @Test func theInternetRowSaysItIsNotTheTarget() {
        #expect(list().rows.first { $0.check == "Internet works" }?.detail
            == "0% lost. A fault from 5% past your router. Checked with Cloudflare and Google, not your target; one answering is enough.")
    }

    @Test func bothRouterRulesMarkTheOneRow() {
        let unsteady = list(unsteadyRouter).rows.first { $0.check == "Router answers" }
        #expect(unsteady?.mark == .fault(.warn))
        #expect(unsteady?.detail.hasPrefix("12% lost.") == true)
        let all: [Role: Double] = [.gateway: 1, .icmpIP4: 1, .icmpIP6: 1, .httpsIP4: 1, .httpsIP6: 1]
        let down = list(all, shown: .network)
        #expect(down.rows.first { $0.check == "Router answers" }?.mark == .fault(.crit))
        #expect(down.rows.first { $0.check == "Internet works" }?.mark == .skipped)
    }

    @Test func aRouterThatIgnoresPingIsNoFault() {
        let row = list([.gateway: 1]).rows.first { $0.check == "Router answers" }
        #expect(row?.mark == .passed)
        #expect(row?.detail == "It ignores ping, but traffic through it arrives.")
    }

    @Test func theProvidersLossMarksInternetWorks() {
        let row = list([.icmpIP4: 0.2, .icmpIP6: 0.3, .httpsIP4: 0.2, .httpsIP6: 0.25], shown: .network).rows.first { $0.check == "Internet works" }
        #expect(row?.mark == .fault(.crit))
        #expect(row?.detail.hasPrefix("30% lost") == true)
    }

    @Test func internetWorksTellsTheLossItsHeadlineTells() {
        let lost: [Role: Double] = [.icmpIP4: 0.06, .icmpIP6: 0.1, .httpsIP4: 0.31, .httpsIP6: 0.43]
        for gateway in [0, 1.0] {
            let row = list(lost.merging([.gateway: gateway]) { $1 }, shown: .network).rows.first { $0.check == "Internet works" }
            #expect(row?.detail.hasPrefix("10% lost") == true)
        }
        // Held after the loss ended, the headline keeps its number, and so does the row.
        let held = Finding(rule: .ispLoss, domain: .isp, severity: .warn, headline: "Your provider is losing 12% of packets")
        #expect(list(findings: [held], shown: .network).rows.first { $0.check == "Internet works" }?.detail.hasPrefix("12% lost") == true)
    }

    @Test func lossTheRouterExplainsIsNotTheProviders() {
        let rows = list([.gateway: 0.28, .icmpIP4: 0.28, .icmpIP6: 0.28, .httpsIP4: 0.28, .httpsIP6: 0.28], shown: .network).rows
        #expect(rows.first { $0.check == "Router answers" }?.mark == .fault(.crit))
        #expect(rows.first { $0.check == "Internet works" }?.mark == .passed)
    }

    @Test func aReferencesOwnLossHasNoRow() {
        // As the app shows it: the Finding is dropped before the list is made.
        let rows = list([.icmpIP6: 0.07], findings: [.allClear]).rows
        #expect(rows.allSatisfy { $0.mark == .passed || $0.mark == .skipped })
        #expect(!rows.contains { $0.check.contains("host") })
    }

    @Test func aFaultThatJustBeganIsPending() {
        #expect(list(unsteadyRouter, findings: [.allClear]).rows.first { $0.check == "Router answers" }?.mark == .pending)
    }

    @Test func beforeResultsItSaysSoOnce() {
        let rows = list(state: .checking, evidence: false, findings: [Finding(rule: .checking, domain: .checking, severity: .warn, headline: "Checking the network")], shown: .network).rows
        #expect(rows.filter { $0.mark == .waiting }.map(\.check) == ["Taking measurements"])
    }

    @Test func cellularHasNoRouter() {
        let row = list(without: [.gateway]).rows.first { $0.check == "Router answers" }
        #expect(row?.mark == .skipped)
        #expect(row?.detail == "This connection has no router to check.")
    }
}
