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
/// it (ADR 0045). A site can hide or fake any of it, so each finding carries what it was told from.
public struct BuiltWith: Equatable, Sendable {
    /// In the order shown.
    public enum Kind: CaseIterable, Sendable { case site, plugin, framework, build, library, server, leftover }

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
        var found: [Tool] = []
        // Something sure beats a guess, and a version beats none.
        func add(_ tool: Tool) {
            // WordPress names a plugin by its folder, and the plugin itself its own way.
            guard let i = found.firstIndex(where: { $0.name.lowercased() == tool.name.lowercased() }) else { return found.append(tool) }
            let old = found[i]
            if tool.sure && !old.sure || tool.sure == old.sure && old.version == nil && tool.version != nil { found[i] = tool }
        }
        for meta in page.metas where meta.name == "generator" { Self.generators(meta.content).forEach(add) }
        for mark in Self.marks {
            if let tool = mark.read(page, headers: headers, cookies: cookies, host: host) { add(tool) }
        }
        Self.plugins(page, host: host).forEach(add)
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

    // MARK: Generator

    /// The tag HTML has for this: https://html.spec.whatwg.org/multipage/semantics.html#meta-generator
    private static func generators(_ content: String) -> [Tool] {
        // MkDocs lists its theme after a comma; Elementor its settings after a semicolon.
        (content.split(separator: ";").first ?? "").split(separator: ",").compactMap { part in
            var text = part.trimmingCharacters(in: .whitespacesAndNewlines)
            for end in [" - ", " ("] { if let r = text.range(of: end) { text = String(text[..<r.lowerBound]) } }
            guard !text.isEmpty else { return nil }
            let evidence = "Its generator tag"
            if let known = generatorNames.first(where: { starts(text, with: $0.prefix) }) {
                return Tool(known.name, version(text.dropFirst(known.prefix.count)), known.kind, evidence)
            }
            // One the table doesn't know still names itself.
            let words = text.prefix(60).split(separator: " ")
            let name = words.prefix { !$0.contains(where: \.isNumber) }
            guard !name.isEmpty else { return nil }
            return Tool(name.joined(separator: " "), words.dropFirst(name.count).first.flatMap { version($0) }, .site, evidence)
        }
    }

    /// Those that write their name another way, or aren't what runs the site.
    private static let generatorNames: [(prefix: String, name: String, kind: Kind)] = [
        ("mkdocs-material", "Material for MkDocs", .library),
        ("mkdocs", "MkDocs", .site),
        ("quarto", "Quarto", .site),
        ("Joomla!", "Joomla", .site),
        ("Wix.com", "Wix", .site),
        ("GravCMS", "Grav", .site),
        ("Microsoft SharePoint", "SharePoint", .site),
        ("Elementor", "Elementor", .plugin),
        ("WooCommerce", "WooCommerce", .plugin),
        ("SEOmatic", "SEOmatic", .plugin),
        ("Starlight", "Starlight", .library),
        ("Astro", "Astro", .framework),
        ("Next.js", "Next.js", .framework),
        ("Nuxt", "Nuxt", .framework),
        ("Gatsby", "Gatsby", .framework),
        ("Waku", "Waku", .framework),
    ]

    private static func starts(_ text: String, with prefix: String) -> Bool { text.lowercased().hasPrefix(prefix.lowercased()) }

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

    /// In a file's address, "3.7.1" of "jquery-3.7.1.min.js". A lone number there may count anything,
    /// unless a package's "@" comes before it.
    private static func fileVersion(_ text: Substring) -> String? {
        guard let first = text.first, first == "@" || text.first?.isNumber == true, let number = number(text.drop { $0 == "@" }) else { return nil }
        return first == "@" || number.contains(".") ? number : nil
    }

    private static func number(_ text: some StringProtocol) -> String? {
        let digits = text.prefix { $0.isASCII && $0.isNumber || $0 == "." }
        guard digits.first?.isNumber == true, digits.count < 16 else { return nil }
        // "3ee48c3" is a hash; "3.7.1.min.js" ends at its dot.
        if digits.last != ".", let next = text.dropFirst(digits.count).first, next.isLetter { return nil }
        return digits.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    // MARK: Marks

    private enum Sign {
        /// In the address of a script or stylesheet; one from another site makes it only likely.
        case path(String)
        /// The same, where the address is the maker's own, or nobody else's would look like it.
        case link(String)
        /// Any attribute whose name starts so.
        case attribute(String)
        case id(String)
        case field(String)
        case meta(String, String)
        /// An inline script, style or comment that opens with, or soon after has, this.
        case script(String), style(String), comment(String)
        case header(String, String)
        /// A cookie whose name starts so.
        case cookie(String)
    }

    private struct Mark {
        let name: String, kind: Kind, sign: Sign, sure: Bool
        init(_ name: String, _ kind: Kind, _ sign: Sign, sure: Bool = true) { self.name = name; self.kind = kind; self.sign = sign; self.sure = sure }

        func read(_ page: WebPage, headers: [String: String], cookies: [String], host: String) -> Tool? {
            func tool(_ evidence: String, _ version: String? = nil, sure: Bool = true) -> Tool {
                Tool(name, version, kind, evidence, sure: sure && self.sure)
            }
            func after(_ mark: String, in text: String, read: (Substring) -> String? = { BuiltWith.version($0) }) -> String? {
                text.range(of: mark, options: .caseInsensitive).flatMap { read(text[$0.upperBound...]) }
            }
            switch sign {
            case .path(let part):
                let links = page.links.filter { $0.url.contains(part) }
                guard let link = links.first(where: { isOwn($0.url, host: host) }) ?? links.first else { return nil }
                return tool("It loads files from \(part)", after(part, in: link.url, read: BuiltWith.fileVersion), sure: isOwn(link.url, host: host))
            case .link(let part):
                guard let link = page.links.first(where: { $0.url.contains(part) }) else { return nil }
                return tool("It loads \(part)", after(part, in: link.url, read: BuiltWith.fileVersion))
            case .attribute(let start):
                guard let name = page.attributes.keys.filter({ $0.hasPrefix(start) }).min() else { return nil }
                return tool("\(name) in its HTML", page.attributes[name].flatMap { BuiltWith.version($0) })
            case .id(let id): return page.ids.contains(id) ? tool("An element named \(id)") : nil
            case .field(let name): return page.fields.contains(name) ? tool("A form field named \(name)") : nil
            case .meta(let name, let content):
                return page.metas.contains { $0.name == name && (content.isEmpty || $0.content.contains(content)) } ? tool("Its \(name) tag") : nil
            case .script(let text): return page.scripts.contains { $0.contains(text) } ? tool("\(text) in a script") : nil
            case .style(let text): return page.styles.first { $0.contains(text) }.map { tool("A note in its CSS", after(text, in: $0)) }
            case .comment(let text): return page.comments.first { $0.contains(text) }.map { tool("A comment in its HTML", after(text, in: $0)) }
            case .header(let header, let value):
                guard let sent = headers[header], value.isEmpty || sent.lowercased().contains(value) else { return nil }
                return tool("Its \(header) header", value.isEmpty ? BuiltWith.version(sent) : after(value, in: sent))
            case .cookie(let start): return cookies.first { $0.hasPrefix(start) }.map { tool("A cookie named \($0)") }
            }
        }
    }

    /// On the page's own site, `cdn.example.com` for `www.example.com` included.
    private static func isOwn(_ url: String, host: String) -> Bool {
        guard let start = url.range(of: "//"), url[..<start.lowerBound].allSatisfy({ $0.isLetter || $0 == ":" }) else { return true }
        let other = url[start.upperBound...].prefix { !"/:?#".contains($0) }.lowercased()
        return owningDomain(other) == owningDomain(host.lowercased())
    }

    private static let marks = [
        // What runs the site.
        Mark("WordPress", .site, .path("/wp-content/")),
        Mark("WordPress", .site, .path("/wp-includes/")),
        Mark("Drupal", .site, .header("x-generator", "drupal")),
        Mark("Drupal", .site, .attribute("data-drupal-")),
        Mark("Shopify", .site, .path("/cdn/shop/t/")),
        Mark("Shopify", .site, .script("Shopify.theme")),
        Mark("Shopify", .site, .header("powered-by", "shopify")),
        Mark("Magento", .site, .attribute("data-mage-init")),
        Mark("Magento", .site, .path("/static/version")),
        Mark("Squarespace", .site, .script("Static.SQUARESPACE_CONTEXT")),
        Mark("Wix", .site, .link("static.parastorage.com"), sure: false),
        Mark("Webflow", .site, .attribute("data-wf-site")),
        Mark("Framer", .site, .link("framerusercontent.com/sites/")),
        Mark("Weebly", .site, .link("editmysite.com")),
        Mark("Bitrix", .site, .path("/bitrix/")),
        Mark("Statamic", .site, .header("x-powered-by", "statamic")),
        Mark("Sitefinity", .site, .path("SitefinityWebApp/")),
        Mark("Kentico", .site, .path("/_content/Kentico.")),
        Mark("Umbraco", .site, .path("/Umbraco."), sure: false),
        Mark("Adobe Experience Manager", .site, .path("/etc.clientlibs/")),
        Mark("Mintlify", .site, .path("/_mintlify/")),
        Mark("Docsify", .site, .link("/docsify")),
        Mark("Read the Docs", .site, .path("/_/static/javascript/readthedocs-addons.js")),
        Mark("Sphinx", .site, .path("_static/documentation_options.js")),
        Mark("mdBook", .site, .comment("Book generated using mdBook")),
        Mark("XenForo", .site, .path("/js/xf/")),
        Mark("Trac", .site, .path("/chrome/common/js/trac.js")),
        Mark("Yoast SEO", .plugin, .comment("Yoast SEO plugin")),
        Mark("Yoast SEO Premium", .plugin, .comment("Yoast SEO Premium plugin")),

        // Frameworks, in the browser and on the server.
        Mark("Next.js", .framework, .id("__NEXT_DATA__")),
        Mark("Next.js", .framework, .script("self.__next_f")),
        Mark("Next.js", .framework, .path("/_next/static/")),
        Mark("Next.js", .framework, .header("x-powered-by", "next.js")),
        Mark("Nuxt", .framework, .path("/_nuxt/")),
        Mark("Nuxt", .framework, .id("__nuxt")),
        Mark("Gatsby", .framework, .id("___gatsby")),
        Mark("Astro", .framework, .path("/_astro/")),
        Mark("Astro", .framework, .attribute("data-astro-cid-")),
        Mark("SvelteKit", .framework, .path("/_app/immutable/")),
        Mark("SvelteKit", .framework, .script("__sveltekit_")),
        Mark("Remix", .framework, .script("window.__remixContext")),
        Mark("Remix", .framework, .attribute("data-remix-managed-head")),
        Mark("React Router", .framework, .script("window.__reactRouterContext")),
        Mark("React Router", .framework, .script("window.__staticRouterHydrationData")),
        Mark("TanStack Router", .framework, .script("self.$_TSR")),
        Mark("Hydrogen", .framework, .header("powered-by", "hydrogen")),
        Mark("Fresh", .framework, .link("__frsh_c=")),
        Mark("Angular", .framework, .attribute("ng-version")),
        Mark("Vue", .framework, .attribute("data-v-")),
        Mark("Svelte", .framework, .attribute("data-svelte-h")),
        Mark("Solid", .framework, .script("_$HY")),
        Mark("Qwik", .framework, .attribute("q:container")),
        Mark("Ember", .framework, .meta("ember-cli-head-start", "")),
        Mark("Lit", .framework, .comment("lit-part")),
        Mark("React", .framework, .attribute("data-reactroot")),
        // React 19 puts it on the stylesheets it manages: https://react.dev/reference/react-dom/components/link
        Mark("React", .framework, .attribute("data-precedence")),
        Mark("Inertia", .framework, .attribute("data-inertia")),
        Mark("Inertia", .framework, .header("x-inertia", "")),
        Mark("Livewire", .framework, .attribute("wire:")),
        Mark("Laravel", .framework, .cookie("laravel_session")),
        Mark("Ruby on Rails", .framework, .meta("csrf-param", "authenticity_token"), sure: false),
        Mark("Django", .framework, .field("csrfmiddlewaretoken")),
        Mark("Django", .framework, .cookie("csrftoken"), sure: false),
        Mark("Phoenix LiveView", .framework, .attribute("data-phx-main")),
        // https://hexdocs.pm/phoenix/Mix.Tasks.Phx.Digest.html
        Mark("Phoenix", .framework, .link("?vsn=d")),
        Mark("Blazor", .framework, .link("_framework/blazor.")),
        Mark("Flutter", .framework, .link("flutter_bootstrap.js")),
        Mark("PrimeFaces", .framework, .link("primefaces")),
        Mark("Jakarta Faces", .framework, .link("jakarta.faces.resource")),
        Mark("Jakarta Faces", .framework, .link("javax.faces.resource")),
        Mark("Express", .framework, .header("x-powered-by", "express")),

        // Build tools.
        Mark("Turbopack", .build, .path("/chunks/turbopack-")),
        Mark("webpack", .build, .path("/_next/static/chunks/webpack-")),
        Mark("webpack or Rspack", .build, .link("/runtime~main.")),
        Mark("webpack or Rspack", .build, .script("self.webpackChunk_")),
        Mark("Rsbuild", .build, .path("/static/js/lib-react."), sure: false),
        Mark("Rolldown", .build, .link("/rolldown-runtime")),

        // Libraries.
        Mark("Tailwind CSS", .library, .style("tailwindcss")),
        Mark("Tailwind CSS", .library, .link("@tailwindcss/browser")),
        Mark("Bootstrap", .library, .link("/bootstrap.min.")),
        Mark("Bootstrap", .library, .link("/bootstrap.bundle.min.")),
        Mark("jQuery", .library, .link("/jquery-")),
        Mark("jQuery", .library, .link("/jquery.min.js")),
        Mark("jQuery", .library, .link("/jquery.js")),
        Mark("Emotion", .library, .attribute("data-emotion")),
        Mark("styled-components", .library, .attribute("data-styled")),
        Mark("htmx", .library, .attribute("hx-")),
        Mark("Alpine.js", .library, .attribute("x-data")),
        Mark("Stimulus", .library, .attribute("data-controller"), sure: false),
        Mark("Turbo", .library, .attribute("data-turbo-track")),
        Mark("RequireJS", .library, .link("/require.js")),

        // What the server runs on.
        Mark("PHP", .server, .header("x-powered-by", "php")),
        Mark("PHP", .server, .cookie("PHPSESSID")),
        Mark("ASP.NET", .server, .header("x-aspnet-version", "")),
        Mark("ASP.NET", .server, .header("x-powered-by", "asp.net")),
        Mark("ASP.NET", .server, .cookie("ASP.NET_SessionId")),
        Mark("ASP.NET Web Forms", .server, .field("__VIEWSTATE")),
        Mark("ASP.NET Core", .server, .cookie(".AspNetCore.")),
        Mark("Java", .server, .cookie("JSESSIONID")),

        // Traces of a developer's machine on a public page.
        Mark("Vite's development server", .leftover, .link("/@vite/client")),
        Mark("webpack's development server", .leftover, .link("webpack-dev-server")),
        Mark("LiveReload", .leftover, .link("/livereload.js")),
    ]

    /// What each one always comes with.
    private static let parts: [String: [(String, Kind)]] = [
        "WordPress": [("PHP", .server)], "Drupal": [("PHP", .server)], "Joomla": [("PHP", .server)], "Magento": [("PHP", .server)],
        "MediaWiki": [("PHP", .server)], "TYPO3 CMS": [("PHP", .server)], "Statamic": [("Laravel", .framework)],
        "Laravel": [("PHP", .server)], "Livewire": [("Laravel", .framework)],
        "Next.js": [("React", .framework)], "Gatsby": [("React", .framework), ("webpack", .build)], "Waku": [("React", .framework)],
        "Docusaurus": [("React", .framework)], "React Router": [("React", .framework)], "Mintlify": [("React", .framework)],
        "Nuxt": [("Vue", .framework)], "VitePress": [("Vue", .framework), ("Vite", .build)], "VuePress": [("Vue", .framework)],
        "SvelteKit": [("Svelte", .framework), ("Vite", .build)], "Astro": [("Vite", .build)], "Starlight": [("Astro", .framework)],
        "Phoenix LiveView": [("Phoenix", .framework)], "PrimeFaces": [("Jakarta Faces", .framework)], "Jakarta Faces": [("Java", .server)],
        "Blazor": [("ASP.NET Core", .server)], "ASP.NET Web Forms": [("ASP.NET", .server)],
        "Material for MkDocs": [("MkDocs", .site)],
    ]

    // MARK: Without one fixed mark

    /// WordPress loads each plugin's files from a folder with the plugin's name.
    private static func plugins(_ page: WebPage, host: String) -> [Tool] {
        let folder = "/wp-content/plugins/"
        return page.links.compactMap { link in
            guard isOwn(link.url, host: host), let r = link.url.range(of: folder) else { return nil }
            let rest = link.url[r.upperBound...], name = rest.prefix { $0 != "/" }
            guard !name.isEmpty, name.count < rest.count, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "-" || $0 == "_" }) else { return nil }
            return Tool(String(name), nil, .plugin, "It loads files from \(folder)")
        }
    }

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
