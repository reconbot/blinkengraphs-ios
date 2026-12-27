import Foundation

/// What a person calls the company behind a public address, from the AS number its network
/// announces it under (ADR 0043).
public enum InternetProvider {
    /// The brand on the bill, where the registry has another name: AS701 is registered to
    /// "Verizon Business", AS20115 to "Charter Communications". Nil for a network not listed here.
    public static func known(_ asn: String) -> String? { number(asn).flatMap { brands[$0] } }

    /// The registered name of an AS number, from its registry's RDAP answer (RFC 9083 section 5.5),
    /// without the company form. Nil where the registry names no organization.
    public static func name(rdap data: Data) -> String? {
        guard let json = try? JSONDecoder().decode(RDAP.self, from: data), json.objectClassName == "autnum" else { return nil }
        // RIPE lists the record's maintainer as a registrant too.
        return json.entities?.first { $0.roles?.contains("registrant") == true && $0.kind == "org" && $0.name != nil }?.name.map { plain($0.tidy).printable(40) }
    }

    static func plain(_ name: String) -> String {
        var words = name.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        while words.count > 1, let last = words.last, forms.contains(last.lowercased().filter { $0 != "." }) { words.removeLast() }
        return words.joined(separator: " ")
    }

    private static let forms: Set<String> = [
        "llc", "inc", "incorporated", "ltd", "limited", "ltda", "ltee", "corp", "corporation", "co", "company", "plc", "gmbh", "ag", "kg", "ohg", "&",
        "sa", "sas", "sau", "spa", "srl", "bv", "nv", "ab", "as", "asa", "oy", "oyj", "pty", "pte",
    ]

    static func number(_ asn: String) -> Int? { Int(asn.uppercased().hasPrefix("AS") ? String(asn.dropFirst(2)) : asn) }

    /// Each number was looked up in its registry in December 2026.
    private static let brands: [Int: String] = {
        let list: [(String, [Int])] = [
            ("Verizon", [701, 6167, 22394]),
            ("AT&T", [7018, 20057]),
            ("Xfinity", [7922, 7015, 7016, 7725, 20214, 22909, 33287, 33491, 33650, 33651, 33652, 33657, 33659, 33660, 33662, 33667, 33668]),
            ("Spectrum", [20115, 7843, 10796, 11351, 11426, 11427, 12271, 20001, 33363]),
            ("Optimum", [6128, 19108]),
            ("Cox", [22773]),
            ("T-Mobile", [21928, 6614]),
            ("Frontier", [5650, 7011]),
            ("CenturyLink", [209, 22561]),
            ("Kinetic", [7029]),
            ("GFiber", [16591]),
            ("Starlink", [14593]),
            ("Astound", [6079]),
            ("WOW!", [12083]),
            ("Mediacom", [30036]),
            ("Metronet", [30600]),
            ("Sonic", [46375]),
            ("Sparklight", [11492]),
            ("Ziply Fiber", [20055]),
            ("TDS", [4181]),
            ("Hughesnet", [6621]),
            ("Viasat", [7155]),
            ("Bell", [577]),
            ("Rogers", [812, 6327]),
            ("Telus", [852]),
            ("Vidéotron", [5769]),
            ("BT", [2856]),
            ("Sky", [5607]),
            ("Virgin Media", [5089]),
            ("TalkTalk", [13285]),
            ("EE", [12576]),
            ("Three", [206067]),
            ("O2", [35228, 6805]),
            ("Vodafone", [5378, 3209]),
            ("Telekom", [3320]),
            ("Orange", [3215]),
            ("Free", [12322]),
            ("SFR", [15557]),
            ("Bouygues Telecom", [5410]),
            ("Movistar", [3352]),
            ("KPN", [1136]),
            ("Ziggo", [33915]),
            ("TIM", [3269]),
            ("Fastweb", [12874]),
            ("Swisscom", [3303]),
            ("Telstra", [1221]),
            ("Optus", [4804]),
            ("TPG", [7545]),
            ("Aussie Broadband", [4764]),
            ("Spark", [4771]),
            ("OCN", [4713]),
            ("KDDI", [2516]),
            ("SoftBank", [17676]),
            ("Jio", [55836]),
            ("Airtel", [24560, 45609]),
            ("Telmex", [8151]),
            ("Claro", [28573]),
            ("Vivo", [27699]),
        ]
        return Dictionary(uniqueKeysWithValues: list.flatMap { name, numbers in numbers.map { ($0, name) } })
    }()
}

/// IANA's list of the registry for each range of AS numbers (RFC 9224 section 5.3).
public struct RDAPNumbers: Sendable {
    private let ranges: [(range: ClosedRange<Int>, url: URL)]

    public init?(_ data: Data) {
        guard let services = RDAPServers.services(data) else { return nil }
        ranges = services.flatMap { names, url in
            names.compactMap { name in
                let ends = name.split(separator: "-").compactMap { Int($0) }
                guard let first = ends.first, let last = ends.last, first <= last else { return nil }
                return (first...last, url)
            }
        }
    }

    public func url(for asn: String) -> URL? {
        guard let n = InternetProvider.number(asn) else { return nil }
        return ranges.first { $0.range.contains(n) }?.url.appendingPathComponent("autnum").appendingPathComponent(String(n))
    }
}
