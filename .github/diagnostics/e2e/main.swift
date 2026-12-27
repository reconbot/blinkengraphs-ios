import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
for name in ["microsoft.com", "github.com", "example.com"] {
    let t = Date()
    let a = await LookupSockets.ask(name, .txt)
    let ms = Int(-t.timeIntervalSinceNow * 1000)
    let spf = await SPF.read(name, ask: LookupSockets.ask)
    print("\(name): \(a.records.count) TXT in \(ms) ms, SPF \(spf?.record ?? "none"), lookups \(spf?.lookups ?? -1), problems \(spf?.problems ?? [])")
}
