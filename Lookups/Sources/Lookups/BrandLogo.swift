import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// An SVG checked against the profile inboxes accept, SVG Tiny Portable/Secure
/// (https://datatracker.ietf.org/doc/draft-svg-tiny-ps-abrotman/ section 2).
public struct BrandLogo: Equatable, Sendable {
    public enum Problem: Equatable, Sendable {
        case notSVG
        /// The root must say `baseProfile="tiny-ps"` and `version="1.2"`.
        case profile
        case noTitle
        /// Elements the profile rules out: pictures, scripts, animation, links.
        case forbidden([String])
        /// Over the 32 KB the profile advises, which isn't a rule.
        case large(Int)

        var isFatal: Bool { if case .large = self { false } else { true } }
    }

    static let advisedSize = 32_768

    /// Uncompressed.
    public let size: Int
    public let problems: [Problem]
    /// The picture, uncompressed; nil when the file isn't an SVG. Anyone can publish one, so draw it only where nothing in it can run or load.
    public let svg: Data?

    init(_ svg: Data) {
        size = svg.count
        let reader = Reader()
        let parser = XMLParser(data: svg)
        parser.delegate = reader
        // Linux parses a file that stops halfway without complaint.
        guard parser.parse(), reader.root == "svg", reader.path.isEmpty else {
            (problems, self.svg) = ([.notSVG], nil)
            return
        }
        var found: [Problem] = []
        if reader.attributes["baseProfile"] != "tiny-ps" || reader.attributes["version"] != "1.2" { found.append(.profile) }
        if reader.title.allSatisfy(\.isWhitespace) { found.append(.noTitle) }
        if !reader.forbidden.isEmpty { found.append(.forbidden(reader.forbidden.sorted())) }
        if svg.count > Self.advisedSize { found.append(.large(svg.count)) }
        (problems, self.svg) = (found, svg)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        // Section 2.3, by the elements each ruled-out chapter of SVG Tiny 1.2 defines.
        static let banned: Set<String> = [
            "image", "switch", "audio", "video", "animation", "a", "script", "handler", "listener", "foreignObject",
            "animate", "set", "animateMotion", "animateColor", "animateTransform", "mpath", "discard", "prefetch",
        ]
        var root: String?
        var attributes: [String: String] = [:]
        var title = ""
        var forbidden: Set<String> = []
        var path: [String] = []

        func parser(_: XMLParser, didStartElement element: String, namespaceURI _: String?, qualifiedName _: String?, attributes: [String: String]) {
            let name = element.split(separator: ":").last.map(String.init) ?? element
            if root == nil { (root, self.attributes) = (name, attributes) }
            if Self.banned.contains(name) { forbidden.insert(name) }
            path.append(name)
        }

        func parser(_: XMLParser, didEndElement _: String, namespaceURI _: String?, qualifiedName _: String?) { _ = path.popLast() }

        func parser(_: XMLParser, foundCharacters text: String) { if path == ["svg", "title"] { title += text } }
    }
}
