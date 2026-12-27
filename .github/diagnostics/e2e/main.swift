import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
func timed<T>(_ w: String, _ f: () async -> T) async { let t = Date(); let r = await f(); print("STEP \(w) \(Int(-t.timeIntervalSinceNow*1000))ms \("\(r)".prefix(110))") }
let ask = LookupSockets.ask
for z in ["netlify.com", "nextjs.org", "allbirds.com", "wellsfargo.com", "hetzner.com", "squarespace.com"] {
    await timed("\(z) zone") { await Zone.find(z, ask: ask) }
    for t in [RecordType.a, .aaaa, .ns, .mx, .txt] { await timed("\(z) \(t)") { await ask(z, t) } }
    await timed("\(z) autodiscover cname") { await ask("autodiscover.\(z)", .cname) }
    await timed("\(z) autodiscover cname again") { await ask("autodiscover.\(z)", .cname) }
    await timed("\(z) autodiscover a") { await ask("autodiscover.\(z)", .a) }
    await timed("\(z) headers") { await LookupSockets.headers(z, port: 443).count }
}
