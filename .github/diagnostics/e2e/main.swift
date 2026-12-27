import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
for (what, port) in [("untrusted root", 4431), ("untrusted, chain not sent", 4432), ("self-signed", 4433), ("expired", 4434), ("plain http", 4435), ("nothing there", 4436)] as [(String, UInt16)] {
    let t = Date(); let r = await LookupSockets.certificate("localhost", port: port)
    print("CERT \(what) \(Int(-t.timeIntervalSinceNow * 1000)) ms: \(r)")
}
for h in ["expired.badssl.com", "http.badssl.com", "www.apple.com"] {
    let t = Date(); let r = await LookupSockets.certificate(h, port: 443)
    print("CERT \(h) \(Int(-t.timeIntervalSinceNow * 1000)) ms: \(r)")
}
