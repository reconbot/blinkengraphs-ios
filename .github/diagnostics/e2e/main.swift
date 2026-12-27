import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
for h in ["www.apple.com", "example.com", "expired.badssl.com", "wrong.host.badssl.com", "self-signed.badssl.com", "untrusted-root.badssl.com", "1.1.1.1", "8.8.8.8", "140.82.112.3", "smtp.gmail.com", "nope.invalid"] {
    let t = Date(); let r = await LookupSockets.certificate(h, port: 443)
    print("CERT \(h) \(Int(-t.timeIntervalSinceNow * 1000)) ms: \(r)")
}
for a in ["1.1.1.1", "140.82.112.3", "193.0.6.139", "2606:4700::1111", "200.160.2.3", "196.216.2.6", "100.64.0.1", "203.0.113.5"] { print("OWNER \(a): \(await LookupSockets.owner(a))") }
for d in ["google.com", "microsoft.com", "gmail.com", "example.com", "github.com"] {
    let hosts: [String] = if case .servers(let s) = await MailRoute.read(d, ask: LookupSockets.ask) { s.map(\.host) } else { [] }
    print("STS \(d) \(hosts): \(await MTASTS.read(d, mail: hosts, ask: LookupSockets.ask) { await LookupSockets.policy($0) }) \(await TLSReports.read(d, ask: LookupSockets.ask))")
}
print("STS redirect: \(await LookupSockets.policy("https://github.com/login/oauth/authorize"))")
for z in ["cloudflare.com", "ietf.org", "google.com", "dnssec-failed.org", "nope.invalid"] { print("DNSSEC \(z): \(await DNSSEC.read(z, exchange: LookupSockets.exchange))") }
for (h, z) in [("example.com", "example.com"), ("www.github.com", "github.com"), ("ietf.org", "ietf.org"), ("www.microsoft.com", "microsoft.com"), ("google.com", "google.com")] {
    let ns = await LookupSockets.ask(z, .ns).records.compactMap { if case .host(let h) = $0.value { h } else { nil } }.sorted()
    let t = Date(); let s = await Spread.read(h, servers: ns, exchange: LookupSockets.exchange)
    print("SPREAD \(h) \(Int(-t.timeIntervalSinceNow * 1000)) ms: \(s?.map { "\($0.resolver.name) \($0.outcome)" } ?? ["no truth"])")
}
