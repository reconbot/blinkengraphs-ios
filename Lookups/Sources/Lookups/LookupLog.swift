import Foundation

/// Every request the lookups send and what came back, for the debug report. In memory only, and only the newest.
public final class LookupLog: @unchecked Sendable {
    public static let shared = LookupLog()

    /// What a lookup is for: the view that shows it, and the host typed.
    public struct Scope: Equatable, Sendable {
        public let view: String, host: String
        public init(_ view: String, _ host: String) { self.view = view; self.host = host }
    }

    /// Set around a view's lookups, and inherited by every task they start. Without one nothing is kept.
    @TaskLocal public static var scope: Scope?

    /// A request whose reply is still to come.
    public struct Sent: Sendable {
        fileprivate let log: LookupLog, id: Int
        fileprivate let start = ContinuousClock.now

        /// The first counts.
        public func reply(_ text: @autoclosure () -> String) {
            log.finish(id, text().printable(LookupLog.mostText, lines: 200), after: ContinuousClock.now - start)
        }
    }

    struct Entry {
        let id: Int, scope: Scope, at: Date, request: String
        var reply: (text: String, took: Duration)?
    }

    /// Scalars kept of one request or reply. A registry's reply about a domain is some 3,000.
    static let mostText = 4096

    private let most: Int
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var count = 0

    public init(most: Int = 800) { self.most = most }

    public static func send(_ request: @autoclosure () -> String) -> Sent? { shared.send(request()) }

    /// Nil outside a view's lookups.
    public func send(_ request: @autoclosure () -> String, at: Date = Date()) -> Sent? {
        guard let scope = Self.scope else { return nil }
        let text = request().printable(Self.mostText)
        return lock.withLock {
            count += 1
            entries.append(Entry(id: count, scope: scope, at: at, request: text))
            if entries.count > most { entries.removeFirst(entries.count - most) }
            return Sent(log: self, id: count)
        }
    }

    private func finish(_ id: Int, _ text: String, after took: Duration) {
        lock.withLock {
            guard let i = entries.lastIndex(where: { $0.id == id }), entries[i].reply == nil else { return }
            entries[i].reply = (text, took)
        }
    }

    /// The requests about `host`, oldest first. `replies`: whether to include what was said, which can hold anything.
    public func text(host: String, replies: Bool) -> String {
        let kept = lock.withLock { entries.filter { $0.scope.host == host } }
        let clock = ISO8601DateFormatter()
        var out: [String] = []
        for e in kept {
            out += ["", "\(clock.string(from: e.at))  \(e.scope.view)"] + Self.indented(e.request, "  > ")
            guard let reply = e.reply else { out.append("  < still waiting"); continue }
            out.append("  < after \(Int((reply.took / .milliseconds(1)).rounded())) ms" + (replies ? "" : ", left out"))
            if replies { out += Self.indented(reply.text, "    ") }
        }
        return out.isEmpty ? "  none" : out.dropFirst().joined(separator: "\n")
    }

    /// Every line, so a reply can't pass for a part of the report.
    private static func indented(_ text: String, _ indent: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { indent + $0 }
    }
}

extension DNSAnswer {
    public var logged: String {
        switch self {
        case .none: "No such record"
        case .failed: "No answer"
        case .records(let r): r.logged
        }
    }
}

extension DNSReply {
    public var logged: String {
        let flags = ["code \(code)", authoritative ? "authoritative" : nil, authentic ? "signatures hold" : nil, truncated ? "truncated" : nil]
        return ([flags.compactMap { $0 }.joined(separator: ", ")] + [answers.logged] + (authority.isEmpty ? [] : ["authority:", authority.logged])).joined(separator: "\n")
    }
}

extension [Record] {
    fileprivate var logged: String {
        isEmpty ? "no records" : prefix(100).map { "\($0.name) \("\($0.type)".uppercased()) \($0.value.shown) (ttl \($0.ttl))" }.joined(separator: "\n")
    }
}

extension WebReply {
    public var logged: String {
        let lines = ["HTTP \(status)"] + headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        guard !body.isEmpty else { return lines.joined(separator: "\n") }
        // More than is kept, since control characters go.
        let start = body.prefix(LookupLog.mostText * 4)
        let text = start.contains(0) || start.starts(with: [0x1F, 0x8B]) ? "" : String(decoding: start, as: UTF8.self)
        return (lines + ["", "\(body.count) bytes\(isCut ? ", cut" : "")", text]).joined(separator: "\n")
    }
}
