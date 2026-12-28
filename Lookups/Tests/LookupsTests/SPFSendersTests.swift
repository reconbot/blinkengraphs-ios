import Testing
@testable import Lookups

@Suite struct SPFSendersTests {
    /// Records by name, each as its type and value; a name that isn't there has none.
    private func senders(_ record: String, _ zones: [String: [(RecordType, String)]] = [:], down: Set<String> = []) async -> SPFSenders {
        await SPFSenders.read("a.test", record: record) { name, type in
            if down.contains(name) { return .failed }
            let found = (zones[name] ?? []).filter { $0.0 == type }.map { type, value in
                Record(name: name, type: type, ttl: 1, value: type == .txt ? .text(value) : type == .mx ? .mail(preference: 1, host: value) : .address(value))
            }
            return found.isEmpty ? .none : .records(found)
        }
    }

    @Test func includesAreFollowedToTheirAddresses() async {
        let s = await senders("v=spf1 ip4:192.0.2.1 include:b.test include:c.test -all", [
            "b.test": [(.txt, "v=spf1 ip4:198.51.100.0/24 include:d.test ~all")], "c.test": [(.txt, "v=spf1 ip6:2001:db8::/32 -all")],
            "d.test": [(.txt, "v=spf1 ip4:203.0.113.7 ip4:192.0.2.1 -all")],
        ])
        #expect(s.sources.map(\.name) == ["a.test", "b.test", "c.test", "d.test"])
        #expect(s.sources.map(\.via) == [nil, "a.test", "a.test", "b.test"])
        #expect(s.addresses == ["192.0.2.1", "198.51.100.0/24", "2001:db8::/32", "203.0.113.7"])
        #expect(!s.isCut && !s.letsEveryoneSend)
    }

    /// As mit.edu's does: receivers stop at the tenth lookup, and the list goes on.
    @Test func aChainPastTheReceiversLimitIsReadToItsEnd() async {
        let zones = Dictionary(uniqueKeysWithValues: (1...12).map { ("h\($0).test", [(RecordType.txt, "v=spf1 ip4:192.0.2.\($0) \($0 < 12 ? "include:h\($0 + 1).test" : "") -all")]) })
        #expect(await senders("v=spf1 include:h1.test -all", zones).addresses.count == 12)
    }

    @Test func serversAreFollowedToTheirAddresses() async {
        let s = await senders("v=spf1 a/24//64 mx a:gone.test a:down.test -all", [
            "a.test": [(.a, "192.0.2.9"), (.aaaa, "2001:db8::9"), (.mx, "MX1.test."), (.mx, "gone.test")], "mx1.test": [(.a, "198.51.100.3")],
        ], down: ["down.test"])
        #expect(s.sources[0].senders.map(\.who) == [
            .addresses(["192.0.2.9/24", "2001:db8::9/64"], host: "a.test"), .addresses(["198.51.100.3"], host: "mx1.test"),
            .noAddress(host: "gone.test"), .noAddress(host: "gone.test"), .unanswered(host: "down.test"),
        ])
    }

    @Test func whatDependsOnTheSenderStaysARule() async {
        let s = await senders("v=spf1 exists:%{i}.b.test include:%{d}.c.test a:%{h} ptr -all")
        #expect(s.sources.count == 1)
        #expect(s.sources[0].senders.map(\.who) == [.rule("exists:%{i}.b.test"), .rule("include:%{d}.c.test"), .rule("a:%{h}"), .rule("ptr")])
    }

    @Test func onlyWhatPassesIsAllowed() async {
        let s = await senders("v=spf1 -ip4:192.0.2.1 ~include:b.test ip4:192.0.2.2 ?all", ["b.test": [(.txt, "v=spf1 ip4:192.0.2.3 -all")]])
        #expect(s.addresses == ["192.0.2.2"])
        #expect(s.sources[1].senders.map(\.allowed) == [false])
    }

    @Test func aRecordReadsAsLines() async {
        let s = await senders("v=spf1 ip4:192.0.2.1 a:x.test exists:%{i}.b.test -ip4:192.0.2.8 ip4:192.0.2.2 include:c.test -all",
                              ["x.test": [(.a, "198.51.100.1")], "c.test": [(.txt, "v=spf1 -all")]])
        #expect(s.sources[0].lines == ["192.0.2.1, 192.0.2.2", "Not allowed: 192.0.2.8", "x.test: 198.51.100.1", "exists:%{i}.b.test (depends on the sender)"])
        #expect(s.sources[1].lines == ["No servers of its own"])
    }

    @Test func nothingAfterAllIsListed() async {
        #expect(await senders("v=spf1 -all ip4:192.0.2.1 redirect=b.test").sources == [.init(name: "a.test", via: nil, outcome: .read([]))])
        let led = await senders("v=spf1 redirect=b.test ip4:192.0.2.1", ["b.test": [(.txt, "v=spf1 ip4:192.0.2.2 -all")]])
        #expect(led.addresses == ["192.0.2.1", "192.0.2.2"])
    }

    @Test func anIncludeThatLetsEveryoneSendIsNoticed() async {
        #expect(await senders("v=spf1 include:b.test -all", ["b.test": [(.txt, "v=spf1 +all")]]).letsEveryoneSend)
        #expect(await !senders("v=spf1 ~include:b.test -all", ["b.test": [(.txt, "v=spf1 +all")]]).letsEveryoneSend)
    }

    @Test func recordsThatCannotBeReadSaySo() async {
        let s = await senders("v=spf1 include:none.test include:two.test include:typo.test include:down.test include:a.test -all", [
            "two.test": [(.txt, "v=spf1 -all"), (.txt, "v=spf1 ~all")], "typo.test": [(.txt, "v=spf1 ipv4:192.0.2.1 -all")],
        ], down: ["down.test"])
        #expect(s.sources.dropFirst().map(\.outcome) == [.unusable, .unusable, .unusable, .unanswered])
    }

    /// Every record includes a hundred more, and every server has a thousand addresses.
    @Test func aRecordThatNeverEndsIsCut() async {
        let asked = Counter()
        let s = await SPFSenders.read("a.test", record: "v=spf1 a:x.test include:0.test -all") { name, type in
            await asked.add(name)
            return switch type {
            case .txt: .records([Record(name: name, type: .txt, ttl: 1, value: .text(
                "v=spf1 " + (0..<100).map { "include:\($0).\(name) a:\($0).\(name) " }.joined() + "-all"))])
            default: .records((0..<1000).map { Record(name: name, type: type, ttl: 1, value: .address("192.0.2.\($0 % 256)")) })
            }
        }
        #expect(await asked.names.count == SPFSenders.nameLimit)
        #expect(s.isCut)
        #expect(s.sources.count == SPFSenders.nameLimit + 2)
        #expect(s.sources.firstIndex { $0.outcome == .notAsked } == s.sources.count - 1)
    }

    private actor Counter {
        var names = Set<String>()
        func add(_ name: String) { names.insert(name) }
    }
}
