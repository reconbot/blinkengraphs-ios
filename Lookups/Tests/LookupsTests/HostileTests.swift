import Foundation
import Testing
@testable import Lookups

/// Replies made to crash, stall or disguise. `Fuzz/` looks for more of them (ADR 0047).
@Suite struct HostileTests {
    @Test func textThatSteersOrPilesUpIsMadePlain() {
        #expect("safe\u{202E}gpj.exe\u{200B}\u{1B}[2J".tidy == "safegpj.exe [2J")
        #expect(("a" + String(repeating: "\u{301}", count: 100_000)).tidy.unicodeScalars.count == 5)
        #expect(String(repeating: "x", count: 100_000).tidy.unicodeScalars.count == 101)
        #expect("Zoë, Ngọc, 東京 🏠".tidy == "Zoë, Ngọc, 東京 🏠")
        #expect("a\nb\r\tc".printable(10) == "a\nb  c")
        #expect(String(repeating: "\n", count: 3000).printable(4096, lines: 3) == "\n\n" + String(repeating: " ", count: 2998))
        #expect(Record.Value.text("a\nb").shown == "a b")
    }

    @Test func longListsAreCounted() {
        #expect(["a", "b"].listed(2) == "a, b")
        #expect(["a", "b", "c", "d"].listed(2) == "a, b and 2 more")
    }

    /// 64 names of nothing but pointers, each to labels far past what a name may hold.
    @Test func aNamePastItsLimitIsNoName() {
        func message(labels: Int) -> [UInt8] {
            let label: [UInt8] = [63] + [UInt8](repeating: 0x61, count: 63)
            return [0, 7, 0x84, 0, 0, 1, 0, 0, 0, 0, 0, 0] + (0..<labels).flatMap { _ in label } + [0, 0, 16, 0, 1]
        }
        #expect(DNSReply(message(labels: 3), id: 7) != nil)
        #expect(DNSReply(message(labels: 4), id: 7) == nil)
    }

    @Test func aNameWithBytesThatDoNotPrintShowsThem() throws {
        let record = try #require(Record(name: "example.com", type: 2, ttl: 1, data: [5, 0x61, 0x1B, 0, 0x20, 0x62, 0]))
        #expect(record.value == .host("a\u{FFFD}\u{FFFD}\u{FFFD}b"))
    }

    @Test(arguments: ["-9", "-1", "33", "x", ""]) func aBlockNoAddressFitsIsSkipped(_ length: String) throws {
        let list = try #require(RDAPNetworks(Data(#"{"services":[[["192.0.2.0/\#(length)"],["https://example.com/"]]]}"#.utf8)))
        #expect(list.url(for: "192.0.2.1") == nil)
    }

    @Test func aliasesAreFollowedOnlySoFar() {
        let records = (0..<5000).map { Record(name: "\($0).example", type: .cname, ttl: 1, value: .host("\($0 + 1).example")) }
        #expect(Forward("0.example", records).chain.count == 32)
    }

    @Test func onlySoManyServersAreAsked() async {
        let ask: Ask = { name, type in
            .records((0..<3000).map {
                Record(name: name, type: type, ttl: 1, value: type == .srv ? .service(priority: 0, port: UInt16($0 % 2), host: "\($0).example")
                    : .mail(preference: 1, host: "\($0).example"))
            })
        }
        guard case .servers(let servers) = await MailRoute.read("example.com", ask: ask) else { return #expect(Bool(false)) }
        #expect(servers.count == mostServers)
        let candidates = await SendingServer.candidates("example.com", route: .itself, ask: ask)
        #expect(candidates.count == 16)
        #expect(candidates.allSatisfy { $0.port > 0 })
    }

    @Test(arguments: ["-12 a\r\n", "+22 a\r\n", " 22 a\r\n", "099 a\r\n"]) func aReplyNeedsARealCode(_ text: String) { #expect(SMTPReply(text) == nil) }

    @Test func aServiceCannotFillTheScreen() throws {
        let port = try #require(ServicePort.common.first { $0.port == 80 })
        let long = String(repeating: "a", count: 20_000), marks = "e" + String(repeating: "\u{301}", count: 10_000)
        let reply = "HTTP/1.1 302 Found\r\nServer: \(marks)\r\nLocation: https://\(long)/\r\n\r\n<title>\(marks)\(long)</title>"
        let service = Service(port, reply: Array(reply.utf8))
        for line in [service.name] + service.details { #expect(line.unicodeScalars.count < 150) }
    }

    @Test func manyAnswersToEveryKeyAreNotKeys() async {
        let records = (0..<2000).map { Record(name: "x", type: .txt, ttl: 1, value: .text("v=DKIM1; p=\($0)")) }
        #expect(await DKIMKey.find("example.com", nonsense: "zz") { _, _ in .records(records) } == [])
    }
}
