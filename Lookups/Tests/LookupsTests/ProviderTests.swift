import Foundation
import Testing
@testable import Lookups

private func owner(_ organization: String) -> NetworkOwner {
    NetworkOwner(rdap: Data(#"{"objectClassName":"ip network","name":"NET","startAddress":"192.0.2.0","endAddress":"192.0.2.255","entities":[{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","\#(organization)"],["kind",{},"text","org"]]]}]}"#.utf8))!
}

@Suite struct WebHostTests {
    private func web(_ chain: [String] = ["a.test"], _ headers: [String: String] = [:], _ organization: String? = nil) -> WebHost {
        WebHost(chain: chain, headers: headers, owner: organization.map(owner))
    }

    @Test func aHeaderNamesTheHostBehindAFront() {
        // As www.allbirds.com answered in December 2026.
        let shop = web(["www.a.test", "shops.myshopify.com"], ["cf-ray": "a7-IAD", "server": "cloudflare", "powered-by": "Shopify"], "Cloudflare, Inc.")
        #expect(shop.front?.name == "Cloudflare" && shop.host == Party("Shopify", "Its powered-by header"))
        let moz = web(["www.a.test", "www-a.fastly-edge.com"], ["via": "1.1 google, 1.1 varnish", "x-served-by": "cache-lga-1-LGA"])
        #expect(moz.front?.name == "Fastly" && moz.host?.name == "Google Cloud")
    }

    @Test func aFrontAloneHidesTheHost() {
        let w = web(["www.a.test", "www.a.test.edgekey.net", "e1.dsca.akamaiedge.net"], ["server": "Apache"], "Akamai Technologies, Inc.")
        #expect(w.front == Party("Akamai", "e1.dsca.akamaiedge.net") && w.host == nil)
        // Nothing but the address says so.
        #expect(web([], [:], "Cloudflare, Inc.") == web(["a.test"], [:], "Cloudflare, Inc."))
        #expect(web([], [:], "Cloudflare, Inc.").front?.evidence == "Its address")
    }

    @Test func aliasesNameTheHost() {
        #expect(web(["www.a.test", "x.vercel-dns.com"]).host == Party("Vercel", "x.vercel-dns.com"))
        #expect(web(["www.a.test", "a.github.io"], ["x-served-by": "cache-iad-1"]).host?.name == "GitHub Pages")
        // The name typed isn't an alias of anything.
        #expect(web(["www.vercel-dns.com"]).host == nil)
    }

    @Test func oneCompanyIsNotInFrontOfItself() {
        let w = web(["www.a.test", "a.pages.dev"], ["cf-ray": "1"])
        #expect(w.front == nil && w.host?.name == "Cloudflare Pages")
    }

    @Test func theNetworksOwnerIsOnlyLikely() {
        #expect(web(["a.test"], ["server": "nginx"], "Hetzner Online GmbH").host == Party("Hetzner Online GmbH", "It runs the network the site is on", sure: false))
        #expect(web().host == nil && web().front == nil)
    }
}

@Suite struct DNSHostTests {
    private func names(_ servers: String..., zone: String = "a.test") -> [String] { DNSHost.read(servers: servers, zone: zone).map(\.name) }

    @Test func providers() {
        #expect(names("kim.ns.cloudflare.com", "WALT.ns.cloudflare.com.") == ["Cloudflare"])
        #expect(names("dns1.p08.nsone.net", "ns-1453.awsdns-53.org", "ns-1932.awsdns-49.co.uk") == ["NS1", "Amazon Route 53"])
        #expect(names("ns1.host.co.uk", "ns2.host.co.uk") == ["host.co.uk"])
        let own = DNSHost.read(servers: ["a.ns.a.test"], zone: "A.test")
        #expect(own == [Party("its own name servers", "a.ns.a.test", sure: false)])
        #expect(names("ns1.nota.test") == ["nota.test"])
    }
}

@Suite struct MailHostTests {
    private func mail(_ servers: [String], spf: String? = nil, autodiscover: String? = nil) -> MailHost {
        MailHost(servers: servers, zone: "a.test", spf: spf, autodiscover: autodiscover)
    }

    @Test func mailboxes() {
        #expect(mail(["aspmx.l.google.com", "aspmx2.googlemail.com"]).boxes == Party("Google Workspace", "aspmx.l.google.com"))
        #expect(mail(["mail.a.test"]).boxes?.sure == false)
        #expect(mail(["mx01.other.example"]).boxes?.name == "other.example")
        #expect(mail([]).boxes == nil)
    }

    @Test func aFilterHidesTheMailboxes() {
        let mx = ["mxa-1.gslb.pphosted.com"]
        #expect(mail(mx).filter?.name == "Proofpoint" && mail(mx).boxes == nil)
        #expect(mail(mx, autodiscover: "autodiscover.outlook.com").boxes == Party("Microsoft 365", "autodiscover.outlook.com"))
        let likely = mail(mx, spf: "v=spf1 include:_spf.google.com include:sendgrid.net ~all")
        #expect(likely.boxes == Party("Google Workspace", "_spf.google.com in its SPF record", sure: false) && likely.senders == ["SendGrid"])
        let both = mail(mx, spf: "v=spf1 include:_spf.google.com include:spf.protection.outlook.com ~all")
        #expect(both.boxes == nil && both.senders == ["Google Workspace", "Microsoft 365"])
    }

    @Test func senders() {
        let m = mail(["aspmx.l.google.com"], spf: "v=spf1 include:_spf.google.com ?include:servers.mcsv.net INCLUDE:mail.zendesk.com include:unknown.test -all")
        #expect(m.senders == ["Mailchimp", "Zendesk"])
    }
}
