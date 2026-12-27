import dnssd
import Foundation
import Network
import Security
setvbuf(stdout, nil, _IONBF, 0)

struct Read: Sendable { var chain: [String] = [], from: Date?, to: Date?, ssl = "", chainOnly = "", ms = 0 }
final class Box: @unchecked Sendable { let l = NSLock(); var done = false; func once(_ f: () -> Void) { l.withLock { if !done { done = true; f() } } } }
func check(_ trust: SecTrust, _ policy: SecPolicy) -> String {
    SecTrustSetPolicies(trust, policy)
    var e: CFError?
    if SecTrustEvaluateWithError(trust, &e) { return "trusted" }
    let n = e! as Error as NSError
    let u = n.userInfo[NSUnderlyingErrorKey] as? NSError
    return "\(n.code) \(n.localizedDescription) / \(u?.code ?? 0) \(u?.localizedDescription ?? "")"
}
func certificate(_ host: String) async -> Read? {
    let tls = NWProtocolTLS.Options(), q = DispatchQueue(label: "tls"), start = Date()
    return await withCheckedContinuation { c in
        let box = Box()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, t, done in
            let trust = sec_trust_copy_ref(t).takeRetainedValue()
            let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
            var r = Read()
            r.ms = Int(-start.timeIntervalSinceNow * 1000)
            r.chain = chain.map { (SecCertificateCopySubjectSummary($0) as String?) ?? "?" }
            if let leaf = chain.first { r.from = SecCertificateCopyNotValidBeforeDate(leaf) as Date?; r.to = SecCertificateCopyNotValidAfterDate(leaf) as Date? }
            r.ssl = check(trust, SecPolicyCreateSSL(true, host as CFString))
            r.chainOnly = check(trust, SecPolicyCreateSSL(true, nil))
            done(false)
            let out = r
            box.once { c.resume(returning: out) }
        }, q)
        let conn = NWConnection(host: NWEndpoint.Host(host), port: 443, using: NWParameters(tls: tls))
        conn.stateUpdateHandler = { s in
            switch s { case .failed, .cancelled: box.once { c.resume(returning: nil) }; case .waiting(let e): print("waiting \(e)"); default: break }
        }
        conn.start(queue: q)
        q.asyncAfter(deadline: .now() + 6) { box.once { c.resume(returning: nil) }; conn.cancel() }
    }
}
for h in ["www.apple.com", "example.com", "expired.badssl.com", "wrong.host.badssl.com", "self-signed.badssl.com", "untrusted-root.badssl.com", "http.badssl.com"] {
    let r = await certificate(h)
    print("CERT \(h): \(r.map { "\($0.ms) ms \($0.chain) \(String(describing: $0.from)) \(String(describing: $0.to))\n   CERT ssl: \($0.ssl)\n   CERT chain: \($0.chainOnly)" } ?? "none")")
}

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
