import Foundation
import Testing
@testable import Lookups

/// The RFC 7208 test suite, https://github.com/sdgathman/pyspf/blob/master/test/rfc7208-tests.yml,
/// converted to JSON; its license is beside it. It asks what a receiver answers for one sender.
/// The app has no sender and reads the record itself, so these hold it to the part both share:
/// which records are in error, which are missing, and which work.
@Suite struct SPFStandardTests {
    struct Scenario: Decodable {
        struct Case: Decodable { let name, section, domain: String; let results: [String] }
        let description: String
        let tests: [Case]
        /// By name: a record type and its value. TIMEOUT stands for every type after it.
        let zones: [String: [[String]]]

        var ask: Ask {
            { [zones] asked, type in
                var name = asked.lowercased(), found: [Record] = []
                // As a resolver would.
                if let alias = zones[name]?.first(where: { $0[0] == "CNAME" }) { name = alias[1] }
                for r in zones[name] ?? [] {
                    switch (r[0], type) {
                    case ("TIMEOUT", _): return found.isEmpty ? .failed : .records(found)
                    case ("TXT", .txt): found.append(Record(name: name, type: type, ttl: 1, value: .text(r[1])))
                    case ("A", .a), ("AAAA", .aaaa): found.append(Record(name: name, type: type, ttl: 1, value: .address(r[1])))
                    case ("MX", .mx): found.append(Record(name: name, type: type, ttl: 1, value: .mail(preference: 0, host: r[1])))
                    default: break
                    }
                }
                return found.isEmpty ? .none : .records(found)
            }
        }
    }

    /// Where a receiver's answer depends on the sender, so the record alone can't tell.
    static let skipped = [
        "include-at-limit": "the sender matches ip4 before the eleventh lookup; one that didn't would get permerror",
    ]

    static func outcome(_ spf: SPF?) -> String {
        guard let spf else { return "temperror" }
        if spf.problems.contains(where: \.isFatal) { return "permerror" }
        if spf.problems.contains(where: { $0.isUnanswered }) { return "temperror" }
        return spf.record == nil ? "none" : "works"
    }

    @Test func agreesWithTheSuite() async throws {
        let url = try #require(Bundle.module.url(forResource: "RFC7208/tests", withExtension: "json"))
        let suite = try JSONDecoder().decode([Scenario].self, from: Data(contentsOf: url))
        var checked = 0, unused = Set(Self.skipped.keys)
        for scenario in suite {
            for test in scenario.tests {
                if unused.remove(test.name) != nil { continue }
                let expected = Set(test.results.map { ["pass", "fail", "softfail", "neutral"].contains($0) ? "works" : $0 })
                let spf = await SPF.read(test.domain, ask: scenario.ask)
                #expect(expected.contains(Self.outcome(spf)), "\(test.name) (section \(test.section)): \(spf?.record ?? "no record"), \(spf?.problems ?? [])")
                checked += 1
            }
        }
        #expect(unused.isEmpty)
        #expect(checked == suite.map(\.tests.count).reduce(0, +) - Self.skipped.count)
    }
}
