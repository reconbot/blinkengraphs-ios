/// The keys a domain signs mail with (RFC 6376). DNS can't list them: a key is found only by its
/// selector, a name the sender made up. So finding none proves nothing.
public struct DKIMKey: Equatable, Sendable {
    public let selector: String
    /// An empty `p` takes the key out of use (section 3.6.1).
    public let revoked: Bool
    public let testing: Bool

    /// What common mail services name theirs.
    public static let common = [
        "google", "selector1", "selector2", "k1", "k2", "k3", "s1", "s2", "default", "dkim", "mail", "smtp",
        "fm1", "fm2", "fm3", "protonmail", "protonmail2", "protonmail3", "sig1", "zoho", "mandrill", "mxvault", "pm", "key1", "key2",
    ]

    public static func isSelector(_ text: String) -> Bool {
        !text.isEmpty && text.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            (1...63).contains($0.utf8.count) && $0.utf8.allSatisfy { $0 == 45 || $0 == 95 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
        }
    }

    /// Nil when nothing was answered at all. `nonsense` is a selector nobody has: a domain that
    /// answers it answers every name, and those answers aren't keys.
    public static func find(_ domain: String, selectors: [String] = common, nonsense: String, ask: @escaping Ask) async -> [DKIMKey]? {
        @Sendable func texts(_ selector: String) async -> [String]? {
            let answer = await ask("\(selector)._domainkey.\(domain)", .txt)
            return answer == .failed ? nil : answer.texts
        }
        let wildcard = Set(await texts(nonsense) ?? [])
        let found = await withTaskGroup(of: (Int, [String]?).self) { group in
            for (i, selector) in selectors.enumerated() { group.addTask { (i, await texts(selector)) } }
            var out = [[String]?](repeating: nil, count: selectors.count)
            for await (i, t) in group { out[i] = t }
            return out
        }
        guard found.contains(where: { $0 != nil }) else { return nil }
        return zip(selectors, found).compactMap { selector, texts in
            (texts ?? []).filter { !wildcard.contains($0) }.lazy.compactMap { DKIMKey(selector, $0) }.first
        }
    }

    init?(_ selector: String, _ record: String) {
        let tags = tags(record)
        // `v` may be left out, but where present it comes first and is DKIM1.
        guard let key = tags.first(where: { $0.name == "p" }), tags.first(where: { $0.name == "v" }).map({ $0.value == "DKIM1" }) ?? true
        else { return nil }
        self.selector = selector
        revoked = key.value.isEmpty
        testing = tags.first { $0.name == "t" }?.value.split(separator: ":").contains("y") ?? false
    }
}
