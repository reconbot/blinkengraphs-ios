import Foundation

/// Whom a registration names for a domain, as far as it is public (the spec's rules/domain.md, "Registration").
public struct Contact: Equatable, Sendable {
    /// In the order they are shown.
    public enum Role: String, CaseIterable, Sendable { case registrant, administrative, technical, billing }

    public var roles: [Role] = []
    public var name: String?
    public var organization: String?
    public var email: String?
    public var phone: String?
    public var address: String?
    /// A web page that passes a message on, which some registrars give in place of an email.
    public var form: String?

    /// Of an RDAP domain object; empty when none is public.
    public static func read(rdap data: Data) -> [Contact] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let entities = json["entities"] as? [[String: Any]] else { return [] }
        return merged(entities.prefix(most).map { entity in
            var c = Contact(roles: (entity["roles"] as? [String] ?? []).compactMap(Role.init))
            // jCard (RFC 7095): ["vcard", [["fn", {}, "text", "Name"], …]]
            let card = entity["vcardArray"] as? [Any] ?? []
            guard !c.roles.isEmpty, card.count > 1, let properties = card[1] as? [Any] else { return c }
            for case let p as [Any] in properties.prefix(100) where p.count > 3 {
                let options = p[1] as? [String: Any] ?? [:]
                switch p[0] as? String {
                case "fn": c.name = c.name ?? shown(p[3] as? String)
                case "org": c.organization = c.organization ?? shown(p[3] as? String ?? (p[3] as? [Any])?.first as? String)
                case "email": c.email = c.email ?? email(p[3] as? String)
                case "tel":
                    let kinds = options["type"] as? [String] ?? [options["type"] as? String ?? ""]
                    if c.phone == nil, !kinds.contains(where: { $0.lowercased() == "fax" }) { c.phone = phone(p[3] as? String) }
                case "adr":
                    var parts = (p[3] as? [Any] ?? []).prefix(7).flatMap { $0 as? [String] ?? [$0 as? String ?? ""] }
                    if parts.allSatisfy(\.isEmpty) { parts = (options["label"] as? String ?? "").components(separatedBy: .newlines) }
                    // RFC 8605: a country as its code, where the address leaves its name empty.
                    if (p[3] as? [Any])?.last as? String == "" { parts.append(options["cc"] as? String ?? "") }
                    c.address = c.address ?? address(parts)
                case "contact-uri": c.form = c.form ?? form(p[3] as? String)
                default: break
                }
            }
            return c
        })
    }

    /// Of a whois reply in ICANN's layout, `Registrant Name: …`; any other is left unread.
    static func read(whois reply: String) -> [Contact] {
        let starts: [(String, Role)] = [("registrant ", .registrant), ("admin ", .administrative), ("tech ", .technical), ("billing ", .billing)]
        var fields: [Role: [String: String]] = [:]
        for line in reply.unicodeScalars.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            guard let (start, role) = starts.first(where: { key.hasPrefix($0.0) }) else { continue }
            let field = String(key.dropFirst(start.count)), value = String(line[line.index(after: colon)...])
            if fields[role]?[field] == nil { fields[role, default: [:]][field] = value }
        }
        return merged(Role.allCases.compactMap { role in
            guard let f = fields[role] else { return nil }
            return Contact(roles: [role], name: shown(f["name"]), organization: shown(f["organization"]), email: email(f["email"]),
                           phone: phone([f["phone"], shown(f["phone ext"])].compactMap { $0 }.joined(separator: ";ext=")),
                           address: address(["street", "city", "state/province", "postal code", "country"].map { f[$0] ?? "" }), form: form(f["email"]))
        })
    }

    private static let most = 50

    /// The same party in several roles is one contact, and one with nothing public is none.
    private static func merged(_ all: [Contact]) -> [Contact] {
        var out: [Contact] = []
        for var c in all where !c.roles.isEmpty {
            if c.organization == c.name { c.organization = nil }
            let roles = c.roles
            c.roles = []
            guard c != Contact() else { continue }
            if let i = out.firstIndex(where: { var o = $0; o.roles = []; return o == c }) { out[i].roles += roles } else { c.roles = roles; out.append(c) }
        }
        for i in out.indices { out[i].roles = Role.allCases.filter(out[i].roles.contains) }
        func place(_ c: Contact) -> Int { c.roles.first.flatMap(Role.allCases.firstIndex) ?? 0 }
        return out.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    // MARK: Values

    private static let redactions = ["redacted", "data protected", "not disclosed", "masking enabled", "gdpr masked", "non-public data"]

    private static func shown(_ text: String?) -> String? {
        guard let text = text?.tidy, !text.isEmpty else { return nil }
        let plain = text.lowercased()
        return redactions.contains(where: plain.contains) ? nil : text
    }

    private static func email(_ text: String?) -> String? {
        shown(text).flatMap { $0.contains("@") && !$0.contains(" ") && !$0.contains("://") ? $0 : nil }
    }

    private static func phone(_ text: String?) -> String? {
        guard let text = shown(text) else { return nil }
        let number = (text.lowercased().hasPrefix("tel:") ? String(text.dropFirst(4)) : text).replacingOccurrences(of: ";ext=", with: " ext. ")
        return number.contains(where: \.isNumber) ? number : nil
    }

    private static func address(_ parts: [String]) -> String? {
        let kept = parts.prefix(20).compactMap { shown($0) }
        return kept.isEmpty ? nil : kept.joined(separator: ", ")
    }

    private static func form(_ text: String?) -> String? {
        // Longer than a line of text may be, and useless when cut.
        guard let text = text?.trimmingCharacters(in: .whitespaces), text.utf8.count <= 500, let url = URL(string: text),
              url.scheme?.lowercased() == "https", url.host() != nil else { return nil }
        return text.printable(500, lines: 1)
    }
}
