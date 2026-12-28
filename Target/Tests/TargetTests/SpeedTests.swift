import BlinkengraphsCore
import Testing
@testable import Target

private let link = Link(interface: "en0", gateway: "192.168.1.1")

private func speed(_ mbps: Double, pings: [ProbeResult] = []) -> Speed {
    Speed(mbps: mbps, began: 100, at: 108, link: link, pings: pings)
}

private func fine(_ severity: Severity = .ok) -> Answer {
    let p = plan("Cloudflare")
    let reading = TargetReading(p, stats: Dictionary(uniqueKeysWithValues: p.items.map {
        ($0.probe, ProbeStats(loss: 0, rttMs: 20, baselineMs: 20, jitterMs: nil))
    }), notSent: [:], answered: { _ in true })
    let findings = severity == .ok ? [Finding.allClear] : [Finding(rule: .ispLoss, domain: .isp, severity: severity, headline: "ISP")]
    return Answer(state: .judged, findings: findings, shown: severity == .ok ? .fine : .network, reading: reading,
                  device: "Apple TV", connection: .wifi) { _ in nil }
}

@Suite struct SpeedTests {
    @Test func theStartIsLeftOut() {
        var m = SpeedMeter()
        #expect(m.mbps == nil)
        // 1 Mbps for two seconds, then 80.
        for i in 1...4 { m.add(bytes: i * 62_500, at: Double(i) * 0.5) }
        for i in 1...12 { m.add(bytes: 250_000 + i * 5_000_000, at: 2 + Double(i) * 0.5) }
        #expect(m.mbps == 80)
    }

    @Test func aTestThatEndsAtItsDataLimitStillReads() {
        var m = SpeedMeter()
        m.add(bytes: 50_000_000, at: 0.5)
        m.add(bytes: 100_000_000, at: 1)
        #expect(m.mbps == 800)
    }

    @Test func gradesFollowTheVideo() {
        #expect(speed(7.9).grade == "Too slow for HD video")
        #expect(speed(8).grade == "Enough for HD video, not for 4K")
        #expect(speed(15).grade == "Enough for 4K video")
        #expect(speed(3.14).text == "3.1 Mbps")
        #expect(speed(94.6).text == "95 Mbps")
    }

    @Test func theRouterIsComparedWithItself() {
        let pings = [4.0, 5, 4].enumerated().map { ProbeResult(at: 90 + Double($0.offset), rttMs: $0.element) }
            + [80.0, 90, 85].enumerated().map { ProbeResult(at: 101 + Double($0.offset), rttMs: $0.element) }
        #expect(speed(50, pings: pings).router?.before == 4)
        #expect(speed(50, pings: pings).router?.during == 85)
        #expect(speed(50).router == nil)
    }

    @Test func slowIsTheAnswerOnlyWhenNothingIsLost() {
        let slow = fine().with(speed(3), device: "Apple TV", connection: .wifi)
        #expect(slow.headline == "Your internet is slow")
        #expect(slow.severity == .warn)
        #expect(slow.reason == "Nothing is lost, but it downloads at 3.0 Mbps, and HD video needs 8.")
        #expect(fine(.crit).with(speed(3), device: "Apple TV", connection: .wifi) == fine(.crit))
        let fast = fine().with(speed(95), device: "Apple TV", connection: .wifi)
        #expect(fast.headline == "Your internet is working")
        #expect(fast.reason == "The internet answers in 20 ms.\nIt downloads at 95 Mbps.")
        let both = Speed(mbps: 95, upload: 22, began: 100, at: 116, link: link, pings: [])
        #expect(fine().with(both, device: "Apple TV", connection: .wifi).reason == "The internet answers in 20 ms.\nIt downloads at 95 Mbps and uploads at 22 Mbps.")
        #expect(fast.advice == nil, "nothing is wrong and no one site was asked about")
    }
}
