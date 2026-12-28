import BlinkengraphsCore
import Testing
@testable import Target

/// What the app would say, with the Verdict's own rules run on these losses and the target following
/// the internet's unless given.
private func answer(_ target: String = "shop.example.com", router: Double? = 0, internet: Double = 0, https: Double? = nil, target own: Double? = nil,
                    dns: Double = 0, portal: Bool = false, vpn: Bool = false, on connection: Answer.Connection = .wifi, provider: String? = nil) -> Answer {
    func stats(_ loss: Double) -> ProbeStats { ProbeStats(loss: loss, rttMs: loss < 1 ? 20 : nil, baselineMs: 20, jitterMs: nil) }
    let web = https ?? internet
    var by: [Role: ProbeStats] = [.icmpIP4: stats(internet), .icmpIP6: stats(internet), .httpsIP4: stats(web), .httpsIP6: stats(web), .systemDNS: stats(dns)]
    by[.gateway] = router.map(stats)
    let members = defaults.probeConfig.diagnostics.members.compactMap { m in
        by[m.role].map { VerdictInput.Member(role: m.role, url: m.entry.url, stat: $0) }
    }
    var findings = Verdict.evaluate(VerdictInput(diagnostics: members, viaVPN: vpn, captivePortal: portal))
    let p = plan(target)
    let reading = TargetReading(p, stats: Dictionary(uniqueKeysWithValues: p.items.map { ($0.probe, stats(own ?? web)) }), notSent: [:], answered: { _ in true })
    var judge = TargetJudge()
    _ = judge.judge(reading, state: .judged, findings: findings, clock: 0, timing: defaults.verdict)
    let shown = judge.judge(reading, state: .judged, findings: findings, clock: 60, timing: defaults.verdict)
    if case .fault(let f) = shown { findings = [f] + findings.filter { $0.rule != nil } }
    return Answer(state: .judged, findings: findings, shown: shown, reading: reading, device: "Apple TV", connection: connection, provider: provider) { by[$0] }
}

@Suite struct AnswerTests {
    @Test func badWiFiIsBlamedThoughTheVerdictLeadsWithTheProvider() {
        let a = answer(router: 0.28, internet: 0.3)
        #expect(a.headline == "Your Wi-Fi is dropping data")
        #expect(a.reason.hasPrefix("28% of what this Apple TV sends"))
        #expect(a.severity == .crit)
        #expect(a.also == nil, "the internet's loss is the Wi-Fi's")
    }

    @Test func aCableIsNotCalledWiFi() {
        let a = answer(router: 0.1, internet: 0.1, on: .ethernet)
        #expect(a.headline == "Your Ethernet connection is dropping data")
        #expect(a.severity == .warn)
        #expect(a.advice?.contains("another cable") == true)
    }

    @Test func aProviderThatLosesMoreThanTheWiFiIsBlamed() {
        #expect(answer(router: 0.06, internet: 1).headline == "Your internet is down")
        #expect(answer(router: 0.06, internet: 0.4).headline == "Your internet provider is losing data")
        #expect(answer(router: 0.06, internet: 1).reason == "Nothing past your router answers.")
        #expect(answer(router: 0.06, internet: 0.4).reason == "Data sent past your router gets lost.")
    }

    @Test func bothAtFaultNamesTheNearestAndTheOther() {
        let a = answer(router: 0.3, internet: 0.45)
        #expect(a.headline == "Your Wi-Fi is dropping data")
        #expect(a.also == "Your internet provider is losing data too.")
    }

    @Test func aRouterThatIgnoresPingsIsNotBadWiFi() {
        #expect(answer(router: 1).headline == "Your internet is working")
        #expect(answer(router: 0.3).headline == "Your internet is working")
        #expect(answer(router: 1, internet: 0.3).headline == "Data is getting lost on the way to the internet")
    }

    @Test func pingFilteredComparesHTTPS() {
        #expect(answer(router: 0, internet: 1, https: 0).headline == "Your internet is working")
        #expect(answer(router: 0.2, internet: 1, https: 0.04).headline == "Your internet is working")
    }

    @Test func eachPlaceHasItsAnswer() {
        #expect(answer(router: 1, internet: 1).headline == "Your Wi-Fi isn't working")
        #expect(answer(internet: 1).headline == "Your internet is down")
        #expect(answer(internet: 1).reason.hasPrefix("Your Wi-Fi is fine"))
        // The live number ends its line, so its digits move no other words.
        #expect(answer(internet: 0.3).reason.hasSuffix(" ms.\nThe loss starts past it."))
        #expect(answer(internet: 0.3).headline == "Your internet provider is losing data")
        #expect(answer(internet: 1, portal: true).headline == "This network wants you to sign in")
        #expect(answer(dns: 1).headline == "Apps can't find their servers")
        #expect(answer(internet: 1, vpn: true).headline == "Your VPN is the problem")
    }

    @Test func theServiceIsBlamedOnlyOnAGoodNetwork() {
        let a = answer(target: 1)
        #expect(a.headline == "shop.example.com stopped answering")
        #expect(a.reason == "Your internet is fine, so the problem is at shop.example.com.")
        #expect(answer(internet: 1, target: 1).headline == "Your internet is down")
    }

    @Test func workingSaysNoMoreThanThat() {
        let a = answer()
        #expect(a.severity == .ok)
        #expect(a.reason == "shop.example.com answers in 20 ms.")
        #expect(a.advice == nil)
        #expect(answer("Cloudflare").reason == "The internet answers in 20 ms.")
    }

    @Test func aProviderNameThatWouldHideTheAnswerIsLeftOut() {
        for name in [String(repeating: "W", count: 41), String(repeating: "\u{FDFA}", count: 10), String(repeating: "\u{FDFD}", count: 10)] {
            #expect(answer(internet: 0.3, provider: name).headline == "Your internet provider is losing data")
        }
    }

    @Test func aProviderThatIsKnownIsNamed() {
        #expect(answer(internet: 0.3, provider: "Verizon").headline == "Verizon is losing data")
        #expect(answer(internet: 0.3, provider: "Verizon").advice?.hasSuffix("call Verizon.") == true)
        #expect(answer(router: 0.3, internet: 0.45, provider: "Verizon").also == "Verizon is losing data too.")
        #expect(answer(internet: 1, provider: "Verizon").advice?.contains("the Verizon app") == true)
        #expect(answer(internet: 1).advice?.contains("your provider's app") == true)
    }

    @Test func nothingJudgedTakesNoSeverity() {
        let reading = TargetReading(plan("shop.example.com"), stats: [:], notSent: [:], answered: { _ in false })
        func said(_ state: VerdictState) -> Answer {
            Answer(state: state, findings: [], shown: .network, reading: reading, device: "Apple TV", connection: .wifi) { _ in nil }
        }
        #expect(said(.checking).severity == nil)
        #expect(said(.off).advice != nil)
        #expect(said(.offline("No network")).headline == "This Apple TV isn't connected")
        let waiting = Answer(state: .judged, findings: [.allClear], shown: .waiting, reading: reading, device: "Apple TV", connection: .wifi) { _ in nil }
        #expect(waiting.headline == "No answer from shop.example.com yet")
        #expect(waiting.severity == nil)
    }
}
