import dnssd
import Foundation
import Network
import Security
setvbuf(stdout, nil, _IONBF, 0)

final class Log: @unchecked Sendable { var lines: [String] = []; let start = Date() }
for (label, extra) in [("validate", UInt32(0x200000)), ("validate-optional", UInt32(0x200000 | 0x400000)), ("plain", 0)] {
    for name in ["cloudflare.com.", "ietf.org.", "google.com.", "dnssec-failed.org."] {
        let log = Log(); var ref: DNSServiceRef?; let q = DispatchQueue(label: "dns")
        let rc = DNSServiceQueryRecord(&ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates) | extra, 0, name, 1, 1, { _, f, _, e, _, t, _, len, _, _, c in
            let l = Unmanaged<Log>.fromOpaque(c!).takeUnretainedValue()
            l.lines.append("\(Int(-l.start.timeIntervalSinceNow * 1000))ms type \(t) err \(e) flags 0x\(String(f, radix: 16)) len \(len)")
        }, Unmanaged.passUnretained(log).toOpaque())
        if let ref { DNSServiceSetDispatchQueue(ref, q) }
        Thread.sleep(forTimeInterval: 4)
        if let ref { q.sync { DNSServiceRefDeallocate(ref) } }
        print("DNSSEC \(label) \(name) rc \(rc): \(log.lines.prefix(4))")
    }
}
