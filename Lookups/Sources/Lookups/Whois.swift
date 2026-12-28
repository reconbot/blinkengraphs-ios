import Foundation

/// Registration details from whois (RFC 3912), for the registries without RDAP. The standard says nothing of what a
/// reply looks like, so this reads the layouts the registries of such TLDs were seen to use (ADR 0038).
public enum Whois {
    /// IANA's own server, which names the one for a TLD.
    public static let root = "whois.iana.org"
    public static let port: UInt16 = 43
    /// More than any reply seen.
    public static let mostBytes = 1 << 16

    public enum Server: Equatable, Sendable { case at(String), none, unanswered }

    /// The server IANA's reply for a TLD names.
    public static func server(_ reply: String) -> Server {
        var known = false
        for line in lines(reply) {
            guard case .pair(let key, let value) = line.content else { continue }
            if key == "whois", let host = host(value) { return .at(host) }
            if key == "domain" { known = true }
        }
        return known ? .none : .unanswered
    }

    /// What to send, or nil for a name that isn't one: a line break would start another question.
    public static func query(_ name: String, at server: String) -> [UInt8]? {
        guard !name.isEmpty, name.utf8.count <= 253, name.utf8.allSatisfy(isHostByte) else { return nil }
        let text = switch server {
        // Without it, only the status.
        case "whois.denic.de": "-T dn \(name)"
        // Else in Japanese.
        case "whois.jprs.jp": "\(name)/e"
        default: name
        }
        return Array((text + "\r\n").utf8)
    }

    public static func read(_ reply: String, for domain: String) -> RegistrationReading {
        var reader = Reader(domain: hostName(domain))
        let lines = lines(reply)
        for line in lines { reader.take(line) }
        if !reader.status.isDisjoint(with: ["available", "free", "no object found"]) { return .missing }
        if var found = reader.registration {
            found.contacts = Contact.read(whois: reply)
            return .found(found)
        }
        let plain = reply.lowercased()
        return absent.contains(where: plain.contains) ? .missing : .withheld
    }

    private static let absent = ["not found", "no match", "no entries", "no data", "no object", "no record", "no such domain", "nothing found",
                                 "does not exist", "not registered", "not been registered", "no found", "not known", "no information available"]

    // MARK: Lines

    fileprivate struct Line {
        enum Content { case blank, pair(key: String, value: String), text(String) }
        let content: Content
        let isIndented: Bool
    }

    private static func lines(_ reply: String) -> [Line] {
        // Swift takes "\r\n" for one Character, so split by scalar.
        reply.unicodeScalars.split(omittingEmptySubsequences: false) { $0 == "\n" }.compactMap { scalars in
            let raw = String(String.UnicodeScalarView(scalars.filter { $0 != "\r" }))
            guard let first = raw.first else { return Line(content: .blank, isIndented: false) }
            let text = raw.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "*")))
            if text.isEmpty { return Line(content: .blank, isIndented: false) }
            if text.hasPrefix("%") || text.hasPrefix("#") { return nil }
            return Line(content: content(text), isIndented: first == " " || first == "\t")
        }
    }

    private static func content(_ text: String) -> Line.Content {
        // `[Name Server]   ns1.example`, or with `p. ` before it, as Japan's does.
        let bare = text.dropFirst(text.dropFirst().hasPrefix(". [") ? 3 : 0)
        if bare.first == "[", let end = bare.firstIndex(of: "]") {
            return .pair(key: key(bare[bare.index(after: bare.startIndex)..<end]), value: bare[bare.index(after: end)...].trimmingCharacters(in: .whitespaces))
        }
        // A web address has a colon too.
        guard let colon = text.firstIndex(of: ":"), !text[colon...].hasPrefix("://") else { return .text(text) }
        return .pair(key: key(text[..<colon]), value: text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    /// `Registry-Expiry  Date....` as `registry expiry date`.
    private static func key(_ text: Substring) -> String {
        text.lowercased().split { $0.isWhitespace || $0 == "-" || $0 == "." }.joined(separator: " ")
    }

    // MARK: Values

    fileprivate static func host(_ text: String) -> String? {
        guard let word = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let name = hostName(String(word))
        // Uzbekistan fills empty places with `not.defined.`
        guard name.contains("."), name.utf8.count <= 253, name.utf8.allSatisfy(isHostByte), name != "not.defined",
              name.split(separator: ".").last?.allSatisfy(\.isNumber) == false else { return nil }
        return name
    }

    private static func isHostByte(_ b: UInt8) -> Bool {
        switch b {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
        default: b == UInt8(ascii: "-") || b == UInt8(ascii: ".") || b == UInt8(ascii: "_")
        }
    }

    /// The day in `2027-02-23`, `20270223`, `2027. 02. 23.`, `23/02/2027`, `23-Feb-2027`, `2027-Feb-23`,
    /// `Tue Feb 23 2027` or `23rd February 2027`. Where only numbers say it, the day comes before the month.
    static func date(_ text: String) -> Date? {
        var numbers: [Substring] = [], month: Int?
        var rest = text.prefix(60)[...]
        while let c = rest.first, numbers.count < 3 {
            let isDigit = c.isASCII && c.isNumber
            let word = rest.prefix { $0.isASCII && (isDigit ? $0.isNumber : $0.isLetter) }
            guard !word.isEmpty else { rest = rest.dropFirst(); continue }
            rest = rest.dropFirst(word.count)
            if isDigit {
                numbers.append(word)
                if numbers.count == 1, word.count == 8 { break }
            } else if month == nil, let m = months.firstIndex(of: word.prefix(3).lowercased()) {
                month = m + 1
            }
        }
        guard let first = numbers.first else { return nil }
        let day: (y: Substring, m: Int?, d: Substring)
        if first.count == 8 {
            day = (first.prefix(4), Int(first.dropFirst(4).prefix(2)), first.suffix(2))
        } else if let month, numbers.count >= 2 {
            day = first.count == 4 ? (first, month, numbers[1]) : (numbers[1], month, first)
        } else if numbers.count == 3 {
            day = first.count == 4 ? (first, Int(numbers[1]), numbers[2]) : (numbers[2], Int(numbers[1]), first)
        } else {
            return nil
        }
        guard day.y.count == 4, let m = day.m, day.d.count <= 2 else { return nil }
        return Registration.date("\(day.y)-\(m < 10 ? "0" : "")\(m)-\(day.d.count < 2 ? "0" : "")\(day.d)")
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
}

/// Takes a reply a line at a time. Many registries set the parts of a reply under headings, where the same word means
/// something else: a contact has a `created` and a `status` of its own.
private struct Reader {
    let domain: String
    var registrar: String?, registered: Date?, expires: Date?
    var servers: [String] = [], states: [String] = []
    private var heading = "", hasLines = false
    /// The registrar is a handle, such as `MARK-0292`, and its name may follow.
    private var isHandle = false
    private var hasDomain = false

    init(domain: String) { self.domain = domain }

    var status: Set<String> { Set(states) }

    var registration: Registration? {
        guard registrar != nil || registered != nil || expires != nil || !servers.isEmpty || !states.isEmpty else { return nil }
        var seen = Set<String>()
        return Registration(registrar: registrar?.tidy, registered: registered, expires: expires, nameServers: Array(Set(servers)).sorted().prefix(mostServers).map { $0.printable(255) },
                            // Belgium's way to say that it is registered.
                            status: states.filter { $0 != "not available" && seen.insert($0).inserted }.prefix(20).map(\.tidy), isWhois: true)
    }

    mutating func take(_ line: Whois.Line) {
        switch line.content {
        case .blank:
            // Some leave a line empty below the heading itself.
            if hasLines { heading = ""; hasLines = false }
        case .pair(let key, value: ""): begin(key)
        case .pair(let key, let value):
            if key.hasPrefix("domain") { hasDomain = true }
            // A block that starts with one of these is about that party. Further down they are only fields of the domain.
            if hasDomain, !hasLines, heading.isEmpty {
                if ["person", "role", "contact", "organization"].contains(key) { heading = "contact" }
                if key == "registrar" { heading = key; isHandle = registrar == nil }
            }
            // A contact's own, wherever they stand.
            if ["nic hdl", "nic hdl br", "organization loc"].contains(key), heading.isEmpty { heading = "contact" }
            hasLines = true
            pair(key, value)
        // A rule drawn below a heading.
        case .text(let text) where !text.contains { $0.isLetter || $0.isNumber }: break
        case .text(let text):
            let words = text.lowercased().split(whereSeparator: \.isWhitespace)
            if !line.isIndented, words.count <= 5, !(listsServers && Whois.host(text) != nil), !text.contains(where: \.isNumber) { return begin(words.joined(separator: " ")) }
            hasLines = true
            sentence(text.lowercased())
            if listsServers, words.count == 1 || words.dropFirst().first?.first.map({ "(0123456789".contains($0) }) == true { add(server: text) }
            if heading == "registrar", registrar == nil { registrar = Self.name(text) }
            if heading == "domain status" { add(status: text) }
        }
    }

    private mutating func begin(_ heading: String) {
        self.heading = heading
        hasLines = false
    }

    private var listsServers: Bool { ["name server", "nameserver", "nserver", "domain server", "dns server"].contains(where: heading.contains) }
    /// Beneath the heading of a person or a company, not of the domain.
    private var isOfParty: Bool { ["registrant", "contact", "holder", "owner", "admin", "tech", "registrar"].contains(where: heading.contains) }

    private mutating func pair(_ key: String, _ value: String) {
        switch key {
        case "registrar", "registrar name", "sponsoring registrar", "current registrar", "current registar", "authorized agency", "registration service provider":
            registrar = registrar ?? Self.name(value)
        case "name", "organization", "organization name":
            if heading == "registrar" {
                registrar = isHandle ? Self.name(value) ?? registrar : registrar ?? Self.name(value)
                isHandle = false
            } else if listsServers { add(server: value) }
        case "creation date", "created on", "registered on", "registered date", "created date", "registration date", "registration time", "record created",
             "domain record activated", "domain created", "domain name commencement date", "assigned":
            registered = registered ?? Whois.date(value)
        case "created", "registered":
            if !isOfParty { registered = registered ?? Whois.date(value) }
        case "registry expiry date", "registrar registration expiration date", "expiry date", "expiration date", "expire date", "expires on",
             "expiration time", "paid till", "valid until", "validity", "domain expires":
            expires = expires ?? Whois.date(value)
        case "expires", "expire":
            if !isOfParty { expires = expires ?? Whois.date(value) }
        case "name server", "name servers", "nameserver", "nserver": add(server: value)
        case "dns", "hostname", "host name":
            // Denmark's `DNS` is the domain itself.
            if listsServers || key == "dns", Whois.host(value) != domain { add(server: value) }
        case "domain status", "registration status", "domain state", "lock status": add(status: value)
        case "status", "state":
            if !isOfParty { add(status: value) }
        default:
            // The time after the date holds a colon.
            sentence(key)
        }
    }

    /// `Registered on 30th April 2003 at 00:00`, as Guernsey has it, or Taiwan's `Record expires on 2027-02-23`.
    private mutating func sentence(_ text: String) {
        func rest(_ start: String) -> String? { text.hasPrefix(start) ? String(text.dropFirst(start.count)) : nil }
        if let day = rest("registered on ") ?? rest("record created on ") { registered = registered ?? Whois.date(day) }
        if let day = rest("record expires on ") { expires = expires ?? Whois.date(day) }
    }

    private mutating func add(server: String) {
        if let host = Whois.host(server) { servers.append(host) }
    }

    /// `clientHold https://icann.org/epp#clientHold` as RDAP words it, `client hold`.
    private mutating func add(status: String) {
        let text = status.range(of: "http").map { status[..<$0.lowerBound] } ?? status[...]
        for part in text.split(separator: ",") {
            var words = "", wasLower = false
            for c in part {
                if c.isUppercase, wasLower { words += " " }
                wasLower = c.isLowercase
                words += c == "_" ? " " : c.lowercased()
            }
            words = words.trimmingCharacters(in: .whitespaces)
            if words.contains(where: \.isLetter) { states.append(words) }
        }
    }

    /// Without the web address some put after it in brackets.
    private static func name(_ text: String) -> String? {
        let cut = text.range(of: "http").map { text[..<$0.lowerBound] } ?? text[...]
        let name = cut.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "(")))
        return name.isEmpty ? nil : name
    }
}
