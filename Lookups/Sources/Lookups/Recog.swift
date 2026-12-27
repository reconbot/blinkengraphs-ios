import Foundation

/// Rapid7's Recog: patterns that name the software behind what a service says about itself.
/// `scripts/recog.py` makes `recog.json` from it (ADR 0041).
public struct Recog: Sendable {
    /// Which of the things a service says is being read. The names are `recog.json`'s.
    public enum Family: String, CaseIterable, Sendable {
        case ssh, ftp, smtp, imap, pop, mysql, http, title, realm, rtsp, telnet
    }

    public struct Match: Equatable, Sendable {
        /// Where the matching pattern is in its family.
        let index: Int
        /// By Recog's own names, such as `service.product`.
        let values: [String: String]

        /// The program and its version: "OpenSSH 9.6p1".
        public var software: String? {
            guard let product = values["service.product"] else { return nil }
            let words = product.lowercased().split(separator: " ")
            // "HTTPD" alone names nothing, where "OpenSSH" does without "OpenBSD" before it.
            let vendor = words.allSatisfy { Self.generic.contains(String($0)) } ? values["service.vendor"] : nil
            return [vendor, product, values["service.version"]].compactMap { $0 }.joined(separator: " ")
        }

        /// The device it runs on: "Synology", "Ubiquiti UniFi Cloud Key".
        public var device: String? { Self.name(values["hw.vendor"], values["hw.product"]) }

        /// "Ubuntu Linux 24.04".
        public var system: String? {
            guard values["os.product"] != nil else { return nil }
            let vendor = values["os.vendor"].flatMap { ["Microsoft", "Apple"].contains($0) ? nil : $0 }
            return [Self.name(vendor, values["os.product"]), values["os.version"]].compactMap { $0 }.joined(separator: " ")
        }

        private static func name(_ vendor: String?, _ product: String?) -> String? {
            guard let vendor else { return product }
            guard let product else { return vendor }
            return product.lowercased().hasPrefix(vendor.lowercased()) ? product : "\(vendor) \(product)"
        }

        private static let generic: Set<String> = [
            "httpd", "http", "ftp", "ftpd", "ssh", "smtp", "esmtp", "server", "web", "webserver", "mail", "service", "services", "daemon", "proxy",
            "gateway", "virtual", "environment", "collaboration", "media", "management", "agent", "access", "manager", "streaming", "engine",
            "messaging", "internet", "email", "e-mail", "security", "embedded", "secure", "print",
        ]
    }

    /// Its copyright notice, which has to ship with the patterns.
    public static let license = Bundle.module.url(forResource: "recog-license", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    private struct Entry: Decodable, Sendable {
        let pattern: String
        var ignoreCase: Bool?
        var multiline: Bool?
        var values: [String: String]?
        var groups: [String: Int]?
    }

    private struct Fingerprint: @unchecked Sendable {
        // Immutable, and documented as safe to use from several threads.
        let regex: NSRegularExpression
        let entry: Entry
        let index: Int
    }

    private let families: [String: [Fingerprint]]

    /// Read and compiled once, on first use: some 1,700 patterns, so not on the main thread.
    public static let shared = Recog()

    private init() {
        let data = Bundle.module.url(forResource: "recog", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data()
        let entries = (try? JSONDecoder().decode([String: [Entry]].self, from: data)) ?? [:]
        families = entries.mapValues { list in
            list.enumerated().compactMap { i, e in
                // As Ruby reads them, which is what Recog is written for: ^ and $ stop at every line.
                var options: NSRegularExpression.Options = [.anchorsMatchLines]
                if e.ignoreCase == true { options.insert(.caseInsensitive) }
                if e.multiline == true { options.insert(.dotMatchesLineSeparators) }
                return (try? NSRegularExpression(pattern: e.pattern, options: options)).map { Fingerprint(regex: $0, entry: e, index: i) }
            }
        }
    }

    /// The text is a stranger's, and some patterns backtrack for hours on the wrong one.
    private static let limit = Duration.seconds(1), patternLimit = Duration.milliseconds(50)

    /// `firstMatch`, given up at `end`.
    private static func first(_ regex: NSRegularExpression, in text: String, before end: ContinuousClock.Instant) -> NSTextCheckingResult? {
        var found: NSTextCheckingResult?
        regex.enumerateMatches(in: text, options: .reportProgress, range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if let match { found = match }
            if match != nil || .now > end { stop.pointee = true }
        }
        return found
    }

    /// The first pattern that fits, as Recog orders them. One that fits and says nothing is a match
    /// too: Recog lists text such as "Login" so that nothing later claims it.
    public func match(_ family: Family, _ text: String) -> Match? {
        // Counted in scalars: one Character can be a megabyte of accents.
        let text = String(text.unicodeScalars.prefix(1024))
        let end = ContinuousClock.now + Self.limit
        for f in families[family.rawValue] ?? [] {
            guard let m = Self.first(f.regex, in: text, before: min(end, .now + Self.patternLimit)) else {
                if .now > end { return nil }
                continue
            }
            var values = f.entry.values ?? [:]
            for (name, group) in f.entry.groups ?? [:] where group < m.numberOfRanges {
                if let r = Range(m.range(at: group), in: text), !r.isEmpty { values[name] = String(text[r]).printable(100) }
            }
            // A value such as "{hw.model} Firmware" is made of the others; without them it says nothing. Only
            // Recog's own are filled in: what the service sent may hold braces too.
            for (name, template) in f.entry.values ?? [:] where template.contains("{") && values[name] == template {
                let whole = values.reduce(template) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
                values[name] = whole.contains("{") ? nil : whole
            }
            return Match(index: f.index, values: values)
        }
        return nil
    }
}
