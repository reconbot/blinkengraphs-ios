import BlinkengraphsCore
import BlinkengraphsNet
import Darwin
import Foundation
import Lookups

func megabytes() -> Int {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Int(info.phys_footprint) >> 20
}

nonisolated(unsafe) var bad = 0
func t(_ name: String, within limit: Double, _ work: () async -> Any) async {
    print("… \(name)"); fflush(stdout)
    let start = ContinuousClock.now
    let result = await work()
    let took = (ContinuousClock.now - start) / .seconds(1), mb = megabytes()
    if took > limit || mb > 300 { bad += 1 }
    print("\(took > limit ? "SLOW" : mb > 300 ? "BIG" : "ok") \(name): \(String(format: "%.1f", took)) s, \(mb) MB, \(String(describing: result).prefix(200).debugDescription)")
}

let odd = ["", ".", "a\u{FFFD}\u{FFFD}b", "a b.example", String(repeating: "a", count: 300), String(repeating: "a.", count: 126) + "a", "\u{202E}x.example", "%00.example", "[::1", "a/b", "::1%lo0", "-", "\u{1F4A9}.example"]
for h in odd {
    let n = h.prefix(12).debugDescription
    async let a = LookupSockets.nameServer(h, zone: "example.com")
    async let b = LookupSockets.exchange(h, Question("example.com", .txt))
    async let c = LookupSockets.receivingServer(h)
    async let d = LookupSockets.certificate(h, port: 443)
    async let e = LookupSockets.headers(h, port: 443)
    async let f = LookupSockets.policy(MTASTS.url(h))
    async let g = LookupSockets.ask(h, .txt)
    async let i = LookupSockets.sendingServer(SendingServer(host: h, port: 465, security: .tls, source: .published))
    async let j = ServiceSockets.read(ServicePort.common[0], host: h)
    async let k = LookupSockets.bimi.fetch("https://\(h)/")
    async let l = LookupSockets.bimi.revocationList("http://\(h)/x.crl")
    await t("odd host \(n)", within: 30) { _ = await (a, b, c, d, e, f, g, i, j, k, l); return "" }
}
await t("port 0 certificate", within: 8) { await LookupSockets.certificate("127.0.0.1", port: 0) }

let web = "http://127.0.0.1:8081"
for p in ["endless", "drip", "headers", "chunk", "length", "loop", "bomb", "ok"] {
    await t("policy /\(p)", within: 17) { await LookupSockets.policy("\(web)/\(p)") }
    await t("file /\(p)", within: 17) { if case .data(let d) = await LookupSockets.bimi.fetch("\(web)/\(p)") { "\(d.count) bytes" } else { "failed" } }
    await t("revocation /\(p)", within: 6) { await LookupSockets.bimi.revocationList("\(web)/\(p)")?.count ?? -1 }
    let probe = Probe("\(web)/\(p)")!
    await t("captive portal /\(p)", within: 4) { await HTTPProbe.run(probe, address: "127.0.0.1", kind: nil, get: true, timeout: .seconds(3)) }
}
for m in 2...7 {
    let host = "127.0.0.\(m)"
    async let a = LookupSockets.receivingServer(host)
    async let b = LookupSockets.nameServer(host, zone: "example.com")
    async let c = LookupSockets.exchange(host, Question("example.com", .txt))
    async let d = ServiceSockets.read(ServicePort.common.first { $0.port == 21 }!, host: host)
    async let e = ServiceSockets.read(ServicePort.common.first { $0.port == 8080 }!, host: host)
    await t("mail \(m)", within: 12) { await a }
    await t("name server \(m)", within: 12) { await b }
    await t("name server over TCP \(m)", within: 12) { await c?.answers.count ?? -1 }
    await t("FTP \(m)", within: 20) { await d }
    await t("web service \(m)", within: 25) { await e }
}
print(bad == 0 ? "ALL FINE" : "\(bad) OVER THE LIMIT")
exit(bad == 0 ? 0 : 1)
