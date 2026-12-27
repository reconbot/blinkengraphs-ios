import Foundation
enum Sockets { static func reverseDNS(_ a: String) -> String? { nil } }
extension Duration { var milliseconds: Double { self / .milliseconds(1) } }
setvbuf(stdout, nil, _IONBF, 0)
let dir = ".github/diagnostics/bimi/"
func file(_ n: String) -> Data { try! Data(contentsOf: URL(fileURLWithPath: dir + n)) }
let t = LookupSockets.bimi
let good = MarkCertificate.pem(String(decoding: file("good.pem"), as: UTF8.self))
let crl = RevocationList(file("issuer.crl"))!
var bent = file("issuer.crl"); bent[60] ^= 1
print("UNZIP", t.unzip(file("logo.svgz")) == file("logo.svg"), "fixture chain refused", !t.holds(good, Date()))
print("CRL signed by issuer", t.signed(good[1], crl.signed), "by another", t.signed(good[2], crl.signed), "bent", RevocationList(bent).map { t.signed(good[1], $0.signed) } as Any)
for d in ["cnn.com", "paypal.com", "ebay.com", "linkedin.com", "google.com", "apple.com", "chase.com", "digicert.com", "entrust.com", "globalsign.com", "ssl.com", "valimail.com", "redsift.com", "dmarcian.com", "zoom.us", "groupon.com", "wellsfargo.com", "amazon.com", "fastmail.com", "mailchimp.com", "bimigroup.org", "uber.com", "airbnb.com", "example.com", "github.com"] {
    let start = Date()
    let dmarc = await DMARC.read(d, ask: LookupSockets.ask)
    let r = await BIMI.read(d, dmarc: dmarc, now: Date(), ask: LookupSockets.ask, tools: t)
    let ms = Int(-start.timeIntervalSinceNow * 1000)
    if case .found(let b) = r {
        var e = "\(b.evidence)"
        if case .read(let c, let f, let rev) = b.evidence { e = "\(c.kind) \(c.mark ?? "-") | \(c.organization ?? "-") | \(c.issuer ?? "-") | faults \(f) | \(rev)" }
        print("BIMI \(d) \(ms) ms gap \(b.gap as Any) logo \(b.logo) :: \(e) :: \(b.blocker ?? "OK")")
    } else { print("BIMI \(d) \(ms) ms \(r)") }
}
