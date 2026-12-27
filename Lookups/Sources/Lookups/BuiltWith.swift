import Foundation

/// What came of reading a site's front page.
public enum PageReading: Equatable, Sendable {
    /// `host`: where the page was in the end, after any redirect.
    case read(BuiltWith, host: String)
    /// The status it answered with instead of a page.
    case refused(Int)
    case notHTML
    case unanswered
}

/// What a website was made with, told from its front page and the headers and cookies that came with
/// it (ADR 0046). What to look for is in `built-with.txt`. A site can hide or fake any of it, so each
/// finding carries what it was told from.
public struct BuiltWith: Equatable, Sendable {
    /// In the order shown.
    public enum Kind: String, CaseIterable, Sendable { case site, plugin, framework, build, library, service, server, leftover }

    public struct Tool: Equatable, Sendable {
        public let name: String
        public let version: String?
        public let kind: Kind
        /// What says so.
        public let evidence: String
        /// False where it is only likely.
        public let sure: Bool

        init(_ name: String, _ version: String? = nil, _ kind: Kind, _ evidence: String, sure: Bool = true) {
            self.name = name; self.version = version; self.kind = kind; self.evidence = evidence; self.sure = sure
        }
    }

    public let tools: [Tool]

    /// `headers`: their names in lower case. `cookies`: the names of those it set. `host`: the page's own.
    public init(html: some Sequence<UInt8>, headers: [String: String], cookies: [String], host: String) {
        let page = WebPage(html)
        var found: [Tool] = [], places: [String: Int] = [:]
        // Something sure beats a guess, and a version beats none.
        func add(_ tool: Tool) {
            // WordPress names a plugin by its folder, and the plugin itself its own way.
            let key = tool.name.lowercased()
            guard let i = places[key] else {
                places[key] = found.count
                return found.append(tool)
            }
            let old = found[i]
            if tool.sure && !old.sure || tool.sure == old.sure && old.version == nil && tool.version != nil { found[i] = tool }
        }
        let table = Catalogue.shared
        // Limits, because a page could name any number of made-up ones.
        for meta in page.metas.lazy.filter({ $0.name == "generator" }).prefix(40) { Self.generators(String(meta.content.prefix(300)), table).forEach(add) }
        let traces = Traces(page, headers: headers, cookies: cookies, host: host)
        for mark in table.marks { if let tool = traces.read(mark) { add(tool) } }
        traces.wordPress(table).forEach(add)
        if let tool = Self.tailwind(page) { add(tool) }
        if let tool = Self.vite(page, host: host) { add(tool) }
        if page.hasSourceMap { add(Tool("Source map", nil, .leftover, "Named in an inline script or style")) }
        // Each may bring another, which may bring one more: VitePress, Vue, Vite.
        var i = 0
        while i < found.count {
            let tool = found[i]
            for (name, kind) in Self.parts[tool.name] ?? [] { add(Tool(name, nil, kind, "\(tool.name) is built on it", sure: tool.sure)) }
            i += 1
        }
        tools = Kind.allCases.flatMap { kind in found.filter { $0.kind == kind } }
    }

    /// The tag HTML has for this: https://html.spec.whatwg.org/multipage/semantics.html#meta-generator
    private static func generators(_ content: String, _ table: Catalogue) -> [Tool] {
        // MkDocs lists its theme after a comma; Elementor its settings after a semicolon.
        (content.split(separator: ";").first ?? "").split(separator: ",").compactMap { part in
            var text = part.trimmingCharacters(in: .whitespacesAndNewlines)
            for end in [" - ", " ("] { if let r = text.range(of: end) { text = String(text[..<r.lowerBound]) } }
            guard !text.isEmpty else { return nil }
            let evidence = "Its generator tag", lower = text.lowercased()
            if let known = table.generators.first(where: { lower.hasPrefix($0.start) }) {
                return Tool(known.name, version(text.dropFirst(known.start.count)), known.kind, evidence)
            }
            // One the table doesn't know still names itself.
            if lower.hasPrefix("powered by ") { text = String(text.dropFirst(11)) }
            let words = text.prefix(60).split(separator: " ")
            let name = words.prefix { !$0.contains(where: \.isNumber) }
            guard !name.isEmpty else { return nil }
            let shown = name.joined(separator: " ").tidy.printable(60)
            guard !shown.isEmpty else { return nil }
            return Tool(shown, words.dropFirst(name.count).first.flatMap { version($0) }, .site, evidence)
        }
    }

    /// The version `text` opens with, as in " v7.5.2", "/8.3" or "-1.6.1"; nil where it is something
    /// else, such as a build's hash.
    static func version(_ text: some StringProtocol) -> String? {
        var rest = text.drop { " -/@".contains($0) }
        if rest.first == "v" || rest.first == "V" { rest = rest.dropFirst() }
        guard let number = number(rest) else { return nil }
        let after = rest.dropFirst(number.count)
        guard after.first == "-" else { return number }
        // "-alpha.21" belongs to it.
        let stage = after.prefix(24).prefix { $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "." || $0 == "-" }
        return (number + stage).trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
    }

    private static func number(_ text: some StringProtocol) -> String? {
        let digits = text.prefix { $0.isASCII && $0.isNumber || $0 == "." }
        guard digits.first?.isNumber == true, digits.count < 16 else { return nil }
        // "3ee48c3" is a hash; "3.7.1.min.js" ends at its dot.
        if digits.last != ".", let next = text.dropFirst(digits.count).first, next.isLetter { return nil }
        return digits.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// On the page's own site, `cdn.example.com` for `www.example.com` included.
    fileprivate static func isOwn(_ url: String, host: String) -> Bool {
        guard let start = url.range(of: "//"), url[..<start.lowerBound].allSatisfy({ $0.isLetter || $0 == ":" }) else { return true }
        let other = url[start.upperBound...].prefix { !"/:?#".contains($0) }.lowercased()
        return owningDomain(other) == owningDomain(host.lowercased())
    }

    /// What each one always comes with.
    private static let parts: [String: [(String, Kind)]] = [
        "WordPress": [("PHP", .server)], "Drupal": [("PHP", .server)], "Joomla": [("PHP", .server)], "Magento": [("PHP", .server)],
        "MediaWiki": [("PHP", .server)], "TYPO3": [("PHP", .server)], "Statamic": [("Laravel", .framework)],
        "Bitrix": [("PHP", .server)], "MODX": [("PHP", .server)], "PrestaShop": [("PHP", .server)], "OpenCart": [("PHP", .server)],
        "Craft CMS": [("PHP", .server)], "Moodle": [("PHP", .server)], "phpBB": [("PHP", .server)], "Shopware": [("PHP", .server)],
        "CodeIgniter": [("PHP", .server)], "Yii": [("PHP", .server)], "CakePHP": [("PHP", .server)], "Symfony": [("PHP", .server)],
        "WooCommerce": [("WordPress", .site)], "Adobe Experience Manager": [("Java", .server)], "Liferay": [("Java", .server)],
        "Apache Tomcat": [("Java", .server)], "Spring": [("Java", .server)], "DNN": [("ASP.NET", .server)], "Sitefinity": [("ASP.NET", .server)],
        "Kentico": [("ASP.NET", .server)], "SharePoint": [("ASP.NET", .server)], "ASP.NET MVC": [("ASP.NET", .server)],
        "Laravel": [("PHP", .server)], "Livewire": [("Laravel", .framework)],
        "Next.js": [("React", .framework)], "Gatsby": [("React", .framework), ("webpack", .build)], "Waku": [("React", .framework)],
        "Docusaurus": [("React", .framework)], "React Router": [("React", .framework)], "Mintlify": [("React", .framework)],
        "Nuxt": [("Vue", .framework)], "VitePress": [("Vue", .framework), ("Vite", .build)], "VuePress": [("Vue", .framework)],
        "SvelteKit": [("Svelte", .framework), ("Vite", .build)], "Astro": [("Vite", .build)], "Starlight": [("Astro", .framework)],
        "Phoenix LiveView": [("Phoenix", .framework)], "PrimeFaces": [("Jakarta Faces", .framework)], "Jakarta Faces": [("Java", .server)],
        "Blazor": [("ASP.NET Core", .server)], "ASP.NET Web Forms": [("ASP.NET", .server)],
        "Material for MkDocs": [("MkDocs", .site)],
    ]

    /// Its class names, such as `hover:underline`. UnoCSS copies them, so it is only likely. `md:` and its
    /// like alone aren't enough: Bootstrap 6 has those too.
    private static func tailwind(_ page: WebPage) -> Tool? {
        let plain = page.classes.filter { name in name.contains(":") && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == ":" || $0 == "-" } }
        func starting(_ starts: [String]) -> Set<String> { plain.filter { name in starts.contains { name.hasPrefix($0) } } }
        let states = starting(["hover:", "focus:", "dark:"])
        guard states.count + starting(["sm:", "md:", "lg:", "xl:"]).count >= 8, let shown = states.min() else { return nil }
        return Tool("Tailwind CSS", nil, .library, "Class names such as \(shown)", sure: false)
    }

    /// Names built files `assets/index-DsVsDXnX.js` unless told otherwise, and loads them as modules.
    private static func vite(_ page: WebPage, host: String) -> Tool? {
        let named = page.links.contains { link in
            guard link.module, isOwn(link.url, host: host), let r = link.url.range(of: "/assets/", options: .backwards) else { return false }
            let file = link.url[r.upperBound...].prefix { $0 != "?" }
            guard file.hasSuffix(".js"), !file.contains("/") else { return false }
            let stem = file.dropLast(3), hash = stem.suffix(8)
            // A word of eight letters isn't a hash.
            return stem.dropLast(8).last == "-" && stem.count > 9 && hash.contains { $0.isNumber || $0.isUppercase }
        }
        return named ? Tool("Vite", nil, .build, "Its files are named the way Vite names them", sure: false) : nil
    }
}

// MARK: - The table

/// `built-with.txt`, read.
struct Catalogue: Sendable {
    enum Sign: Equatable, Sendable {
        case file(String), path(String), link(String), attribute(String), id(String), styleClass(String), field(String)
        case meta(String, String), script(String), style(String), comment(String)
        /// Nil: any header whose name starts so.
        case header(String, String?), cookie(String)
    }

    struct Mark: Sendable { let name: String, kind: BuiltWith.Kind, sign: Sign, sure: Bool }

    private(set) var marks: [Mark] = []
    /// In lower case, the longest first.
    private(set) var generators: [(start: String, name: String, kind: BuiltWith.Kind)] = []
    /// WordPress folders, and what they hold.
    private(set) var plugins: [String: (name: String, kind: BuiltWith.Kind)] = [:]
    private(set) var themes: [String: String] = [:]
    private(set) var names: Set<String> = []
    /// Lines that say nothing; empty, as a test makes sure.
    private(set) var unread: [String] = []

    static let shared = Catalogue(Bundle.module.url(forResource: "built-with", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")

    init(_ text: String) {
        var kind: BuiltWith.Kind?
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            if line.hasPrefix("["), line.hasSuffix("]") {
                kind = BuiltWith.Kind(rawValue: String(line.dropFirst().dropLast()))
                continue
            }
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let kind, cells.count > 1, names.insert(cells[0]).inserted else { unread.append(String(line)); continue }
            for cell in cells.dropFirst() where !add(cell, name: cells[0], kind: kind) { unread.append(String(line)) }
        }
        generators.sort { $0.start.count > $1.start.count }
    }

    private mutating func add(_ cell: String, name: String, kind: BuiltWith.Kind) -> Bool {
        let sure = !cell.hasPrefix("?"), words = cell.drop { $0 == "?" }.split(separator: " ", maxSplits: 1)
        guard words.count == 2 else { return false }
        let value = String(words[1]), pair = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let sign: Sign
        switch words[0] {
        case "generator": generators.append((value.lowercased(), name, kind)); return true
        case "plugin": plugins[value] = (name, kind); return true
        case "theme": themes[value] = name; return true
        case "file": sign = .file(value.lowercased())
        case "path": sign = .path(value)
        case "link": sign = .link(value)
        case "attr": sign = .attribute(value.lowercased())
        case "id": sign = .id(value)
        case "class": sign = .styleClass(value)
        case "field": sign = .field(value)
        case "meta": guard pair.count == 2 else { return false }; sign = .meta(pair[0].lowercased(), pair[1])
        case "script": sign = .script(value)
        case "style": sign = .style(value)
        case "comment": sign = .comment(value)
        case "header": sign = .header(pair[0], pair.count == 2 ? pair[1] : nil)
        case "cookie": sign = .cookie(value)
        default: return false
        }
        marks.append(Mark(name: name, kind: kind, sign: sign, sure: sure))
        return true
    }
}

/// One page, laid out so that each mark is looked for quickly.
private struct Traces {
    private let page: WebPage, headers: [String: String], cookies: [String], host: String
    /// Scripts and stylesheets by the package they are of, with its version.
    private var files: [String: String?] = [:]
    /// Addresses, one a line: those of its own scripts and stylesheets, others', and everything it loads.
    private let own: Lines, others: Lines, all: Lines
    private let attributes: Lines, classes: Lines, scripts: Lines, styles: Lines, comments: Lines

    init(_ page: WebPage, headers: [String: String], cookies: [String], host: String) {
        self.page = page; self.headers = headers; self.cookies = cookies; self.host = host
        let loads = page.links.map(\.url), mine = loads.filter { BuiltWith.isOwn($0, host: host) }
        let theirs = loads.filter { !BuiltWith.isOwn($0, host: host) }
        own = Lines(mine)
        others = Lines(theirs)
        all = Lines(loads + page.mentions)
        attributes = Lines(Array(page.attributes.keys))
        classes = Lines(Array(page.classes))
        scripts = Lines(page.scripts)
        styles = Lines(page.styles)
        comments = Lines(page.comments)
        for load in loads { add(load) }
    }

    func read(_ mark: Catalogue.Mark) -> BuiltWith.Tool? {
        func tool(_ evidence: String, _ version: String? = nil, sure: Bool = true) -> BuiltWith.Tool {
            BuiltWith.Tool(mark.name, version, mark.kind, evidence, sure: sure && mark.sure)
        }
        func after(_ part: String, in text: String) -> String? {
            text.range(of: part, options: .caseInsensitive).flatMap { BuiltWith.version(text[$0.upperBound...]) }
        }
        switch mark.sign {
        case .file(let name): return files[name].map { BuiltWith.Tool(mark.name, $0, mark.kind, "It loads \(name)", sure: mark.sure || $0 != nil) }
        case .path(let part):
            if own.contains(part) { return tool("It loads files from \(part)") }
            return others.contains(part) ? tool("It loads files from \(part)", sure: false) : nil
        case .link(let part): return all.names(part) ? tool("It loads \(part)") : nil
        case .attribute(let start):
            guard attributes.start(start), let name = page.attributes.keys.filter({ $0.hasPrefix(start) }).min() else { return nil }
            return tool("\(name) in its HTML", start == "ng-version" ? page.attributes[name].flatMap { BuiltWith.version($0) } : nil)
        case .id(let id): return page.ids.contains(id) ? tool("An element named \(id)") : nil
        case .styleClass(let start): return classes.start(start) ? tool("Class names that start with \(start)") : nil
        case .field(let name): return page.fields.contains(name) ? tool("A form field named \(name)") : nil
        case .meta(let name, let content):
            return page.metas.contains { $0.name == name && (content.isEmpty || $0.content.contains(content)) } ? tool("Its \(name) tag") : nil
        case .script(let text): return scripts.first(with: text).map { tool("\(text) in a script", after(text, in: $0)) }
        case .style(let text): return styles.first(with: text).map { tool("A note in its CSS", after(text, in: $0)) }
        case .comment(let text): return comments.first(with: text).map { tool("A comment in its HTML", after(text, in: $0)) }
        case .header(let start, nil): return headers.keys.filter { $0.hasPrefix(start) }.min().map { tool("Its \($0) header") }
        case .header(let name, let value?):
            guard let sent = headers[name], value.isEmpty || sent.lowercased().contains(value) else { return nil }
            return tool("Its \(name) header", value.isEmpty ? BuiltWith.version(sent) : after(value, in: sent))
        case .cookie(let start): return cookies.first { $0.hasPrefix(start) }.map { tool("A cookie named \($0)") }
        }
    }

    /// WordPress loads each plugin's files, and its theme's, from a folder with that name.
    func wordPress(_ table: Catalogue) -> [BuiltWith.Tool] {
        func folders(_ parent: String) -> [String] {
            var seen = Set<String>()
            let names = own.lines.compactMap { url -> String? in
                guard let r = url.range(of: parent) else { return nil }
                let rest = url[r.upperBound...], name = rest.prefix { $0 != "/" }
                guard !name.isEmpty, name.utf8.count <= 60, name.count < rest.count, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "-" || $0 == "_" }) else { return nil }
                return seen.insert(String(name)).inserted ? String(name) : nil
            }
            return Array(names.prefix(100))
        }
        let plugins = "/wp-content/plugins/", themes = "/wp-content/themes/"
        return folders(plugins).map { BuiltWith.Tool(table.plugins[$0]?.name ?? $0, nil, table.plugins[$0]?.kind ?? .plugin, "It loads files from \(plugins)\($0)") }
            + folders(themes).map { BuiltWith.Tool(table.themes[$0] ?? "\($0) theme", nil, .plugin, "It loads files from \(themes)\($0)") }
    }

    /// `/js/jquery-3.7.1.min.js`, `/npm/swiper@11/dist/…` and `/libs/moment.js/2.30.1/…` name a package and its version.
    private mutating func add(_ url: String) {
        let path = url.prefix { $0 != "?" && $0 != "#" }.lowercased().split(separator: "/")
        func note(_ name: Substring, _ version: String?) {
            if files[String(name)] == nil || files[String(name)] == .some(nil) { files[String(name)] = .some(version) }
        }
        // No file system holds a longer name.
        for (i, part) in path.enumerated() where part.utf8.count <= 255 {
            if let at = part.lastIndex(of: "@"), at != part.startIndex {
                let name = part[..<at]
                note(name.hasSuffix(".js") ? name.dropLast(3) : name, BuiltWith.version(part[at...]))
            }
            if i + 1 < path.count {
                if path[i + 1].contains("."), path[i + 1].allSatisfy({ $0.isNumber || $0 == "." }) {
                    note(part.hasSuffix(".js") ? part.dropLast(3) : part, String(path[i + 1]))
                }
                continue
            }
            for cut in part.indices where part[cut] == "." || part[cut] == "-" {
                let rest = part[part.index(after: cut)...]
                let word = rest.prefix { $0.isLetter || $0.isNumber }
                if rest.first?.isNumber == true {
                    let version = rest.prefix { $0.isNumber || $0 == "." }
                    note(part[..<cut], version.contains(".") && version.first(where: { !$0.isNumber }) != nil && version.dropLast().contains(".") ? version.trimmingCharacters(in: CharacterSet(charactersIn: ".")) : nil)
                } else if Self.endings.contains(word) || Self.isHash(word) {
                    note(part[..<cut], nil)
                    // "jquery3.js", though "d3.js" is all name.
                    if part[..<cut].last?.isNumber == true, let end = part[..<cut].lastIndex(where: { !$0.isNumber }) { note(part[...end], nil) }
                }
            }
        }
    }

    private static let endings: Set<Substring> = ["min", "js", "css", "mjs", "bundle", "all", "core", "slim", "pack", "pkgd", "umd", "esm", "prod", "production", "global", "full", "lc"]

    /// What a build puts in a name to tell its versions apart.
    private static func isHash(_ word: Substring) -> Bool { word.count >= 6 && word.contains { $0.isNumber } && word.contains { $0.isLetter } }
}

/// Many addresses, searched as one run of bytes: with hundreds of signs a page, `String`'s own search takes ten times as long.
private struct Lines {
    let lines: [String]
    private let bytes: [UInt8]

    init(_ lines: [String]) {
        self.lines = lines
        bytes = Array(lines.joined(separator: "\n").utf8)
    }

    func contains(_ part: String) -> Bool { find(Array(part.utf8), from: 0) != nil }

    func first(with part: String) -> String? { contains(part) ? lines.first { $0.contains(part) } : nil }

    /// Whether any starts with `part`.
    func start(_ part: String) -> Bool {
        let part = Array(part.utf8)
        return bytes.starts(with: part) || find([UInt8(ascii: "\n")] + part, from: 0) != nil
    }

    /// Whether any has `part`, but not in the middle of a word: `kit.com` isn't `toolkit.com`. `*` is anything but a slash.
    func names(_ part: String) -> Bool {
        let halves = part.split(separator: "*", maxSplits: 1).map { Array($0.utf8) }
        guard let first = halves.first, let opening = first.first else { return false }
        var from = 0
        while let at = find(first, from: from) {
            let end = at + first.count
            let midWord = Self.isWord(opening) && at > 0 && Self.isWord(bytes[at - 1])
            if !midWord, halves.count == 1 || follows(halves[1], from: end) { return true }
            from = end
        }
        return false
    }

    private func follows(_ part: [UInt8], from: Int) -> Bool {
        // Only so far, or a page that repeats the first half would have each looked past to the end.
        guard let at = find(part, from: from, within: 64) else { return false }
        return !bytes[from..<at].contains { $0 == UInt8(ascii: "/") || $0 == UInt8(ascii: "\n") }
    }

    private static func isWord(_ byte: UInt8) -> Bool {
        UInt8(ascii: "a")...UInt8(ascii: "z") ~= byte | 0x20 || UInt8(ascii: "0")...UInt8(ascii: "9") ~= byte
    }

    private func find(_ part: [UInt8], from: Int, within: Int = .max) -> Int? {
        guard !part.isEmpty, from < bytes.count else { return nil }
        return bytes.withUnsafeBytes { all in
            part.withUnsafeBytes { part in
                memmem(all.baseAddress! + from, min(within, all.count - from), part.baseAddress!, part.count).map { all.baseAddress!.distance(to: $0) }
            }
        }
    }
}
