import BlinkengraphsCore
import Testing
@testable import Target

private let timing = SettlingTiming(sustainS: 3, holdS: 10)
private func stats(_ loss: Double) -> ProbeStats { ProbeStats(loss: loss, rttMs: loss < 1 ? 20 : nil, baselineMs: nil, jitterMs: nil) }

/// `losses` by row; nil has never answered.
private func reading(_ text: String, _ losses: [Double?], _ version: TargetOptions.IPVersion = .ip4) -> TargetReading {
    let p = plan(text) { $0.ipVersion = version }
    let by = Dictionary(uniqueKeysWithValues: zip(p.items.map(\.probe), losses))
    return TargetReading(p, stats: by.mapValues { stats($0 ?? 1) }, notSent: [:], answered: { by[$0]! != nil })
}

private func settled(_ r: TargetReading, _ findings: [Finding] = [.allClear], state: VerdictState = .judged) -> TargetJudge.Shown {
    var j = TargetJudge()
    _ = j.judge(r, state: state, findings: findings, clock: 0, timing: timing)
    return j.judge(r, state: state, findings: findings, clock: 3, timing: timing)
}

private let isp = Finding(rule: .ispLoss, domain: .isp, severity: .crit, headline: "ISP")

@Suite struct TargetJudgeTests {
    @Test func aCheckThatNeverAnsweredCountsForNothing() {
        #expect(settled(reading("shop.example.com", [nil, 0, nil])) == .fine)
        #expect(reading("shop.example.com", [nil, 0, nil]).rows.map(\.state)[0] == .waiting)
    }

    @Test func nothingAnsweredYetIsNotAllClear() {
        #expect(settled(reading("shop.example.com", [nil, nil, nil])) == .waiting)
    }

    @Test func oneThatAnsweredAndStoppedIsAFault() {
        guard case .fault(let f) = settled(reading("shop.example.com", [nil, 1, nil])) else { Issue.record("no fault"); return }
        #expect(f.headline == "shop.example.com stopped answering")
        #expect(f.severity == .crit)
        guard case .fault(let part) = settled(reading("shop.example.com", [0, 0, 1])) else { Issue.record("no fault"); return }
        #expect(part.headline == "shop.example.com stopped answering DNS")
        #expect(part.severity == .warn)
        guard case .fault(let loss) = settled(reading("shop.example.com", [0.1, 0, nil])) else { Issue.record("no fault"); return }
        #expect(loss.headline == "shop.example.com is losing 10% of Ping")
    }

    /// Losses in the app's order: ping over IPv4 and IPv6, HTTPS over both, DNS.
    @Test(arguments: [
        ("Cloudflare", [0, 0.07, 0, 0, 0], "IPv6 to Cloudflare is losing 7%; IPv4 is fine"),
        ("Cloudflare", [0.03, 0.07, 0, 0.1, 0.03], "IPv6 to Cloudflare is losing 10%; IPv4 is fine"),
        ("shop.example.com", [0.07, 0, 0, 0, 0], "IPv4 to shop.example.com is losing 7%; IPv6 is fine"),
        // Both lose, or the DNS check does, which runs over one version only.
        ("Cloudflare", [0.07, 0.1, 0, 0, 0], "Cloudflare is losing 10% of Ping IPv6"),
        ("Cloudflare", [0, 0, 0, 0, 0.1], "Cloudflare is losing 10% of DNS"),
        // Nothing over IPv4 has answered, so it can't be called fine.
        ("Cloudflare", [nil, 0.07, nil, 0, nil], "Cloudflare is losing 7% of Ping IPv6"),
    ] as [(String, [Double?], String)])
    func lossOnOneIPVersionNamesIt(_ target: String, _ losses: [Double?], _ headline: String) {
        guard case .fault(let f) = settled(reading(target, losses, .both)) else { Issue.record("no fault"); return }
        #expect(f.headline == headline)
        #expect(f.severity == .warn)
    }

    @Test func lossOnOneIPVersionBlamesNobody() {
        func note(_ target: String, _ losses: [Double?]) -> String? {
            guard case .fault(let f) = settled(reading(target, losses, .both)) else { return "no fault" }
            return PlainVerdict.oneVersionNote(f, PingTarget(target)!)
        }
        #expect(note("Cloudflare", [0, 0.07, 0, 0, 0]) == "IPv4 works, so you may not notice. The loss could be at Cloudflare or in your provider's IPv6.")
        #expect(note("nas.local", [0.07, 0, 0, 0, 0]) == "IPv6 works, so you may not notice. The loss could be at nas.local or in your network's IPv4.")
        #expect(note("Cloudflare", [0.07, 0.07, 0, 0, 0]) == nil)
    }

    @Test func aNetworkFaultExplainsAnInternetTargetButNotTheLAN() {
        #expect(settled(reading("shop.example.com", [1, 1, 1]), [isp]) == .network)
        guard case .fault = settled(reading("nas.local", [1, 1, 1]), [isp]) else { Issue.record("no fault"); return }
        let lan = Finding(rule: .gatewayUnreachable, domain: .lan, severity: .crit, headline: "LAN")
        #expect(settled(reading("nas.local", [1, 1, 1]), [lan]) == .network)
    }

    @Test func anotherHostsLossExcusesNothing() {
        let cloudflare = Finding(rule: .remoteLoss, domain: .remote, severity: .warn, headline: "icmp://1.1.1.1 losing 5%")
        guard case .fault = settled(reading("shop.example.com", [1, 1, 1]), [cloudflare]) else { Issue.record("no fault"); return }
        #expect(settled(reading("shop.example.com", [0, 0, 0]), [cloudflare]) == .fine)
    }

    @Test func aBlipWaitsAndPausesDropIt() {
        var j = TargetJudge()
        let down = reading("shop.example.com", [1, 1, 1])
        #expect(j.judge(down, state: .judged, findings: [.allClear], clock: 0, timing: timing) == .fine)
        #expect(j.judge(down, state: .paused, findings: [], clock: 3, timing: timing) == .network)
        #expect(j.judge(down, state: .judged, findings: [.allClear], clock: 4, timing: timing) == .fine)
    }

    @Test func thePathFollowsACheckThatStillAnswers() {
        #expect(reading("shop.example.com", [1, 0, nil]).lead?.item.check == .web)
        #expect(reading("shop.example.com", [nil, nil, nil]).lead == nil)
    }
}
