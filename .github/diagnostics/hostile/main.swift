import BlinkengraphsCore
import BlinkengraphsNet
import Darwin
import Foundation
@testable import Lookups

func megabytes() -> Int {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Int(info.phys_footprint) >> 20
}

typealias Attack = (name: String, limit: Double, work: @Sendable () async -> String)

/// All at once, then what each took. The number that went over a limit.
func attack(_ attacks: [Attack]) async -> Int {
    print("… \(attacks.map(\.name).joined(separator: ", "))"); fflush(stdout)
    let over = await withTaskGroup(of: Int.self) { group in
        for a in attacks {
            group.addTask {
                let start = ContinuousClock.now
                let result = await a.work()
                let took = (ContinuousClock.now - start) / .seconds(1)
                print("\(took > a.limit ? "SLOW" : "ok") \(a.name): \(String(format: "%.1f", took)) s, \(result.prefix(160).debugDescription)"); fflush(stdout)
                return took > a.limit ? 1 : 0
            }
        }
        return await group.reduce(0, +)
    }
    let mb = megabytes()
    print("  \(mb) MB"); fflush(stdout)
    return over + (mb > 300 ? 1 : 0)
}

/// `names`, a page of the web server such as `/drip`, or the number a talking server goes by. Each part is a
/// process of its own, so one that leaves something running can't spoil the next.
let part = CommandLine.arguments[1]
var bad = 0
if part == "names" {
    let odd = ["", ".", "a\u{FFFD}\u{FFFD}b", "a b.example", String(repeating: "a", count: 300), String(repeating: "a.", count: 126) + "a", "\u{202E}x.example", "%00.example", "[::1", "a/b", "::1%lo0", "-", "\u{1F4A9}.example"]
    for h in odd {
        let n = String(h.prefix(12)).debugDescription
        bad += await attack([
            ("name server \(n)", 15, { "\(await LookupSockets.nameServer(h, zone: "example.com"))" }),
            ("exchange \(n)", 6, { "\(await LookupSockets.exchange(h, Question("example.com", .txt)) == nil)" }),
            ("mail \(n)", 12, { "\(await LookupSockets.receivingServer(h))" }),
            ("certificate \(n)", 9, { "\(await LookupSockets.certificate(h, port: 443))" }),
            ("headers \(n)", 9, { "\(await LookupSockets.headers(h, port: 443))" }),
            ("page \(n)", 17, { "\(await LookupSockets.page(h, port: 443))" }),
            ("policy \(n)", 17, { "\(await LookupSockets.policy(MTASTS.url(h)))" }),
            ("TXT \(n)", 9, { "\(await LookupSockets.ask(h, .txt))" }),
            ("sending \(n)", 12, { "\(await LookupSockets.sendingServer(SendingServer(host: h, port: 465, security: .tls, source: .published)))" }),
            ("service \(n)", 20, { "\(await ServiceSockets.read(ServicePort.common[0], host: h))" }),
            ("revocation \(n)", 7, { "\(await LookupSockets.bimi.revocationList("http://\(h)/x.crl") == nil)" }),
        ])
    }
    bad += await attack([("port 0", 9, { "\(await LookupSockets.certificate("127.0.0.1", port: 0))" })])
} else if part == "tls" {
    // Signed by nobody. Any other answer than "badCertificate" would blame the server's network instead.
    let read = await LookupSockets.policy("https://localhost:8443/ok")
    print("policy: \(read)")
    if read != .failed(.badCertificate) { bad += 1 }
} else if part == "sites" {
    let old = URLSession(configuration: .ephemeral)
    for site in ["https://www.apple.com/", "https://github.com/", "https://www.cloudflare.com/", "https://wikipedia.org/", "https://www.nytimes.com/", "https://amazon.com/", "https://microsoft.com/", "https://google.com/", "https://bbc.co.uk/", "https://www.reddit.com/", "https://shopify.com/", "https://stackoverflow.com/", "https://wordpress.org/", "https://example.com/", "https://data.iana.org/rdap/dns.json", "https://data.iana.org/rdap/asn.json", "https://rdap.verisign.com/com/v1/domain/example.com", "https://rdap.arin.net/registry/ip/1.1.1.1", "https://rdap.db.ripe.net/ip/193.0.6.139", "https://mta-sts.gmail.com/.well-known/mta-sts.txt"] {
        let url = URL(string: site)!, start = ContinuousClock.now
        var new = ""
        do { let p = try await Web.get(url, redirects: 10); new = "\(p.reply.status) \(p.reply.body.count) \(p.reply.headers["content-encoding"] ?? "") \(p.url.host() ?? "")" } catch { new = "\(error)" }
        let took = (ContinuousClock.now - start) / .seconds(1)
        var was = "failed"
        if let (d, r) = try? await old.data(from: url) { was = "\((r as! HTTPURLResponse).statusCode) \(d.count) \(r.url?.host() ?? "")" }
        print("site \(site): \(new) in \(took) s; URLSession \(was)"); fflush(stdout)
    }
    print(await LookupSockets.page("wordpress.org", port: 443)); print(await LookupSockets.headers("wordpress.org", port: 443).keys.sorted())
} else if part.hasPrefix("/") {
    let p = part.dropFirst()
    let web = "http://127.0.0.1:8081"
    bad += await attack([
        ("get /\(p)", 17, {
            do {
                let r = try await Web.get(URL(string: "\(web)/\(p)")!, redirects: 10, plain: true).reply
                return "\(r.status), \(r.body.count) bytes\(r.isCut ? ", cut" : "")"
            } catch { return "\(error)" }
        }),
        ("revocation /\(p)", 7, { "\(await LookupSockets.bimi.revocationList("\(web)/\(p)")?.count ?? -1) bytes" }),
        ("captive portal /\(p)", 4, { "\(await HTTPProbe.run(Probe("\(web)/\(p)")!, address: "127.0.0.1", kind: nil, get: true, timeout: .seconds(3)))" }),
    ])
    // What is over has to let go of its connection too.
    let before = megabytes()
    try? await Task.sleep(for: .seconds(5))
    let after = megabytes()
    print("  \(after) MB five seconds later")
    if after > before + 50 { print("BIG still reading"); bad += 1 }
} else if let m = Int(part) {
    let ftp = ServicePort.common.first { $0.port == 21 }!, site = ServicePort.common.first { $0.port == 8080 }!
    let host = "127.0.0.\(m)"
    bad += await attack([
        ("mail \(m)", 12, { "\(await LookupSockets.receivingServer(host))" }),
        ("name server \(m)", 12, { "\(await LookupSockets.nameServer(host, zone: "example.com"))" }),
        ("name server over TCP \(m)", 12, { "\(await LookupSockets.exchange(host, Question("example.com", .txt))?.answers.count ?? -1) answers" }),
        ("FTP \(m)", 20, { "\(await ServiceSockets.read(ftp, host: host))" }),
        ("web service \(m)", 30, { "\(await ServiceSockets.read(site, host: host))" }),
    ])
}
print(bad == 0 ? "\(part): ALL FINE" : "\(part): \(bad) OVER THE LIMIT")
exit(bad == 0 ? 0 : 1)
