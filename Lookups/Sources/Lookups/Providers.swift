/// Who is behind a domain, told from the names and headers their services leave. No registry says
/// which company hosts a site, so each finding carries what it was told from.
public struct Party: Equatable, Sendable {
    public let name: String
    /// What says so: a server's name, or a header.
    public let evidence: String
    /// False where it is only likely.
    public let sure: Bool

    init(_ name: String, _ evidence: String, sure: Bool = true) { self.name = name; self.evidence = evidence; self.sure = sure }
}

/// Who answers for the website.
public struct WebHost: Equatable, Sendable {
    /// A network that passes visitors on to the server, and so hides where that is.
    public let front: Party?
    /// Nil when only the front shows.
    public let host: Party?

    /// `chain`: the aliases followed from the name, itself first. `headers`: of the server's reply, their names in lower case.
    public init(chain: [String], headers: [String: String], owner: NetworkOwner?) {
        func byHeader(_ marks: [Mark]) -> Party? {
            marks.lazy.compactMap { m in
                headers[m.header].flatMap { m.value.isEmpty || $0.lowercased().contains(m.value) ? Party(m.name, "Its \(m.header) header") : nil }
            }.first
        }
        // An alias's last name is nearest the server.
        func byAlias(_ names: [Known]) -> Party? {
            chain.dropFirst().reversed().lazy.compactMap { alias in find(alias, in: names).map { Party($0, alias) } }.first
        }
        var front = byHeader(Self.frontMarks) ?? byAlias(Self.fronts)
        var host = byHeader(Self.hostMarks) ?? byAlias(Self.hosts)
        if let owner, let name = owner.organization ?? owner.network {
            if let known = Self.fronts.first(where: { name.lowercased().hasPrefix($0.name.lowercased()) }) {
                front = front ?? Party(known.name, "Its address")
            } else if front == nil, host == nil {
                host = Party(name, "It runs the network the site is on", sure: false)
            }
        }
        // Cloudflare Pages behind Cloudflare is one company, not one hiding another.
        if let f = front, let h = host, h.name.hasPrefix(f.name) { front = nil }
        self.front = front
        self.host = host
    }

    private struct Mark { let header: String, value: String, name: String }

    private static let frontMarks = [
        Mark(header: "cf-ray", value: "", name: "Cloudflare"),
        Mark(header: "x-amz-cf-id", value: "", name: "Amazon CloudFront"),
        Mark(header: "server", value: "akamai", name: "Akamai"),
        Mark(header: "server-timing", value: "ak_p", name: "Akamai"),
        Mark(header: "x-served-by", value: "cache-", name: "Fastly"),
        Mark(header: "x-iinfo", value: "", name: "Imperva"),
        Mark(header: "x-sucuri-id", value: "", name: "Sucuri"),
        Mark(header: "cdn-pullzone", value: "", name: "Bunny"),
        Mark(header: "x-azure-ref", value: "", name: "Azure Front Door"),
    ]

    private static let hostMarks = [
        Mark(header: "x-vercel-id", value: "", name: "Vercel"),
        Mark(header: "x-nf-request-id", value: "", name: "Netlify"),
        Mark(header: "x-github-request-id", value: "", name: "GitHub Pages"),
        Mark(header: "powered-by", value: "shopify", name: "Shopify"),
        Mark(header: "x-wix-request-id", value: "", name: "Wix"),
        Mark(header: "server", value: "squarespace", name: "Squarespace"),
        Mark(header: "x-wf-region", value: "", name: "Webflow"),
        Mark(header: "x-hs-hub-id", value: "", name: "HubSpot"),
        Mark(header: "fly-request-id", value: "", name: "Fly.io"),
        Mark(header: "x-railway-request-id", value: "", name: "Railway"),
        Mark(header: "rndr-id", value: "", name: "Render"),
        Mark(header: "x-kinsta-cache", value: "", name: "Kinsta"),
        Mark(header: "x-pantheon-styx-hostname", value: "", name: "Pantheon"),
        Mark(header: "x-powered-by", value: "wp engine", name: "WP Engine"),
        Mark(header: "x-powered-by", value: "wordpress vip", name: "WordPress VIP"),
        Mark(header: "x-ac", value: "", name: "WordPress.com"),
        Mark(header: "via", value: "heroku", name: "Heroku"),
        Mark(header: "server", value: "amazons3", name: "Amazon S3"),
        Mark(header: "x-amzn-requestid", value: "", name: "Amazon Web Services"),
        Mark(header: "x-amzn-trace-id", value: "", name: "Amazon Web Services"),
        Mark(header: "server", value: "google frontend", name: "Google Cloud"),
        Mark(header: "via", value: "1.1 google", name: "Google Cloud"),
    ]

    private static let fronts = [
        Known("Cloudflare", ".cdn.cloudflare.net", ".pacloudflare.com"),
        Known("Akamai", ".edgekey.net", ".edgesuite.net", ".akamaiedge.net", ".akamai.net", ".akamaized.net"),
        Known("Fastly", ".fastly.net", ".fastly-edge.com", ".fastlylb.net"),
        Known("Amazon CloudFront", ".cloudfront.net"),
        Known("Azure Front Door", ".azurefd.net", ".azureedge.net", ".t-msedge.net"),
        Known("Imperva", ".incapdns.net", ".impervadns.net"),
        Known("Sucuri", ".sucuri.net"),
        Known("Bunny", ".b-cdn.net"),
        Known("CDN77", ".cdn77.org", ".rsc.cdn77.org"),
        Known("Gcore", ".gcdn.co"),
    ]

    private static let hosts = [
        Known("Vercel", ".vercel-dns.com", ".vercel.app", ".vercel-dns-016.com", ".vercel-dns-017.com"),
        Known("Netlify", ".netlify.app", ".netlify.com", ".netlifyglobalcdn.com"),
        Known("GitHub Pages", ".github.io"),
        Known("GitLab Pages", ".gitlab.io"),
        Known("Cloudflare Pages", ".pages.dev"),
        Known("Cloudflare Workers", ".workers.dev"),
        Known("Shopify", ".myshopify.com"),
        Known("Wix", ".wixdns.net"),
        Known("Squarespace", ".squarespace.com"),
        Known("Webflow", ".webflow.com", ".webflow.io"),
        Known("WordPress VIP", ".go-vip.net", ".go-vip.co"),
        Known("WordPress.com", ".wordpress.com"),
        Known("WP Engine", ".wpengine.com", ".wpenginepowered.com"),
        Known("Pantheon", ".pantheonsite.io", ".pantheon.io"),
        Known("Kinsta", ".kinsta.cloud", ".kinsta.com"),
        Known("Heroku", ".herokudns.com", ".herokuapp.com"),
        Known("Render", ".onrender.com"),
        Known("Fly.io", ".fly.dev"),
        Known("Railway", ".railway.app"),
        Known("Read the Docs", ".readthedocs.io"),
        Known("Ghost", ".ghost.io"),
        Known("HubSpot", ".hubspot.net", ".hs-sites.com"),
        Known("DigitalOcean", ".ondigitalocean.app"),
        Known("Microsoft Azure", ".azurewebsites.net", ".azurestaticapps.net", ".cloudapp.azure.com", ".cloudapp.net", ".core.windows.net"),
        Known("Google", ".googlehosted.com", ".run.app", ".web.app", ".firebaseapp.com"),
        Known("Amazon Web Services", ".amazonaws.com", ".awsglobalaccelerator.com", ".awsapprunner.com", ".elasticbeanstalk.com"),
    ]
}

/// Who answers for the domain's DNS.
public enum DNSHost {
    /// One for each company, since a careful domain uses two.
    public static func read(servers: [String], zone: String) -> [Party] {
        parties(servers, zone: zone, known: known, own: "its own name servers")
    }

    private static let known = [
        Known("Cloudflare", ".ns.cloudflare.com", ".cloudflare.com", ".foundationdns.com", ".foundationdns.net", ".foundationdns.org"),
        // Numbered domains under four endings.
        Known("Amazon Route 53", "*.awsdns-"),
        Known("Azure DNS", ".azure-dns.com", ".azure-dns.net", ".azure-dns.org", ".azure-dns.info"),
        Known("Google Cloud DNS", ".googledomains.com"),
        Known("NS1", ".nsone.net"),
        Known("Akamai", ".akam.net", ".akamai.com"),
        Known("UltraDNS", ".ultradns.com", ".ultradns.net", ".ultradns.org", ".ultradns.biz", ".ultradns.info", ".ultradns.co.uk"),
        Known("DNSimple", ".dnsimple.com", ".dnsimple-edge.net", ".dnsimple-edge.org", ".dnsimple-edge.com", ".dnsimple-edge.io"),
        Known("DNS Made Easy", ".dnsmadeeasy.com"),
        Known("easyDNS", ".easydns.com", ".easydns.info", ".easydns.net", ".easydns.org"),
        Known("Hurricane Electric", ".he.net"),
        Known("GoDaddy", ".domaincontrol.com", ".secureserver.net", ".godaddy.com"),
        Known("Namecheap", ".registrar-servers.com"),
        Known("MarkMonitor", ".markmonitor.com"),
        Known("CSC", ".cscdns.net", ".cscdns.uk"),
        Known("Vercel", ".vercel-dns.com"),
        Known("Netlify", ".netlifydns.com"),
        Known("Heroku", ".herokudns.net"),
        Known("Fly.io", ".flydns.net"),
        Known("Squarespace", ".squarespacedns.com"),
        Known("Wix", ".wixdns.net"),
        Known("WordPress.com", ".wordpress.com"),
        Known("DigitalOcean", ".digitalocean.com"),
        Known("Linode", ".linode.com"),
        Known("Hetzner", ".ns.hetzner.com", ".ns.hetzner.de", ".second-ns.com", ".second-ns.de", ".your-server.de"),
        Known("OVHcloud", ".ovh.net", ".ovh.ca", ".anycast.me"),
        Known("IONOS", ".ui-dns.com", ".ui-dns.net", ".ui-dns.org", ".ui-dns.de", ".ui-dns.biz"),
        Known("Gandi", ".gandi.net"),
        Known("Porkbun", ".porkbun.com"),
        Known("Name.com", ".name.com"),
        Known("Hover", ".hover.com"),
        Known("Fastmail", ".messagingengine.com"),
        Known("Bunny", ".bunny.net"),
        Known("Microsoft 365", ".bdm.microsoftonline.com"),
    ]
}

/// Who answers for the domain's mail.
public struct MailHost: Equatable, Sendable {
    /// A service that checks incoming mail and hands it on.
    public let filter: Party?
    /// Who holds the mailboxes; nil when only the filter shows.
    public let boxes: Party?
    /// Services the SPF record lets send for the domain.
    public let senders: [String]

    /// `autodiscover`: where that name of the domain leads, which is how Outlook finds its server.
    public init(servers: [String], zone: String, spf: String?, autodiscover: String?) {
        let includes = (spf ?? "").split(separator: " ").compactMap { term -> String? in
            let t = term.lowercased(), bare = t.first.map { "+?~-".contains($0) } == true ? String(t.dropFirst()) : t
            return bare.hasPrefix("include:") ? String(bare.dropFirst(8)) : bare.hasPrefix("redirect=") ? String(bare.dropFirst(9)) : nil
        }
        let found = parties(servers, zone: zone, known: Self.filters + Self.boxes, own: "its own mail server")
        filter = found.first { p in Self.filters.contains { $0.name == p.name } }
        if let shown = found.first(where: { p in !Self.filters.contains { $0.name == p.name } }) {
            // Beside a filter, another MX is as likely a spare as the mailboxes.
            boxes = filter == nil ? shown : Party(shown.name, shown.evidence, sure: false)
        } else if filter != nil {
            let microsoft = "Microsoft 365", google = "Google Workspace"
            let hints = [(microsoft, "spf.protection.outlook.com"), (google, "_spf.google.com")].filter { hint in includes.contains(hint.1) }
            if let autodiscover, autodiscover.hasSuffix(".outlook.com") {
                boxes = Party(microsoft, autodiscover)
            } else {
                // Two may both send; that doesn't say which one receives.
                boxes = hints.count == 1 ? Party(hints[0].0, "\(hints[0].1) in its SPF record", sure: false) : nil
            }
        } else {
            boxes = nil
        }
        let shown = [filter?.name, boxes?.name]
        var seen = Set<String>()
        senders = includes.compactMap { find($0, in: Self.senderNames) }.filter { !shown.contains($0) && seen.insert($0).inserted }
    }

    private static let filters = [
        Known("Proofpoint", ".pphosted.com", ".ppe-hosted.com"),
        Known("Mimecast", ".mimecast.com", ".mimecast.co.za", ".mimecast-offshore.com"),
        Known("Barracuda", ".barracudanetworks.com"),
        Known("Cisco Secure Email", ".iphmx.com"),
        Known("Symantec Email Security", ".messagelabs.com"),
        Known("Cloudflare Email Security", ".cf-emailsecurity.net", ".mxrecord.io", ".mxrecord.mx"),
        Known("Trend Micro", ".trendmicro.com", ".trendmicro.eu"),
        Known("Sophos", ".hydra.sophos.com"),
        Known("Hornetsecurity", ".hornetsecurity.com"),
        Known("Forcepoint", ".mailcontrol.com"),
        Known("Fortinet", ".fortimailcloud.com"),
        Known("SpamExperts", ".antispamcloud.com"),
    ]

    private static let boxes = [
        Known("Microsoft 365", ".mail.protection.outlook.com", ".mx.microsoft"),
        Known("Outlook.com", ".olc.protection.outlook.com"),
        Known("Google Workspace", ".google.com", ".googlemail.com"),
        Known("iCloud Mail", ".mail.icloud.com"),
        Known("Proton Mail", ".protonmail.ch"),
        Known("Fastmail", ".messagingengine.com"),
        Known("Zoho Mail", ".zoho.com", ".zoho.eu", ".zoho.in", ".zohomail.com"),
        Known("Yahoo", ".yahoodns.net"),
        Known("Amazon Web Services", ".amazonaws.com"),
        Known("Cloudflare Email Routing", ".mx.cloudflare.net"),
        Known("Rackspace", ".emailsrvr.com"),
        Known("GoDaddy", ".secureserver.net"),
        Known("Namecheap", ".privateemail.com", ".registrar-servers.com", ".jellyfish.systems"),
        Known("IONOS", ".ionos.com", ".ionos.de", ".ionos.co.uk", ".1and1.com", ".kundenserver.de"),
        Known("OVHcloud", ".mail.ovh.net", ".mail.ovh.ca"),
        Known("Gandi", ".gandi.net"),
        Known("Migadu", ".migadu.com"),
        Known("ImprovMX", ".improvmx.com"),
        Known("Forward Email", ".forwardemail.net"),
        Known("mailbox.org", ".mailbox.org"),
        Known("Tuta", ".tutanota.de"),
        Known("Mailgun", ".mailgun.org"),
        Known("SendGrid", ".sendgrid.net"),
        Known("Titan", ".titan.email"),
        Known("Yandex", ".yandex.net", ".yandex.ru"),
    ]

    private static let senderNames = [
        Known("Google Workspace", "_spf.google.com"),
        Known("Microsoft 365", "spf.protection.outlook.com"),
        Known("Mailchimp", "servers.mcsv.net"),
        Known("Mandrill", "spf.mandrillapp.com"),
        Known("SendGrid", "sendgrid.net"),
        Known("Mailgun", "mailgun.org"),
        Known("Amazon SES", "amazonses.com"),
        Known("Salesforce", "_spf.salesforce.com"),
        Known("Marketing Cloud", "cust-spf.exacttarget.com"),
        Known("Zendesk", "mail.zendesk.com"),
        Known("Freshworks", "email.freshdesk.com", "freshemail.io", ".freshemail.io", "email.freshservice.com"),
        Known("HubSpot", ".hubspotemail.net"),
        Known("Postmark", "spf.mtasv.net"),
        Known("Marketo", "mktomail.com"),
        Known("Atlassian", "_spf.atlassian.net"),
        Known("Zoho", "zoho.com", "zoho.eu", "zcsend.net"),
        Known("KnowBe4", "_spf.psm.knowbe4.com"),
        Known("Mimecast", "_netblocks.mimecast.com", ".mimecast.com"),
        Known("Proofpoint", ".pphosted.com", ".ppe-hosted.com"),
        Known("Brevo", "spf.sendinblue.com", "spf.brevo.com"),
        Known("Campaign Monitor", "_spf.createsend.com"),
        Known("Help Scout", "helpscoutemail.com"),
        Known("Intercom", "_spf.intercom.io"),
        Known("Shopify", "shops.shopify.com"),
        Known("Fastmail", "spf.messagingengine.com"),
        Known("Proton Mail", "_spf.protonmail.ch"),
        Known("iCloud Mail", "icloud.com"),
    ]
}

/// A company, and the names that give it away: `.example.com` for anything under it, `*x` for
/// anything containing `x`, else that name alone.
private struct Known: Sendable {
    let name: String
    let marks: [String]
    init(_ name: String, _ marks: String...) { self.name = name; self.marks = marks }

    func matches(_ host: String) -> Bool {
        marks.contains { $0.hasPrefix(".") ? host.hasSuffix($0) : $0.hasPrefix("*") ? host.contains($0.dropFirst()) : host == $0 }
    }
}

private func find(_ host: String, in known: [Known]) -> String? {
    let host = hostName(host)
    return known.first { $0.matches(host) }?.name
}

/// Who runs each server, once each, in the servers' order. An unknown company goes by its domain.
private func parties(_ servers: [String], zone: String, known: [Known], own: String) -> [Party] {
    var seen = Set<String>()
    return servers.map(hostName).compactMap { server in
        let party = if let name = find(server, in: known) {
            Party(name, server)
        } else if server == hostName(zone) || server.hasSuffix(".\(hostName(zone))") {
            // The name is the domain's; the machine could be rented.
            Party(own, server, sure: false)
        } else {
            Party(owningDomain(server), server)
        }
        return seen.insert(party.name).inserted ? party : nil
    }
}

/// The registered part of a server's name, near enough to show: `co.uk` and its like count as one ending.
func owningDomain(_ host: String) -> String {
    let labels = host.split(separator: ".")
    let long = labels.count > 2 && labels[labels.count - 1].count == 2 && ["co", "com", "net", "org", "ac", "gov"].contains(labels[labels.count - 2])
    return labels.suffix(long ? 3 : 2).joined(separator: ".")
}
