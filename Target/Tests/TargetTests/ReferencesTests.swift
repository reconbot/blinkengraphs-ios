import BlinkengraphsCore
import Testing
@testable import Target

private func hosts(_ target: String, _ role: Role = .httpsIP4) -> [String] {
    plan(target).config.references[role]!.map(\.url.host)
}

@Suite struct ReferencesTests {
    @Test func twoHostsStandForTheInternetAndNeverTheTarget() {
        #expect(hosts("shop.example.com") == ["1.1.1.1", "8.8.8.8"])
        #expect(hosts("shop.example.com", .httpsIP6) == ["2606:4700:4700::1111", "2001:4860:4860::8888"])
        #expect(hosts("Google") == ["1.1.1.1"])
        #expect(hosts("Cloudflare") == ["8.8.8.8"])
        // Named by its IPv6 address, it is the same host.
        #expect(hosts("2606:4700:4700::1111") == ["8.8.8.8"])
        #expect(hosts("https://1.1.1.1:8443") == ["8.8.8.8"])
    }

    @Test func googleIsNeverPingedUnlessItIsTheTarget() {
        func pinged(_ target: String) -> Set<String> {
            Set(plan(target).config.schedule(maxTimeoutMs: 1000, supports: { !$0.scheme.isLocal })
                .filter { $0.probe.scheme == .icmp }.map(\.probe.host))
        }
        #expect(pinged("shop.example.com") == ["gateway", "1.1.1.1", "2606:4700:4700::1111", "shop.example.com"])
        #expect(pinged("Cloudflare") == ["gateway", "1.1.1.1", "2606:4700:4700::1111"])
        #expect(hosts("Cloudflare", .icmpIP4).isEmpty)
        // Cloudflare's pings are the target's alone, never evidence about the internet.
        #expect(!plan("Cloudflare").config.schedule(maxTimeoutMs: 1000, supports: { !$0.scheme.isLocal }).contains { $0.role?.isICMP == true })
    }

    @Test func oneSilentHostIsNotTheInternetsFault() {
        let cloudflare = ["1.1.1.1", "2606:4700:4700::1111"], google = ["8.8.8.8", "2001:4860:4860::8888"]
        for (target, down, expected) in [("Cloudflare", cloudflare, [Rule?.none]), ("Cloudflare", google, [.internetUnreachable]),
                                         ("shop.example.com", google, [Rule?.none]),
                                         ("shop.example.com", cloudflare + google, [.internetUnreachable])] {
            var m = Measurements(defaults: defaults, settle: 0)
            m.setConfig(plan(target).config, supports: { !$0.scheme.isLocal })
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
        func names(_ target: String) -> [String] {
            let p = plan(target)
            return p.layout(p.config.schedule(maxTimeoutMs: 1000)).referenceNames
        }
        #expect(names("shop.example.com") == ["Cloudflare", "Google"])
        #expect(names("Cloudflare") == ["Google"])
    }

    @Test func onATVAMemberOfTheirOwnStaysAndTheTargetLeaves() {
        var own = defaults.probeConfig
        let i = own.diagnostics.members.firstIndex { $0.role == .icmpIP4 }!
        own.diagnostics.members[i].entry = ProbeEntry(url: Probe("icmp://192.0.2.1")!, label: "Mine")
        let both = plan("Cloudflare").config(beside: own)
        #expect(both.references[.icmpIP4]?.map(\.url.host) == ["192.0.2.1"])
        #expect(both.references[.httpsIP6]?.map(\.url.host) == ["2001:4860:4860::8888"])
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
        #expect(layout.referenceNames == ["Google"])
        #expect(layout.entries.suffix(2).allSatisfy { !$0.graphed })
    }
}
