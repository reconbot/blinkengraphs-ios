import Foundation

/// One term of an SPF record, held to the grammar of RFC 7208 section 12.
enum SPFTerm: Equatable {
    case all(SPF.Rest)
    case include(String)
    /// These three stand for the record's own domain where they name none.
    case a(String?, Lengths)
    case mx(String?, Lengths)
    case ptr(String?)
    /// An address, or a block of them.
    case ip(String)
    case exists(String)
    case redirect(String)
    case explanation
    /// Allowed, and ignored (section 6).
    case unknownModifier

    /// How much of each kind of address has to match; nil for all of it.
    struct Lengths: Equatable { var four: String?; var six: String? }

    private static let signs: [Character: SPF.Rest] = ["+": .pass, "-": .fail, "~": .softFail, "?": .neutral]

    /// What a sender that matches the term gets; a term without a sign lets it pass (section 4.6.2).
    static func sign(of term: String) -> SPF.Rest { term.first.flatMap { signs[$0] } ?? .pass }

    /// Nil for a term that breaks the grammar, which voids the whole record (section 4.6).
    init?(_ term: Substring) {
        var name = term.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
        // A qualifier can't lead a modifier, so an `=` after the name decides which it is.
        if name.first?.isLetter == true, term.dropFirst(name.count).first == "=" {
            let value = term.dropFirst(name.count + 1)
            switch name.lowercased() {
            case "redirect":
                guard Self.isDomain(value) else { return nil }
                self = .redirect(hostName(String(value)))
            case "exp":
                guard Self.isDomain(value) else { return nil }
                self = .explanation
            default:
                guard Self.macroString(value) != nil else { return nil }
                self = .unknownModifier
            }
            return
        }
        let sign = term.first.flatMap { Self.signs[$0] }
        let body = sign == nil ? term : term.dropFirst()
        name = body.prefix { $0 != ":" && $0 != "/" }
        let rest = body.dropFirst(name.count)
        /// What follows the colon, where there is one.
        let argument = rest.first == ":" ? rest.dropFirst() : nil

        switch name.lowercased() {
        case "all":
            guard rest.isEmpty else { return nil }
            self = .all(sign ?? .pass)
        case "include", "exists":
            guard let argument, Self.isDomain(argument) else { return nil }
            let host = hostName(String(argument))
            self = name.lowercased() == "include" ? .include(host) : .exists(host)
        case "ptr":
            guard rest.isEmpty || argument.map(Self.isDomain) == true else { return nil }
            self = .ptr(argument.map { hostName(String($0)) })
        case "a", "mx":
            guard let (bare, lengths) = Self.cutDualCIDR(rest) else { return nil }
            var host: String?
            if !bare.isEmpty {
                guard bare.first == ":", Self.isDomain(bare.dropFirst()) else { return nil }
                host = hostName(String(bare.dropFirst()))
            }
            self = name.lowercased() == "a" ? .a(host, lengths) : .mx(host, lengths)
        case "ip4":
            guard let argument, Self.isNetwork(argument, most: 32, Self.isIPv4) else { return nil }
            self = .ip(String(argument))
        case "ip6":
            guard let argument, Self.isNetwork(argument, most: 128, Self.isIPv6) else { return nil }
            self = .ip(String(argument))
        default: return nil
        }
    }

    // MARK: Domains and macros

    /// domain-spec: a macro-string that ends in a macro, or in a dot and a top label.
    static func isDomain(_ s: Substring) -> Bool {
        guard let end = macroString(s), !s.isEmpty else { return false }
        if end { return true }
        let s = s.last == "." ? s.dropLast() : s
        guard let dot = s.lastIndex(of: ".") else { return false }
        let top = s[s.index(after: dot)...]
        // An all-digit label would make it an IP address.
        return !top.isEmpty && top.first != "-" && top.last != "-"
            && top.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } && !top.allSatisfy(\.isNumber)
    }

    /// Nil when `s` isn't a macro-string; otherwise whether a macro ends it.
    private static func macroString(_ s: Substring) -> Bool? {
        var rest = s, endsInMacro = false
        while let c = rest.first {
            rest = rest.dropFirst()
            guard c == "%" else {
                guard let byte = c.asciiValue, (0x21...0x7E).contains(byte) else { return nil }
                endsInMacro = false
                continue
            }
            endsInMacro = true
            switch rest.first {
            case "%", "_", "-": rest = rest.dropFirst()
            case "{":
                guard let close = rest.firstIndex(of: "}"), isMacro(rest[..<close].dropFirst()) else { return nil }
                rest = rest[rest.index(after: close)...]
            default: return nil
            }
        }
        return endsInMacro
    }

    /// `c`, `r` and `t` belong to explanations alone (section 7.2).
    private static func isMacro(_ s: Substring) -> Bool {
        guard let letter = s.first?.lowercased(), "slodiphv".contains(letter) else { return false }
        let digits = s.dropFirst().prefix { $0.isASCII && $0.isNumber }
        // "The DIGIT transformer [...] MUST be nonzero" (section 7.1).
        guard digits.isEmpty || digits.contains(where: { $0 != "0" }) else { return false }
        var after = s.dropFirst(1 + digits.count)
        if after.first?.lowercased() == "r" { after = after.dropFirst() }
        return after.allSatisfy { ".-+,/_=".contains($0) }
    }

    // MARK: Networks

    private static func length(_ s: Substring, most: Int) -> Bool {
        guard !s.isEmpty, s.count <= 3, s.allSatisfy({ $0.isASCII && $0.isNumber }), s == "0" || s.first != "0", let n = Int(s) else { return false }
        return n <= most
    }

    /// `/24`, `//64` and `/24//64` taken off the end; nil when one is out of range. Any other slash
    /// belongs to the domain, whose grammar allows it.
    private static func cutDualCIDR(_ s: Substring) -> (left: Substring, lengths: Lengths)? {
        func cut(_ s: Substring, _ mark: String) -> (left: Substring, length: Substring)? {
            let digits = s.reversed().prefix { $0.isASCII && $0.isNumber }.count
            let left = s.dropLast(digits)
            return digits > 0 && left.hasSuffix(mark) ? (left.dropLast(mark.count), s.suffix(digits)) : nil
        }
        var left = s, lengths = Lengths()
        if let six = cut(left, "//") {
            guard length(six.length, most: 128) else { return nil }
            left = six.left
            lengths.six = String(six.length)
        }
        if let four = cut(left, "/") {
            guard length(four.length, most: 32) else { return nil }
            left = four.left
            lengths.four = String(four.length)
        }
        return (left, lengths)
    }

    private static func isNetwork(_ s: Substring, most: Int, _ isAddress: (Substring) -> Bool) -> Bool {
        guard let slash = s.firstIndex(of: "/") else { return isAddress(s) }
        return isAddress(s[..<slash]) && length(s[s.index(after: slash)...], most: most)
    }

    private static func isIPv4(_ s: Substring) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { length($0, most: 255) }
    }

    private static func isIPv6(_ s: Substring) -> Bool {
        var address = in6_addr()
        return s.contains(":") && !s.contains("%") && inet_pton(AF_INET6, String(s), &address) == 1
    }
}
