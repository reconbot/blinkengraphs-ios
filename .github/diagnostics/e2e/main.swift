import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
for h in ["www.apple.com", "example.com", "expired.badssl.com", "wrong.host.badssl.com", "self-signed.badssl.com", "untrusted-root.badssl.com", "1.1.1.1", "8.8.8.8", "140.82.112.3", "smtp.gmail.com", "nope.invalid", "incomplete-chain.badssl.com", "http.badssl.com"] {
    let t = Date(); let r = await LookupSockets.certificate(h, port: 443)
    print("CERT \(h) \(Int(-t.timeIntervalSinceNow * 1000)) ms: \(r)")
}
