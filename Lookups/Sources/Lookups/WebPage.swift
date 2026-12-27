/// What a page's markup gives away about how it was made. Read from its tags, not searched as text:
/// a page that only writes about a framework would match otherwise.
struct WebPage {
    struct Link: Equatable {
        let url: String
        /// Loaded by `<script type="module">`.
        var module = false
    }

    /// Scripts and stylesheets the page loads.
    private(set) var links: [Link] = []
    /// Pictures and frames it shows, and addresses its inline scripts name, which is how most services are loaded.
    private(set) var mentions: [String] = []
    /// Of each `<meta name>`, the name in lower case.
    private(set) var metas: [(name: String, content: String)] = []
    /// The first value of each attribute, over all tags.
    private(set) var attributes: [String: String] = [:]
    private(set) var ids: Set<String> = []
    private(set) var classes: Set<String> = []
    /// Names of form fields.
    private(set) var fields: Set<String> = []
    /// The first of each inline script. A framework's own comes with its name at the start; further
    /// in, one may carry the page's text.
    private(set) var scripts: [String] = []
    private(set) var styles: [String] = []
    private(set) var comments: [String] = []
    /// An inline script or style that names its source map.
    private(set) var hasSourceMap = false

    private static let excerpt = 256
    /// A longer address is no file's, and is passed over.
    private static let longest = 2048

    /// One pass, so its time grows only with the page's length: the text is a stranger's.
    init(_ html: some Sequence<UInt8>) {
        var scan = Scanner(bytes: Array(html))
        while scan.skip(past: UInt8(ascii: "<")) {
            if scan.takes("!--") {
                comments.append(Self.trimmed(scan.text(until: "-->")))
            } else if let name = scan.tagName() {
                let tag = scan.attributes()
                add(name, tag)
                guard name == "script" || name == "style" else { continue }
                let body = scan.raw(until: name)
                // Data is the page's text again.
                if name == "script", let type = tag["type"], type.contains("json") { continue }
                let start = Self.trimmed(body.prefix(Self.excerpt))
                if start.isEmpty { continue }
                if name == "script" {
                    scripts.append(start)
                    // A framework's state is the page's text again.
                    if !["self.__next_f", "window.__"].contains(where: start.hasPrefix) { mentions += Self.addresses(body) }
                } else {
                    styles.append(start)
                }
                if String(decoding: body.suffix(Self.excerpt), as: UTF8.self).contains("# sourceMappingURL=") { hasSourceMap = true }
            }
        }
    }

    private mutating func add(_ tag: String, _ found: [String: String]) {
        for (name, value) in found where attributes[name] == nil { attributes[name] = value }
        if let id = found["id"] { ids.insert(id) }
        if let list = found["class"] { classes.formUnion(list.split(whereSeparator: \.isWhitespace).map(String.init)) }
        switch tag {
        case "meta":
            if let name = found["name"], let content = found["content"] { metas.append((name.lowercased(), content)) }
        case "input":
            if let name = found["name"] { fields.insert(name) }
        case "script":
            // Some hold a script back until the page is used, or until cookies are agreed to.
            if let url = ["src", "data-src", "data-rocket-src", "data-litespeed-src"].lazy.compactMap({ found[$0] }).first(where: { Self.isAddress($0) }) {
                links.append(Link(url: url, module: found["type"] == "module"))
            }
        case "iframe", "img":
            if let url = found["src"], Self.isAddress(url) { mentions.append(url) }
        case "link":
            // Others, such as "canonical", name pages and not parts of this one.
            let kinds = (found["rel"] ?? "").lowercased().split(separator: " ")
            if let url = found["href"], Self.isAddress(url), !Set(kinds).isDisjoint(with: ["stylesheet", "preload", "modulepreload"]) { links.append(Link(url: url)) }
        default: break
        }
    }

    private static func isAddress(_ url: String) -> Bool { !url.isEmpty && url.utf8.count <= longest && !url.hasPrefix("data:") }

    /// Each `//host/path` in a script, `\/\/` in JSON included.
    private static func addresses(_ script: ArraySlice<UInt8>) -> [String] {
        let slash = UInt8(ascii: "/"), escape = UInt8(ascii: "\\")
        var found: [String] = [], at = script.startIndex
        while at < script.endIndex {
            guard script[at] == slash else { at += 1; continue }
            var next = at + 1
            if next < script.endIndex, script[next] == escape { next += 1 }
            // Not a comment: an address follows a quote or a scheme.
            var before = at - 1
            if before >= script.startIndex, script[before] == escape { before -= 1 }
            guard next < script.endIndex, script[next] == slash, before >= script.startIndex,
                  [UInt8(ascii: ":"), UInt8(ascii: "\""), UInt8(ascii: "'"), UInt8(ascii: "`")].contains(script[before]) else { at += 1; continue }
            var address = [slash, slash]
            at = next + 1
            while at < script.endIndex, address.count < 300, script[at] > 0x20, ![UInt8(ascii: "\""), UInt8(ascii: "'"), UInt8(ascii: "`"), UInt8(ascii: "<")].contains(script[at]) {
                if script[at] != escape { address.append(script[at]) }
                at += 1
            }
            found.append(String(decoding: address, as: UTF8.self))
        }
        return found
    }

    private static func trimmed(_ bytes: ArraySlice<UInt8>) -> String {
        String(decoding: bytes.drop(while: Scanner.isSpace).prefix(excerpt), as: UTF8.self)
    }
}

private struct Scanner {
    let bytes: [UInt8]
    var at = 0

    static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || (0x09...0x0D).contains(b) }

    private static func lower(_ b: UInt8) -> UInt8 { (0x41...0x5A).contains(b) ? b + 0x20 : b }

    /// False at the end.
    mutating func skip(past byte: UInt8) -> Bool {
        while at < bytes.count {
            at += 1
            if bytes[at - 1] == byte { return true }
        }
        return false
    }

    private func has(_ text: StaticString, at start: Int) -> Bool {
        guard start + text.utf8CodeUnitCount <= bytes.count else { return false }
        return text.withUTF8Buffer { t in t.indices.allSatisfy { bytes[start + $0] == t[$0] } }
    }

    mutating func takes(_ text: StaticString) -> Bool {
        guard has(text, at: at) else { return false }
        at += text.utf8CodeUnitCount
        return true
    }

    /// To the end where `mark` never comes, as a browser reads it.
    mutating func text(until mark: StaticString) -> ArraySlice<UInt8> {
        let start = at
        while at < bytes.count {
            if has(mark, at: at) {
                defer { at += mark.utf8CodeUnitCount }
                return bytes[start..<at]
            }
            at += 1
        }
        return bytes[start...]
    }

    /// The inside of a script or style, up to its closing tag.
    mutating func raw(until name: String) -> ArraySlice<UInt8> {
        let end = Array("</\(name)".utf8), start = at
        while at + end.count <= bytes.count {
            if bytes[at] == end[0], end.indices.allSatisfy({ Self.lower(bytes[at + $0]) == end[$0] }) { return bytes[start..<at] }
            at += 1
        }
        at = bytes.count
        return bytes[start...]
    }

    /// In lower case; nil for a closing tag or a stray `<`.
    mutating func tagName() -> String? {
        guard at < bytes.count, (0x61...0x7A).contains(Self.lower(bytes[at])) else { return nil }
        return word { !Self.isSpace($0) && $0 != UInt8(ascii: ">") && $0 != UInt8(ascii: "/") }.lowercased()
    }

    /// Up to the tag's end; names in lower case, and the first of two with one name.
    mutating func attributes() -> [String: String] {
        var found: [String: String] = [:]
        while at < bytes.count {
            let b = bytes[at]
            if b == UInt8(ascii: ">") { at += 1; break }
            if Self.isSpace(b) || b == UInt8(ascii: "/") { at += 1; continue }
            // A name may start with "=", so this always moves on.
            let start = at
            at += 1
            _ = word { !Self.isSpace($0) && ![UInt8(ascii: "="), UInt8(ascii: ">"), UInt8(ascii: "/")].contains($0) }
            let name = String(decoding: bytes[start..<at], as: UTF8.self).lowercased()
            let value = value() ?? ""
            if found[name] == nil { found[name] = value }
        }
        return found
    }

    private mutating func value() -> String? {
        var next = at
        while next < bytes.count, Self.isSpace(bytes[next]) { next += 1 }
        guard next < bytes.count, bytes[next] == UInt8(ascii: "=") else { return nil }
        at = next + 1
        while at < bytes.count, Self.isSpace(bytes[at]) { at += 1 }
        guard at < bytes.count else { return nil }
        let quote = bytes[at]
        guard quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") else { return word { !Self.isSpace($0) && $0 != UInt8(ascii: ">") } }
        at += 1
        let text = word { $0 != quote }
        at = min(at + 1, bytes.count)
        return text
    }

    private mutating func word(_ holds: (UInt8) -> Bool) -> String {
        let start = at
        while at < bytes.count, holds(bytes[at]) { at += 1 }
        return String(decoding: bytes[start..<at], as: UTF8.self)
    }
}
