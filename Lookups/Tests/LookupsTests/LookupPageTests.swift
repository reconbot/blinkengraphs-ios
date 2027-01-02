import Foundation
import Testing
@testable import Lookups

/// A page of three parts: `zone`, and two asked with its answer, `list` with that of `names` too.
@MainActor
struct LookupPageTests {
    enum Part: LookupPart {
        case zone, names, list
        var needs: [Part] {
            switch self {
            case .zone: []
            case .names: [.zone]
            case .list: [.zone, .names]
            }
        }
    }

    struct Content { var zone: DNSAnswer?, names: [DNSAnswer]?, list: String?, each: [String: Liveness.Answer] = [:] }

    /// What the network would say, and what was asked of it.
    @MainActor final class Network {
        var zone = Network.found("example.com")
        var names = [Network.found("a")]
        var asked: [Part] = [], followed: [Part] = []
        /// A part held here isn't answered until let go.
        var held: Set<Part> = []

        static func found(_ text: String) -> DNSAnswer { .records([Record(name: "x", type: .txt, ttl: 1, value: .text(text))]) }

        func page() -> LookupPage<Content, Part> {
            LookupPage("example.com", Content()) { [self] turn in
                asked.append(turn.part)
                if turn.isFollowUp { followed.append(turn.part) }
                let made = turn.content
                while held.contains(turn.part) { await Task.yield() }
                switch turn.part {
                case .zone: turn.show(\.zone, zone)
                case .names: turn.show(\.names, names)
                case .list: turn.show(\.list, ((made.zone?.texts ?? []) + (made.names ?? []).flatMap(\.texts)).joined(separator: " "), gaps: 0)
                }
            }
        }

        func until(_ isSo: () -> Bool) async { while !isSo() { await Task.yield() } }
    }

    @Test func partsWaitForWhatTheyNeed() async {
        let network = Network(), page = network.page()
        await page.load([.list, .names, .zone])
        #expect(network.asked == [.zone, .names, .list])
        #expect(page.content.list == "example.com a")
        #expect(page.status(Part.allCases) == .init())
    }

    @Test func onePartIsAskedAgainAlone() async {
        let network = Network(), page = network.page()
        await page.load(Part.allCases)
        network.asked = []
        await page.load([.names])
        #expect(network.asked == [.names])
    }

    @Test func theAnswerStaysWhileAskedAgain() async {
        let network = Network(), page = network.page()
        await page.load(Part.allCases)
        network.held = [.names]
        let again = Task { await page.load([.names]) }
        await network.until { page.status([.names]).isAsking }
        #expect(page.content.names == [Network.found("a")])
        #expect(!page.status([.zone]).isAsking)
        network.held = []
        await again.value
        #expect(!page.status([.names]).isAsking)
    }

    @Test func silenceDoesNotReplaceAnAnswer() async {
        let network = Network(), page = network.page()
        await page.load(Part.allCases)
        network.names = [.failed]
        await page.load([.names])
        #expect(page.content.names == [Network.found("a")])
        #expect(page.status([.names]).hasGaps)
        #expect(page.status([.names]).keptFrom != nil)
        // An answer that there is none does.
        network.names = [.none]
        await page.load([.names])
        #expect(page.content.names == [DNSAnswer.none])
        #expect(page.status([.names]) == .init())
    }

    @Test func anAnswerWithFewerGapsReplacesOneWithMore() async {
        let network = Network(), page = network.page()
        network.names = [.failed, .failed, Network.found("a")]
        await page.load(Part.allCases)
        #expect(page.status([.names]) == .init(hasGaps: true))
        network.names = [.failed, Network.found("b"), .none]
        await page.load([.names])
        #expect(page.content.names == network.names)
        #expect(page.status([.names]) == .init(hasGaps: true))
    }

    @Test func aNeedThatWentUnansweredIsAskedAgainToo() async {
        let network = Network(), page = network.page()
        network.zone = .failed
        await page.load(Part.allCases)
        network.zone = Network.found("example.org")
        network.asked = []
        await page.load([.names])
        #expect(network.asked.prefix(2) == [.zone, .names])
        // The list was made without the domain, so it follows.
        await network.until { page.content.list == "example.org a" }
    }

    @Test func whatWasReadWithAnOldAnswerFollows() async {
        let network = Network(), page = network.page()
        await page.load(Part.allCases)
        network.names = [Network.found("b")]
        await page.load([.names])
        await page.load([])
        await network.until { page.content.list == "example.com b" }
        #expect(network.followed == [.list])
    }

    @Test func aChangeDuringAReadingIsReadAfterIt() async {
        let network = Network(), page = network.page()
        await page.load(Part.allCases)
        network.held = [.list]
        network.asked = []
        let list = Task { await page.load([.list]) }
        await network.until { network.asked == [.list] }
        network.names = [Network.found("b")]
        await page.load([.names])
        network.held = []
        await list.value
        #expect(page.content.list == "example.com b")
        #expect(network.asked == [.list, .names, .list])
    }

    @Test func askingTwiceAsksOnce() async {
        let network = Network(), page = network.page()
        // The first is still asking when the second begins.
        network.held = [.zone]
        let first = Task { await page.load(Part.allCases) }
        await network.until { network.asked == [.zone] }
        var isAsked = false
        let second = Task {
            isAsked = true
            await page.load([.zone, .names])
        }
        await network.until { isAsked }
        network.held = []
        await first.value
        await second.value
        #expect(network.asked == [.zone, .names, .list])
    }

    @Test func aPartNeverAskedForIsNotStartedByAChange() async {
        let network = Network(), page = network.page()
        await page.load([.names])
        for _ in 0..<20 { await Task.yield() }
        #expect(network.asked == [.zone, .names])
    }

    @Test func rowsOfOnePartAreKeptEachOnItsOwn() async {
        let network = Network()
        let page = LookupPage<Content, Part>("example.com", Content()) { turn in
            // `held` stands for the names without an answer.
            let down = !network.held.isEmpty
            turn.show(\.each["a"], down ? .init(.unanswered) : .init(.live))
            turn.show(\.each["b"], .init(.live, addresses: down ? ["192.0.2.1"] : []))
        }
        await page.load([.zone])
        network.held = [.zone]
        await page.load([.zone])
        #expect(page.content.each == ["a": .init(.live), "b": .init(.live, addresses: ["192.0.2.1"])])
        #expect(page.status([.zone]).keptFrom != nil)
    }
}
