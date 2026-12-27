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
print("== dnssd TXT batches")
final class Q { var log: [(Double, Bool, Int)] = []; let start = Date() }
for (name, type) in [("example.com.", 1), ("example.com.", 16), ("_dmarc.google.com.", 16), ("google.com.", 16), ("github.com.", 16), ("microsoft.com.", 16)] as [(String, UInt16)] {
    let q = Q(); var ref: DNSServiceRef?
    let queue = DispatchQueue(label: "q")
    let rc = DNSServiceQueryRecord(&ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, name, type, 1, { _, f, _, e, _, _, _, len, _, _, ctx in
        let q = Unmanaged<Q>.fromOpaque(ctx!).takeUnretainedValue()
        q.log.append((Date().timeIntervalSince(q.start), f & DNSServiceFlags(kDNSServiceFlagsMoreComing) != 0, e == 0 ? Int(len) : Int(e)))
    }, Unmanaged.passUnretained(q).toOpaque())
    DNSServiceSetDispatchQueue(ref!, queue)
    Thread.sleep(forTimeInterval: 5)
    queue.sync { DNSServiceRefDeallocate(ref!) }
    let first = q.log.firstIndex { !$0.1 } ?? -1
    let gaps = q.log.indices.filter { !q.log[$0].1 }.map { "\($0 + 1) at \(Int(q.log[$0].0 * 1000))ms" }
    print("  rc=\(rc) type=\(type) \(name) \(q.log.count) records; stopping at the first 'no more coming' keeps \(first + 1); such points: \(gaps) sizes/errors: \(q.log.map(\.2))")
}
