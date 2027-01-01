#if DEBUG
import BlinkengraphsCore
import Foundation
import Lookups

/// Screenshots only: what a stranger could write to break the screen or mislead the person reading it (ADR 0047).
/// Every text goes through the reader that a real reply goes through, so the picture shows what the app would show.
enum Hostile {
    /// The longest name DNS allows: labels of 63, 255 bytes in all.
    static let host = [63, 63, 63, 49].map { String(repeating: "w", count: $0) }.joined(separator: ".") + ".example.com"

    static let texts = [
        "\u{202E}moc.elpmaxe yb deniaged\u{202C} \u{2067}and back\u{2069}",
        "Z" + String(repeating: "\u{301}\u{323}", count: 300) + "algo",
        String(repeating: "W", count: 10_000),
        String(repeating: "\n", count: 3000) + "below 3,000 lines",
        String(repeating: " \t", count: 2000) + "after 4,000 spaces",
        String(repeating: "\u{1242B}\u{FDFD}", count: 40),
        String(repeating: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}", count: 200),
        String(repeating: "\u{0E01}\u{0E47}\u{0E47}\u{0E47}\u{0E47}\u{0E47}", count: 60),
        "**bold** [link](https://example.com) %@ %n \\(name) <b>tag</b>\u{0}\u{7}\u{1B}[31m",
    ]

    /// As the resolver hands over a router's name.
    static func hopName(_ i: Int) -> String? {
        let text = String(texts[i % texts.count].prefix { $0 != "\u{202E}" }.unicodeScalars.prefix(120).map(Character.init))
        return HopName.shown(text) ?? HopName.shown(host)
    }

    static let provider = InternetProvider.name(rdap: json([
        "objectClassName": "autnum",
        "entities": [["roles": ["registrant"], "vcardArray": card(texts[1] + " " + texts[5] + texts[2])]],
    ]))

    /// A network's name is any 32 bytes.
    static let network = String(decoding: (texts[0] + texts[1]).utf8.prefix(32), as: UTF8.self)

    static func card(_ name: String) -> [Any] { ["vcard", [["fn", [String: String](), "text", name], ["kind", [String: String](), "text", "org"]]] }

    static func json(_ object: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: object)) ?? Data() }
}
#endif
