import Foundation
import Observation

/// What a page of lookups is made of: each part is asked for, and asked for again, on its own.
public protocol LookupPart: CaseIterable, Hashable, Sendable {
    /// The parts whose answers this one is asked with.
    var needs: [Self] { get }
}

/// The lookups about one subject, a part at a time (ADR 0058). What is on screen stays while a part is asked for
/// again, and gives way only to an answer with no more gaps than it has.
///
/// A part waits for those it needs. One that was never read, or left gaps, is asked for first. When a part's answer
/// changes, the parts read with the old one follow by themselves.
@MainActor @Observable
public final class LookupPage<Content, Part: LookupPart> {
    public typealias Read = @MainActor (Turn) async -> Void

    /// Of a part, or of the several parts one card shows.
    public struct Status: Equatable, Sendable {
        public var isAsking: Bool
        /// Something went unanswered the last time.
        public var hasGaps: Bool
        /// Set when the last answer had more gaps than an earlier one, which is still shown: when that one came.
        public var keptFrom: Date?

        public init(isAsking: Bool = false, hasGaps: Bool = false, keptFrom: Date? = nil) {
            self.isAsking = isAsking; self.hasGaps = hasGaps; self.keptFrom = keptFrom
        }
    }

    /// One reading of one part. `show` can be called as often as there is something to show.
    @MainActor
    public final class Turn {
        public let part: Part
        /// Nobody asked: a part it needs changed.
        public let isFollowUp: Bool
        private let page: LookupPage
        fileprivate var gaps = 0, kept = false, changed = false

        fileprivate init(_ part: Part, isFollowUp: Bool, _ page: LookupPage) { self.part = part; self.isFollowUp = isFollowUp; self.page = page }

        public var content: Content { page.content }

        /// `gaps`: how many of the questions behind `value` went unanswered.
        public func show<V: Equatable>(_ path: WritableKeyPath<Content, V?>, _ value: V, gaps: Int) {
            self.gaps += gaps
            if let before = page.gaps[path], gaps > before { return kept = true }
            page.gaps[path] = gaps
            guard page.content[keyPath: path] != value else { return }
            page.content[keyPath: path] = value
            changed = true
        }

        public func show<V: Equatable & Gapped>(_ path: WritableKeyPath<Content, V?>, _ value: V) { show(path, value, gaps: value.gaps) }
    }

    public let subject: String
    public private(set) var content: Content
    private var statuses: [Part: Status] = [:]
    /// When what is shown of each part came.
    @ObservationIgnored private var came: [Part: Date] = [:]
    /// Of what is shown.
    @ObservationIgnored private var gaps: [PartialKeyPath<Content>: Int] = [:]
    @ObservationIgnored private var running: [Part: Task<Void, Never>] = [:]
    /// Those of `running` past the wait for what they need, and those of them that it has changed for since.
    @ObservationIgnored private var reading: Set<Part> = []
    @ObservationIgnored private var outdated: Set<Part> = []
    @ObservationIgnored private var hasEnded = false
    @ObservationIgnored private let read: Read

    public init(_ subject: String, _ content: Content, read: @escaping Read) { self.subject = subject; self.content = content; self.read = read }

    /// Asks for these, and waits until they are in. One already being asked for isn't asked for twice.
    public func load(_ parts: [Part]) async {
        for part in parts { start(part, among: parts) }
        while let task = parts.lazy.compactMap({ self.running[$0] }).first { await task.value }
    }

    /// After an edit that gives this part more to ask.
    public func follow(_ part: Part) { if running[part] == nil { start(part, isFollowUp: true) } else if reading.contains(part) { outdated.insert(part) } }

    public func edit(_ change: (inout Content) -> Void) { change(&content) }

    /// Another subject took its place.
    public func end() {
        hasEnded = true
        for task in running.values { task.cancel() }
    }

    public func status(_ parts: [Part]) -> Status {
        let all = parts.compactMap { statuses[$0] }
        return Status(isAsking: all.contains(where: \.isAsking), hasGaps: all.contains(where: \.hasGaps), keptFrom: all.compactMap(\.keptFrom).min())
    }

    /// Screenshots only.
    public func preview(_ statuses: [Part: Status]) { self.statuses = statuses }

    @discardableResult
    private func start(_ part: Part, isFollowUp: Bool = false, among asked: [Part] = []) -> Task<Void, Never> {
        if let task = running[part] { return task }
        let first = part.needs.compactMap { need in
            running[need] ?? (asked.contains(need) || !isFollowUp && statuses[need]?.hasGaps != false ? start(need, among: asked) : nil)
        }
        statuses[part, default: Status()].isAsking = true
        let task = Task {
            for task in first { await task.value }
            reading.insert(part)
            let turn = Turn(part, isFollowUp: isFollowUp, self)
            await read(turn)
            finish(turn)
        }
        running[part] = task
        return task
    }

    private func finish(_ turn: Turn) {
        let part = turn.part
        running[part] = nil
        reading.remove(part)
        if !turn.kept { came[part] = Date() }
        statuses[part] = Status(hasGaps: turn.gaps > 0, keptFrom: turn.kept ? came[part] : nil)
        guard !hasEnded else { return }
        if outdated.remove(part) != nil { start(part, isFollowUp: true) }
        // Those never asked for stay so.
        if turn.changed { for other in Part.allCases where other.needs.contains(part) && statuses[other] != nil { follow(other) } }
    }
}
