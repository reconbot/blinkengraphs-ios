import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
for name in ["microsoft.com", "github.com", "google.com", "apple.com", "cloudflare.com", "salesforce.com", "amazon.com", "stripe.com", "debian.org", "ietf.org", "mit.edu", "bbc.co.uk", "sendgrid.net", "_spf.salesforce.com", "us._netblocks.mimecast.com"] {
    let t = Date()
    let spf = await SPF.read(name, ask: LookupSockets.ask)
    print("RESULT \(name): \(Int(-t.timeIntervalSinceNow * 1000)) ms, lookups \(spf?.lookups ?? -1), voids \(spf?.voids ?? []), problems \(spf?.problems.map { $0.explained(name) } ?? ["unanswered"]) RECORD \(spf?.record ?? "none")")
}
