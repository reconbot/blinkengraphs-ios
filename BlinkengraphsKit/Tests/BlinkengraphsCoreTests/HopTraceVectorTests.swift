import Testing
import BlinkengraphsCore

struct HopTraceVector: Decodable {
    let hop_window: Int
    let ticks: [[HopResult]]
    let expected: [HopRow]
}

@Test func hopTraceVectors() throws {
    for (name, v) in try Spec.vectors("hop-trace", as: HopTraceVector.self) {
        var trace = HopTrace(hopWindow: v.hop_window)
        for tick in v.ticks { for r in tick { trace.record(r) } }
        let table = trace.table
        #expect(table.count == v.expected.count, "\(name) row count")
        for (got, want) in zip(table, v.expected) {
            #expect(got.ttl == want.ttl && got.addr == want.addr && got.sent == want.sent, "\(name) ttl \(want.ttl)")
            #expect(close(got.loss, want.loss), "\(name) ttl \(want.ttl) loss")
            #expect(close(got.lastMs, want.lastMs), "\(name) ttl \(want.ttl) last")
            #expect(close(got.bestMs, want.bestMs), "\(name) ttl \(want.ttl) best")
            #expect(close(got.avgMs, want.avgMs), "\(name) ttl \(want.ttl) avg")
            #expect(close(got.worstMs, want.worstMs), "\(name) ttl \(want.ttl) worst")
        }
    }
}

private func row(_ ttl: Int, _ addr: String?) -> HopRow {
    HopRow(ttl: ttl, addr: addr, sent: 5, loss: addr == nil ? 1 : 0, lastMs: nil, bestMs: nil, avgMs: nil, worstMs: nil)
}

// The cases of spec `vectors/hop-display`, until the pinned spec carries them.
private func folded(_ rows: [HopRow]) -> [String] {
    HopTrace.foldingSilentHops(rows).map {
        switch $0 {
        case .hop(let r): "\(r.ttl)"
        case .silent(let t): "\(t.lowerBound)-\(t.upperBound)"
        }
    }
}

@Test func silentRunsFold() {
    #expect(folded([row(1, "a"), row(2, nil), row(3, nil), row(4, "b"), row(5, "c")]) == ["1", "2-3", "4", "5"])
    #expect(folded([row(1, nil), row(2, nil), row(3, "a"), row(4, nil), row(5, "b"), row(6, nil), row(7, nil), row(8, nil)])
        == ["1-2", "3", "4", "5", "6-8"])
}

@Test func silentTailFolds() {
    #expect(folded([row(1, "100.68.70.116")] + (2...30).map { row($0, nil) }) == ["1", "2-30"])
}

@Test func aLoneSilentHopKeepsItsRow() {
    #expect(folded([row(1, "a"), row(2, nil), row(3, "b")]) == ["1", "2", "3"])
}
