import Testing
@testable import Lookups

@Suite struct VerifiedServicesTests {
    @Test func namesEachServiceOnceTheMostCommonFirst() {
        // Two of one company's, and in another order than the table's.
        let texts = ["stripe-verification=923c", "v=spf1 include:_spf.google.com ~all", "MS=ms81951275", "stripe-verification=69ef",
                     "google-site-verification=J9Nj", "one nobody knows"]
        #expect(VerifiedServices.read(texts) == ["Google", "Microsoft", "Stripe"])
        #expect(VerifiedServices.read(texts.reversed()) == ["Google", "Microsoft", "Stripe"])
        #expect(VerifiedServices.read([]) == [])
    }

    /// As popular domains published them in December 2026.
    @Test(arguments: [
        ("anthropic-domain-verification-4az7qn=if8Y", "Anthropic"), ("cursor-domain-verification-gtfwmt=1rfL", "Cursor"),
        ("ZOOM_verify_iAqiiWW1TdK", "Zoom"), ("zoom-domain-verification = e974", "Zoom"), ("ahrefs-site-verification_7743", "Ahrefs"),
        ("yandex-verification: 35c08d23099dc863", "Yandex"), ("  Dynatrace-site-verification=7d88", "Dynatrace"),
        ("v=verifydomain MS=ms22146670", "Microsoft"), ("asv=894f", "Asana"), ("h1-domain-verification=DmNb", "HackerOne"),
    ]) func realRecords(_ text: String, _ name: String) { #expect(VerifiedServices.name(text) == name) }

    @Test(arguments: ["", " ", "v=spf1 include:stripe.com -all", "my stripe-verification=1", "domain-verification=a25c", "\u{301}ms=", "MSN=1"])
    func anythingElseIsNobodys(_ text: String) { #expect(VerifiedServices.name(text) == nil) }

    @Test func theTableIsSound() {
        let marks = VerifiedServices.known.flatMap(\.marks)
        #expect(Set(marks).count == marks.count && Set(VerifiedServices.known.map(\.name)).count == VerifiedServices.known.count)
        for mark in marks {
            #expect(mark == mark.lowercased() && mark.unicodeScalars.count <= 48)
            #expect(VerifiedServices.known.first { $0.name == VerifiedServices.name(mark) }?.marks.contains(mark) == true, "\(mark)")
        }
    }

    @Test func hugeRecordsAreCheap() {
        let long = "ms=" + String(repeating: "\u{301}", count: 60_000)
        var found: [String] = []
        let took = ContinuousClock().measure { found = VerifiedServices.read(Array(repeating: long, count: 3000)) }
        #expect(found == ["Microsoft"] && took < .seconds(2))
    }
}
