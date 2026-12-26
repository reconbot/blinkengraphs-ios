import BlinkengraphsCore
import Testing
import Target

private func finding(_ rule: Rule, _ domain: FaultDomain, _ headline: String) -> Finding {
    Finding(rule: rule, domain: domain, severity: .warn, headline: headline)
}

@Suite struct PlainVerdictTests {
    private let shop = PingTarget("shop.example.com")!
    private let cloudflare = finding(.remoteLoss, .remote, "icmp://1.1.1.1 losing 5%, icmp://[2606:4700:4700::1111] fine: problem is on their side")
    private let isp = finding(.ispLoss, .isp, "Gateway OK, https://[2606:4700:4700::1111]/ losing 28%: ISP problem")

    @Test func cloudflaresOwnLossIsNewsOnlyWhenItIsTheTarget() {
        #expect(PlainVerdict.relevant([cloudflare], to: shop) == [.allClear])
        #expect(PlainVerdict.relevant([cloudflare], to: .cloudflare) == [cloudflare])
        #expect(PlainVerdict.relevant([isp, cloudflare], to: shop) == [isp])
        #expect(PlainVerdict.relevant([.allClear], to: shop) == [.allClear])
    }

    @Test func headlinesNameNoAddress() {
        #expect(PlainVerdict.headline(isp) == "Your provider is losing 28% of packets")
        #expect(PlainVerdict.headline(finding(.ispLoss, .vpn, "icmp://1.1.1.1 losing 9% through VPN: VPN or its exit problem"))
            == "Your VPN is losing 9% of packets")
        #expect(PlainVerdict.headline(cloudflare) == "Cloudflare is losing 5% of packets")
        #expect(PlainVerdict.headline(finding(.lanUnstable, .lan, "Local network unstable: gateway losing 12%"))
            == "Losing 12% of packets on the way to your router")
        #expect(PlainVerdict.headline(finding(.dns, .dns, "Your DNS server is slow (310 ms); dns://1.1.1.1 answers fine"))
            == "Your DNS server is slow (310 ms)")
    }

    @Test func beforeAResultItIsTakingMeasurements() {
        #expect(PlainVerdict.headline(finding(.checking, .checking, "Checking the network")) == "Taking measurements")
        #expect(PlainVerdict.headline(finding(.resuming, .paused, "Resuming measurements")) == "Taking measurements")
    }

    @Test func theTargetsOwnFaultKeepsItsWords() {
        #expect(PlainVerdict.headline(finding(.remoteLoss, .remote, "shop.example.com is losing 10% of Ping")) == "shop.example.com is losing 10% of Ping")
        #expect(PlainVerdict.headline(.allClear) == Finding.allClear.headline)
    }
}

@Suite struct AddressFieldTests {
    private let agree = PublicAddressReading(state: .agree, address: "203.0.113.7", asn: "64500")

    @Test func anAddressIsShownAndCanBeCopied() {
        let f = AddressField(agree, supported: true)
        #expect(f.text == "203.0.113.7" && f.isAddress && f.note == nil)
    }

    @Test func unsupportedFailedAndPendingReadApart() {
        let none = PublicAddressReading(state: .none)
        #expect(AddressField(none, supported: false).text == "Not supported by this network")
        #expect(AddressField(nil, supported: false).text == "Not supported by this network")
        #expect(AddressField(none, supported: true).text == "Couldn't get it")
        #expect(AddressField(nil, supported: true).text == "Looking it up…")
        #expect(!AddressField(none, supported: true).isAddress)
    }

    @Test func aBlockedLookupSaysWhy() {
        #expect(AddressField(nil, supported: false, blocked: .offline).text == "Offline")
        #expect(AddressField(nil, supported: true, blocked: .signIn).text == "Known after you sign in")
        #expect(AddressField(nil, supported: true, blocked: .pinned).text == "Not looked up")
    }

    @Test func anIPv6OnlyNetworkSaysWhatIPv4SitesSee() {
        let f = AddressField(PublicAddressReading(state: .nat64, address: "192.0.2.44"), supported: false)
        #expect(f.text == "Not supported by this network")
        #expect(f.note == "IPv4 sites see 192.0.2.44, shared by your provider.")
    }

    @Test func aSecondPathIsNoted() {
        let f = AddressField(PublicAddressReading(state: .differ, dns: "198.51.100.23", https: "203.0.113.7"), supported: true)
        #expect(f.text == "203.0.113.7")
        #expect(f.note == "DNS lookups leave from 198.51.100.23.")
    }
}

@Suite struct AnsweringHopsTests {
    private func hop(_ ttl: Int, _ addr: String?, _ loss: Double) -> HopRow {
        HopRow(ttl: ttl, addr: addr, sent: 25, loss: loss, lastMs: nil, bestMs: nil, avgMs: nil, p95Ms: nil, worstMs: nil)
    }

    @Test func aSilentRouterIsNotTheProvider() {
        let hops = [hop(1, "192.168.1.1", 0), hop(2, "198.51.100.1", 0), hop(3, nil, 1), hop(4, "198.51.100.9", 0.04), hop(5, "203.0.113.80", 0.04)]
        #expect(PathLine.ispHop(hops.answering, targetLosing: true)?.ttl == 4)
        // The last row stays last, answered or not.
        #expect([hop(1, "192.168.1.1", 0), hop(2, "198.51.100.1", 0), hop(3, nil, 1)].answering.map(\.ttl) == [1, 2, 3])
    }
}
