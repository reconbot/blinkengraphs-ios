import Foundation
import dnssd

final class Count: @unchecked Sendable { let l = NSLock(); var n = 0; func up() -> Int { l.withLock { n += 1; return n } } }
let session = URLSession(configuration: .ephemeral)

func silent(_ host: String, _ port: Int, _ what: String, tls: Bool = false) {
    let t = session.streamTask(withHostName: host, port: port)
    t.resume()
    if tls { t.startSecureConnection() }
    let c = Count(), start = Date()
    t.readData(ofMinLength: 1, maxLength: 4096, timeout: 5) { d, end, e in
        print("  \(what): read callback #\(c.up()) at \(String(format: "%.2f", Date().timeIntervalSince(start)))s bytes=\(d?.count ?? -1) eof=\(end) error=\((e as NSError?)?.code ?? 0)")
    }
    Thread.sleep(forTimeInterval: 6.5)
    print("  \(what): cancel"); t.cancel()
    Thread.sleep(forTimeInterval: 1.5)
}
print("== stream task callbacks")
silent("192.0.2.1", 465, "no route, TLS", tls: true)
silent("192.0.2.1", 25, "no route, plain")
silent("example.com", 587, "real host, closed port")
silent("smtp.gmail.com", 465, "gmail 465", tls: true)
silent("smtp.office365.com", 587, "office365 587")
silent("no-such-name.example", 465, "no such name", tls: true)

print("== dnssd TXT batches")
final class Q { var log: [(Double, Bool, Int)] = []; let start = Date() }
for name in ["microsoft.com.", "google.com.", "github.com.", "apple.com.", "cisco.com."] {
    let q = Q(); var ref: DNSServiceRef?
    let queue = DispatchQueue(label: "q")
    DNSServiceQueryRecord(&ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, name, 16, 1, { _, f, _, e, _, _, _, len, _, _, ctx in
        let q = Unmanaged<Q>.fromOpaque(ctx!).takeUnretainedValue()
        q.log.append((Date().timeIntervalSince(q.start), f & DNSServiceFlags(kDNSServiceFlagsMoreComing) != 0, e == 0 ? Int(len) : Int(e)))
    }, Unmanaged.passUnretained(q).toOpaque())
    DNSServiceSetDispatchQueue(ref!, queue)
    Thread.sleep(forTimeInterval: 3)
    queue.sync { DNSServiceRefDeallocate(ref!) }
    let first = q.log.firstIndex { !$0.1 } ?? -1
    let gaps = q.log.indices.filter { !q.log[$0].1 }.map { "\($0 + 1) at \(Int(q.log[$0].0 * 1000))ms" }
    print("  \(name) \(q.log.count) records; stopping at the first 'no more coming' keeps \(first + 1); such points: \(gaps)")
}
