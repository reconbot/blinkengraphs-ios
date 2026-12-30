import Testing
@testable import Target

@Suite struct PingTargetTests {
    @Test(arguments: [
        ("example.com", "example.com", nil), (" Example.COM. ", "example.com", nil),
        ("https://shop.example.com/cart?id=4#top", "shop.example.com", nil),
        ("https://user:pw@example.com:8443/x", "example.com", 8443),
        ("http://nas.local:8080", "nas.local", 8080), ("https://example.com:443/", "example.com", nil),
        ("nas:22", "nas", 22), ("ssh://git@example.com:22", "example.com", 22),
        ("example.com/path", "example.com", nil),
        ("192.168.1.10", "192.168.1.10", nil), ("192.168.1.10:53", "192.168.1.10", 53),
        ("2001:DB8::1", "2001:db8::1", nil), ("[2001:db8::1]", "2001:db8::1", nil),
        ("https://[2001:db8::1]:8443/", "2001:db8::1", 8443),
        ("cloudflare", "one.one.one.one", nil), ("Google", "dns.google", nil), ("1.1.1.1", "1.1.1.1", nil), ("my router", "gateway", nil),
    ] as [(String, String, Int?)])
    func reads(text: String, host: String, port: Int?) throws {
        let t = try #require(PingTarget(text))
        #expect(t.host == host)
        #expect(t.port == port)
        #expect(PingTarget(t.text) == t, "typed again, \(t.text) gives the same target")
    }

    @Test(arguments: ["", "  ", "https://", "two words", "1.2.3", "nas:99999", "system", "a..b"])
    func refuses(text: String) { #expect(PingTarget(text) == nil) }

    @Test(arguments: [("Mail.example.com", "mail.example.com"), ("ns1.example.net.", "ns1.example.net"), ("nas.local", "nas.local")])
    func takesAFoundHostname(text: String, host: String) { #expect(PingTarget.hostname(text)?.text == host) }

    @Test(arguments: ["*.example.com", "gateway", "google", "Example Hosting, Inc.", "192.0.2.1", "1.1.1.1", "2001:db8::1",
                      "example.com:25", "https://example.com", "user@example.com", "example.com/path", "localhost", ".", ""])
    func leavesOtherFoundText(text: String) { #expect(PingTarget.hostname(text) == nil) }

    @Test func namesTheKnownOnes() {
        #expect(PingTarget("1.1.1.1")?.name == "Cloudflare")
        #expect(PingTarget("https://one.one.one.one/") == .cloudflare)
        #expect(PingTarget("1.1.1.1")?.isPreset == false)
        #expect(PingTarget("1.0.0.1")?.name == "1.0.0.1")
    }

    @Test(arguments: [("gateway", true), ("nas", true), ("nas.local", true), ("10.1.2.3", true), ("172.32.0.1", false),
                      ("fd00::1", true), ("8.8.8.8", false), ("example.com", false), ("2606:4700:4700::1111", false)])
    func knowsTheLAN(text: String, local: Bool) { #expect(PingTarget(text)?.isLocal == local) }

    @Test func recentsHoldWhatWasTypedAndThePresetsFollow() throws {
        var r = Recents()
        #expect(r.list == [.cloudflare, .google, .router])
        let nas = try #require(PingTarget("nas.local"))
        r.use(nas); r.use(.google)
        #expect(r.list == [nas, .cloudflare, .google, .router])
        r.use(try #require(PingTarget("example.com")))
        #expect(r.typed.map(\.text) == ["example.com", "nas.local"])
        #expect(r.matching(" NAS ") == [nas])
        #expect(r.matching("").count == 2)
        #expect(PingTarget("cloudflare")?.isPreset == true && !nas.isPreset)
        for i in 0..<20 { r.use(try #require(PingTarget("h\(i).example.com"))) }
        #expect(r.used.count == Recents.limit)
        #expect(r.list.contains(.cloudflare))
    }
}
