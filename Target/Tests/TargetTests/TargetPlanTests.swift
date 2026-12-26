import BlinkengraphsCore
import Foundation
import Testing
@testable import Target

let defaults: Defaults = {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../..").standardized
    return try! Defaults.decode(Data(contentsOf: root.appendingPathComponent("spec/defaults.json")),
                                override: Data(contentsOf: root.appendingPathComponent("defaults.override.json")))
}()

func plan(_ text: String, _ change: (inout TargetOptions) -> Void = { _ in }) -> TargetPlan {
    var o = TargetOptions()
    change(&o)
    return TargetPlan(PingTarget(text)!, options: o, defaults: defaults.probeConfig)
}

@Suite struct TargetPlanTests {
    @Test func aNameIsCheckedEveryWayOverBothVersions() {
        let p = plan("shop.example.com")
        #expect(p.items.map(\.probe.url) == [
            "icmp://shop.example.com?family=ip4", "icmp://shop.example.com?family=ip6",
            "https://shop.example.com/?family=ip4", "https://shop.example.com/?family=ip6",
            "dns://shop.example.com?family=ip4",
        ])
        #expect(p.items.map(\.label) == ["Ping IPv4", "Ping IPv6", "HTTPS IPv4", "HTTPS IPv6", "DNS"])
        #expect(p.traces.map(\.url) == ["trace://shop.example.com?family=ip4", "trace://shop.example.com?family=ip6"])
    }

    @Test func anAddressHasOneVersion() {
        #expect(plan("192.168.1.10:22").items.map(\.probe.url)
            == ["icmp://192.168.1.10", "https://192.168.1.10/", "dns://192.168.1.10", "tcp://192.168.1.10:22"])
    }

    @Test func aWebLinkKeepsItsSchemeAndPort() {
        #expect(plan("http://10.0.0.5:8080/admin").items.map(\.probe.url) == ["icmp://10.0.0.5", "http://10.0.0.5:8080/", "dns://10.0.0.5"])
    }

    @Test func theRouterIsNotTraced() {
        let p = plan("gateway")
        #expect(p.traces.isEmpty)
        #expect(p.items.map(\.probe.url) == ["icmp://gateway", "https://gateway/", "dns://gateway"])
    }

    @Test func cloudflareRunsNothingTwice() {
        let running = plan("Cloudflare").config.schedule(maxTimeoutMs: defaults.maxTimeoutMs, supports: { !$0.scheme.isLocal })
        #expect(Set(running.map(\.probe)).count == running.count)
        // The 12 network members: the target's Hop Traces stand in for Diagnostics' two.
        #expect(running.count == 12)
    }

    @Test func advancedReachesEveryProbe() {
        let p = plan("example.com") { $0.via = "Cellular"; $0.intervalMs = 5000; $0.ipVersion = .ip4; $0.off = [.dns]; $0.port = 22 }
        #expect(p.items.map(\.label) == ["Ping", "HTTPS", "TCP 22"])
        let running = p.config.schedule(maxTimeoutMs: defaults.maxTimeoutMs, supports: { !$0.scheme.isLocal })
        #expect(running.allSatisfy { $0.probe.via == "Cellular" })
        #expect(!running.contains { $0.probe.family == .ip6 })
        #expect(running.allSatisfy { $0.intervalMs >= 5000 })
        #expect(p.config.diagnostics.intervalMs == 1000, "the Verdict still runs every second")
    }

    @Test func onATVItRunsBesideWhatThePersonSetUp() {
        var own = defaults.probeConfig
        own.groups = [ProbeGroup(name: "Mine", intervalMs: 5000, probes: [ProbeEntry(url: Probe("icmp://192.0.2.1")!)])]
        let both = plan("shop.example.com").config(beside: own)
        #expect(both.diagnostics == own.diagnostics)
        #expect(both.groups.map(\.name) == ["Mine", "shop.example.com"])
    }

    @Test func aTypedPortWinsOverTheOneInAdvanced() {
        #expect(plan("nas:22") { $0.port = 80 }.items.last?.probe.url == "tcp://nas:22?family=ip4")
    }

    @Test func onlyTheTargetIsGraphed() {
        let p = plan("Cloudflare")
        let layout = p.layout(p.config.schedule(maxTimeoutMs: defaults.maxTimeoutMs, supports: { !$0.scheme.isLocal }))
        #expect(layout.entries.filter(\.graphed).map(\.label).sorted() == ["DNS", "HTTPS IPv4", "HTTPS IPv6", "Ping IPv4", "Ping IPv6"])
        #expect(Set(layout.entries.map(\.slot)).count == layout.entries.count)
        #expect(layout.traced.map(\.label) == ["Cloudflare IPv4", "Cloudflare IPv6"])
    }

    @Test func theVerdictNamesProbesInPlainWords() {
        for via in ["auto", "Wi-Fi"] {
            let p = plan("example.com") { $0.via = via }
            let layout = p.layout(p.config.schedule(maxTimeoutMs: defaults.maxTimeoutMs, supports: { !$0.scheme.isLocal }))
            func url(_ role: Role) -> String { layout.entries.first { $0.role == role }!.probe.url }
            #expect(layout.plain("Gateway OK, \(url(.httpsIP6)) losing 24%: ISP problem") == "Gateway OK, Cloudflare HTTPS IPv6 losing 24%: ISP problem")
            #expect(layout.plain("ICMP: \(url(.icmpIP4)) 0%, \(url(.icmpIP6)) 0%") == "ICMP: Cloudflare ping 0%, Cloudflare ping IPv6 0%")
            #expect(layout.plain("\(url(.gateway)) 0% lost") == "Router 0% lost")
        }
    }
}
