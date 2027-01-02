import BlinkengraphsCore
import Testing
import Target

private func finding(_ rule: Rule, _ domain: FaultDomain, _ headline: String) -> Finding {
    Finding(rule: rule, domain: domain, severity: .warn, headline: headline)
}

@Suite struct PlainVerdictTests {
    private let reference = finding(.remoteLoss, .remote, "1.1.1.1 is losing 5% of packets")
    private let isp = finding(.ispLoss, .isp, "Your provider is losing 28% of packets")

    @Test func aReferencesOwnLossIsNoNews() {
        #expect(PlainVerdict.relevant([reference]) == [.allClear])
        #expect(PlainVerdict.relevant([isp, reference]) == [isp])
        #expect(PlainVerdict.relevant([.allClear]) == [.allClear])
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
        #expect(AddressField(none, supported: true).isMissing)
        #expect(!AddressField(none, supported: false).isMissing && !AddressField(nil, supported: true).isMissing)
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
