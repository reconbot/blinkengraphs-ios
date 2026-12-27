import dnssd
import Foundation
setvbuf(stdout, nil, _IONBF, 0)
let start = Date()
for name in ["tc-d0", "tc-d200", "tc-d800", "empty-d200", "tc-refuse", "tc-hole", "notc"] {
    print("== \(name)")
    var ref: DNSServiceRef?
    let began = Date()
    nonisolated(unsafe) var t = began
    t = began
    withUnsafeMutablePointer(to: &t) { p in
        DNSServiceQueryRecord(&ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, "\(name).probe.test.", 16, 1, { _, f, _, e, _, _, _, len, d, _, c in
            let ms = Int(-c!.assumingMemoryBound(to: Date.self).pointee.timeIntervalSinceNow * 1000)
            let text = d.map { String(decoding: UnsafeRawBufferPointer(start: $0, count: Int(len)).dropFirst().prefix(8), as: UTF8.self) } ?? "-"
            print("  \(ms) ms err \(e) flags 0x\(String(f, radix: 16)) \(text)")
        }, p)
        DNSServiceSetDispatchQueue(ref, .main)
        RunLoop.main.run(until: Date().addingTimeInterval(7))
        DNSServiceRefDeallocate(ref)
    }
}
