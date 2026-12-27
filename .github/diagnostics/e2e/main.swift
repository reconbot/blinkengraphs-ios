import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
func s(_ p: Party?) -> String { p.map { "\($0.sure ? "" : "Probably ")\($0.name) (\($0.evidence))" } ?? "-" }
for h in ["www.cloudflare.com","nextjs.org","netlify.com","rust-lang.github.io","www.allbirds.com","www.squarespace.com","www.wix.com","wordpress.com","kinsta.com","pantheon.io","www.heroku.com","render.com","fly.io","www.nytimes.com","www.apple.com","www.microsoft.com","www.amazon.com","www.bbc.co.uk","stackoverflow.com","www.debian.org","www.python.org","www.hubspot.com","webflow.com","www.godaddy.com","www.fastmail.com","proton.me","bunny.net","www.imperva.com","www.hetzner.com","www.ionos.com","www.mozilla.org","www.wellsfargo.com","ghost.org","news.ycombinator.com","example.com","en.wikipedia.org"] {
    let t = Date(); let ask = LookupSockets.ask
    guard case .zone(let z) = await Zone.find(h, ask: ask) else { print("WHO \(h) no zone"); continue }
    let f = Forward(h, await ask(h, .a).records + ask(h, .aaaa).records)
    let head = await LookupSockets.headers(h, port: 443)
    let o = f.addresses.isEmpty ? OwnerReading.unlisted : await LookupSockets.owner(f.addresses[0])
    let net: NetworkOwner? = if case .found(let n) = o { n } else { nil }
    let w = WebHost(chain: f.chain, headers: head, owner: net)
    let ns = await ask(z, .ns).records.compactMap { if case .host(let x) = $0.value, $0.type == .ns { x } else { nil } }.sorted()
    let r = await MailRoute.read(z, ask: ask)
    var m = "\(r)"
    if case .servers(let sv) = r {
        let d = await ask("autodiscover.\(z)", .cname).records.lazy.compactMap { if case .host(let x) = $0.value { x } else { nil } }.first
        let x = MailHost(servers: sv.map(\.host), zone: z, spf: await ask(z, .txt).texts.first { $0.lowercased().hasPrefix("v=spf1 ") }, autodiscover: d)
        m = "\(s(x.boxes)) filter \(s(x.filter)) also \(x.senders)"
    }
    print("WHO \(h) \(Int(-t.timeIntervalSinceNow*1000))ms headers \(head.count) | WEB \(s(w.host)) FRONT \(s(w.front)) | IP \(net?.name ?? "\(o)") | DNS \(DNSHost.read(servers: ns, zone: z).map(s)) | MAIL \(m)")
}
