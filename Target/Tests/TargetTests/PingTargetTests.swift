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
        ("cloudflare", "1.1.1.1", nil), ("Google", "8.8.8.8", nil), ("my router", "gateway", nil),
    ] as [(String, String, Int?)])
    func reads(text: String, host: String, port: Int?) throws {
        let t = try #require(PingTarget(text))
        #expect(t.host == host)
        #expect(t.port == port)
        #expect(PingTarget(t.text) == t, "typed again, \(t.text) gives the same target")
    }

    @Test(arguments: ["", "  ", "https://", "two words", "1.2.3", "nas:99999", "system", "a..b"])
    func refuses(text: String) { #expect(PingTarget(text) == nil) }

    @Test func namesTheKnownOnes() {
        #expect(PingTarget("1.1.1.1")?.name == "Cloudflare")
        #expect(PingTarget("1.0.0.1")?.name == "1.0.0.1")
    }

    @Test(arguments: [("gateway", true), ("nas", true), ("nas.local", true), ("10.1.2.3", true), ("172.32.0.1", false),
                      ("fd00::1", true), ("8.8.8.8", false), ("example.com", false), ("2606:4700:4700::1111", false)])
    func knowsTheLAN(text: String, local: Bool) { #expect(PingTarget(text)?.isLocal == local) }

    @Test func recentsPutTheLastUsedFirstAndKeepTheDefaults() throws {
        var r = Recents()
        #expect(r.list == [.cloudflare, .google, .router])
        let nas = try #require(PingTarget("nas.local"))
        r.use(nas); r.use(.google)
        #expect(r.list == [.google, nas, .cloudflare, .router])
        for i in 0..<20 { r.use(try #require(PingTarget("h\(i).example.com"))) }
        #expect(r.used.count == Recents.limit)
        #expect(r.list.contains(.cloudflare))
    }

    @Test func aStreamingServiceIsKnownByName() {
        #expect(PingTarget("netflix")?.host == "www.netflix.com")
        #expect(PingTarget("https://www.disneyplus.com/home")?.name == "Disney+")
        #expect(PingTarget.services.allSatisfy { PingTarget($0.text) == $0 })
    }
}
