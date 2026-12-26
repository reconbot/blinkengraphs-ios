import BlinkengraphsCore
import Testing
@testable import Target

private func hosts(_ target: String, _ role: Role = .icmpIP4) -> [String] {
    plan(target).config.references[role]!.map(\.url.host)
}

@Suite struct ReferencesTests {
    @Test func twoHostsStandForTheInternetAndNeverTheTarget() {
        #expect(hosts("shop.example.com") == ["1.1.1.1", "9.9.9.9"])
        #expect(hosts("Cloudflare") == ["9.9.9.9", "208.67.222.222"])
        #expect(hosts("Cloudflare", .icmpIP6) == ["2620:fe::fe", "2620:119:35::35"])
        #expect(hosts("9.9.9.9") == ["1.1.1.1", "208.67.222.222"])
        // Named by its IPv6 address, it is the same host.
        #expect(hosts("2606:4700:4700::1111") == ["9.9.9.9", "208.67.222.222"])
        #expect(hosts("https://1.1.1.1:8443") == ["9.9.9.9", "208.67.222.222"])
    }

    @Test func eachKeepsItsMembersScheme() {
        #expect(plan("Cloudflare").config.references[.httpsIP6]!.map(\.url.url) == ["https://[2620:fe::fe]/", "https://[2620:119:35::35]/"])
    }

    @Test func oneSilentHostIsNotTheInternetsFault() {
        for (down, expected) in [(["9.9.9.9", "2620:fe::fe"], [Rule?.none]),
                                 (["9.9.9.9", "2620:fe::fe", "208.67.222.222", "2620:119:35::35"], [.internetUnreachable])] {
            var m = Measurements(defaults: defaults, settle: 0)
            m.setConfig(plan("Cloudflare").config, supports: { !$0.scheme.isLocal })
            let wifi = Link(interface: "en0", gateway: "192.168.1.1")
            m.setPath(link: wifi, up: true, viaVPN: false)
            m.resume(at: 1000)
            for t in 1001...1010 {
                for s in m.schedule where s.role == .gateway || s.role?.isInternet == true {
                    m.commit(.init(start: Double(t), end: Double(t) + 0.1, link: wifi, probe: s.probe,
                                   outcome: down.contains(s.probe.host) ? .failure : .success(ms: 12)))
                }
            }
            m.judgeSettled(now: 1011)
            #expect(m.snapshot(now: 1011).findings.map(\.rule) == expected)
        }
    }

    @Test func theRowsNameThemAsAPersonDoes() {
        let p = plan("Cloudflare")
        #expect(p.layout(p.config.schedule(maxTimeoutMs: 1000)).referenceNames == ["Quad9", "OpenDNS"])
    }

    @Test func onATVAMemberOfTheirOwnStaysAndTheTargetLeaves() {
        var own = defaults.probeConfig
        let i = own.diagnostics.members.firstIndex { $0.role == .icmpIP4 }!
        own.diagnostics.members[i].entry = ProbeEntry(url: Probe("icmp://192.0.2.1")!, label: "Mine")
        let both = plan("Cloudflare").config(beside: own)
        #expect(both.references[.icmpIP4]?.map(\.url.host) == ["192.0.2.1", "9.9.9.9"])
        #expect(both.references[.icmpIP6]?.map(\.url.host) == ["2620:fe::fe", "2620:119:35::35"])
    }

    @Test func onATVDetailsGraphsWhatItDidBefore() {
        let p = plan("Cloudflare"), own = defaults.probeConfig
        func shown(_ c: ProbeConfig) -> ProbeLayout {
            p.details(ProbeLayout(c.schedule(maxTimeoutMs: 1000, supports: { !$0.scheme.isLocal })), diagnostics: defaults.diagnostics)
        }
        let layout = shown(p.config(beside: own))
        let before = ProbeLayout(own.schedule(maxTimeoutMs: 1000, supports: { !$0.scheme.isLocal }))
        let old = before.entries.map { "\($0.slot) \($0.label) \($0.probe.url) \($0.graphed)" }
        #expect(layout.entries.prefix(old.count).map { "\($0.slot) \($0.label) \($0.probe.url) \($0.graphed)" } == old)
        #expect(layout.referenceNames == ["Quad9", "OpenDNS"])
        #expect(layout.entries.suffix(8).allSatisfy { !$0.graphed })
    }
}
