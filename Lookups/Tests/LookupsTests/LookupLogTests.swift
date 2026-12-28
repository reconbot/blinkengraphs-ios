import Foundation
import Testing
@testable import Lookups

struct LookupLogTests {
    private func scoped<T>(_ host: String = "example.com", _ work: () throws -> T) rethrows -> T {
        try LookupLog.$scope.withValue(.init("Domain", host), operation: work)
    }

    @Test func keepsARequestWithItsReply() {
        let log = LookupLog()
        scoped { log.send("GET https://rdap.example/domain/example.com", at: Date(timeIntervalSince1970: 0))?.reply("HTTP 200\n\n{}") }
        let text = log.text(host: "example.com", replies: true)
        #expect(text.hasPrefix("1970-01-01T00:00:00Z  Domain\n  > GET https://rdap.example/domain/example.com\n  < after "))
        #expect(text.hasSuffix(" ms\n    HTTP 200\n    \n    {}"))
    }

    @Test func keepsNothingOutsideAView() {
        let log = LookupLog()
        #expect(log.send("GET /") == nil)
        #expect(log.text(host: "example.com", replies: true) == "  none")
    }

    @Test func showsOneHostAlone() {
        let log = LookupLog()
        _ = scoped("other.example") { log.send("A other.example") }
        #expect(log.text(host: "example.com", replies: true) == "  none")
    }

    @Test func saysWhatIsStillWaiting() {
        let log = LookupLog()
        _ = scoped { log.send("A example.com") }
        #expect(log.text(host: "example.com", replies: true).hasSuffix("  < still waiting"))
    }

    @Test func leavesRepliesOutWhenAsked() {
        let log = LookupLog()
        scoped { log.send("SMTP mail.example.com:25")?.reply("250 hello 203.0.113.9") }
        let text = log.text(host: "example.com", replies: false)
        #expect(text.contains("mail.example.com") && !text.contains("203.0.113.9"))
    }

    @Test func dropsTheOldest() {
        let log = LookupLog(most: 2)
        scoped { for i in 1...3 { log.send("request \(i)")?.reply("reply \(i)") } }
        let text = log.text(host: "example.com", replies: true)
        #expect(!text.contains("reply 1") && text.contains("reply 2") && text.contains("reply 3"))
    }

    @Test func aReplyCannotPassForTheReport() {
        let log = LookupLog()
        scoped { log.send("GET /")?.reply("a\nVerdict\r\n\u{202E}b" + String(repeating: "x", count: 100_000)) }
        let lines = log.text(host: "example.com", replies: true).split(separator: "\n").dropFirst()
        #expect(lines.allSatisfy { $0.hasPrefix("  ") })
        #expect(lines.joined().unicodeScalars.count < 5000 && !lines.joined().contains("\u{202E}"))
    }

    @Test func tasksInheritTheView() async {
        let log = LookupLog()
        await LookupLog.$scope.withValue(.init("Email", "example.com")) { await Task { log.send("MX example.com")?.reply("none") }.value }
        #expect(log.text(host: "example.com", replies: true).contains("Email\n  > MX example.com"))
    }

    @Test func webReplies() throws {
        var reply = WebReply(limit: 1 << 20)
        try reply.append(Array("HTTP/1.1 429 Too Many Requests\r\nRetry-After: 60\r\nContent-Length: 4\r\n\r\nwait".utf8))
        #expect(reply.logged == "HTTP 429\ncontent-length: 4\nretry-after: 60\n\n4 bytes\nwait")
    }
}

struct OutlineTests {
    @Test func aRegistration() {
        let r = RegistrationReading.found(Registration(registrar: "Example Registrar", expires: Date(timeIntervalSince1970: 0), nameServers: ["a.example", "b.example"]))
        #expect(Outline.text(r) == """
              found
                registrar: Example Registrar
                registered: -
                expires: 1970-01-01T00:00:00Z
                nameServers: 2
                  •: a.example
                  •: b.example
                status: none
                isWhois: false
                contacts: none
                registrarRecord: -
            """)
    }

    @Test func plainCasesAndPairs() {
        #expect(Outline.text(RegistrationReading.unanswered) == "  unanswered")
        #expect(Outline.text([UInt16(443): PortReading.closed, 80: .silent]) == "    80: silent\n    443: closed")
        #expect(Outline.text(NameServerReading(host: "a.example", outcome: .answered(ms: 12.34, serial: 7))) == "  host: a.example\n  outcome: answered\n    ms: 12.3\n    serial: 7")
    }

    @Test func longListsAreCut() {
        let text = Outline.text((0..<5000).map { "name\($0)" })
        #expect(text.hasSuffix("and 4900 more") && text.split(separator: "\n").count == 101)
    }
}

struct ContactTests {
    @Test func aStrangersContactsHaveASize() throws {
        let long = String(repeating: "x\u{202E}", count: 10_000)
        let card: [Any] = ["vcard", [["fn", [String: Any](), "text", long], ["adr", [String: Any](), "text", Array(repeating: long, count: 100)], ["contact-uri", [String: Any](), "uri", "https://a.example/" + long]]]
        let entities = (0..<10).map { ["roles": ["registrant"], "vcardArray": card, "handle": "\($0)"] as [String: Any] }
        let all = Contact.read(rdap: try JSONSerialization.data(withJSONObject: ["entities": entities]))
        #expect(all.count == 1 && all[0].form == nil)
        #expect((all[0].name?.unicodeScalars.count ?? 0) <= 101 && (all[0].address?.unicodeScalars.count ?? 0) < 1000)
    }

    @Test(arguments: ["[]", "{\"entities\":{}}", "{\"entities\":[{\"roles\":[\"registrant\"],\"vcardArray\":[1,[[],[1,2,3,4],[\"adr\",1,2,3]]]}]}"])
    func oddShapesHaveNone(_ json: String) { #expect(Contact.read(rdap: Data(json.utf8)).isEmpty) }
}
