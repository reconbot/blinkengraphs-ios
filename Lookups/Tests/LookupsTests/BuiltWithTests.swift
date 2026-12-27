import Foundation
import Testing
@testable import Lookups

@Suite struct BuiltWithTests {
    private func tools(_ html: String, _ headers: [String: String] = [:], cookies: [String] = [], host: String = "www.a.test") -> [BuiltWith.Tool] {
        BuiltWith(html: html.utf8, headers: headers, cookies: cookies, host: host).tools
    }

    private func names(_ html: String, _ headers: [String: String] = [:], cookies: [String] = []) -> [String] {
        tools(html, headers, cookies: cookies).map { ($0.sure ? "" : "~") + [$0.name, $0.version].compactMap { $0 }.joined(separator: " ") }
    }

    // As the sites named sent it in December 2026.
    @Test(arguments: [
        (#"<meta name="generator" content="WordPress 7.1.5" />"#, ["WordPress 7.1.5", "PHP"]),
        (#"<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />"#, ["Drupal 11", "PHP"]),
        (#"<meta name=generator content="mkdocs-1.6.1, mkdocs-material-9.8.3">"#, ["MkDocs 1.6.1", "Material for MkDocs 9.8.3"]),
        (#"<meta content="Webflow" name="generator"/>"#, ["Webflow"]),
        (#"<meta name="generator" content="Framer 3ee48c3">"#, ["Framer"]),
        (#"<meta name="generator" content="GitBook (9cb7e14)"/>"#, ["GitBook"]),
        (#"<meta name="generator" content="VitePress v2.0.0-alpha.21">"#, ["VitePress 2.0.0-alpha.21", "Vue", "Vite"]),
        (#"<meta name="generator" content="Elementor 4.4.2; features: e_font_icon_svg, additional; settings: css">"#, ["Elementor 4.4.2"]),
        (#"<meta name="generator" content="Discourse 2027.1.0-latest - https://github.com/discourse/discourse version 0251c">"#, ["Discourse 2027.1.0-latest"]),
        (#"<meta name="generator" content="Joomla! - Open Source Content Management">"#, ["Joomla", "PHP"]),
        (#"<meta name="generator" content="Somebody's Own CMS 3">"#, ["Somebody's Own CMS 3"]),
        (#"<meta name="generator" content="">"#, []),
    ])
    func generatorTags(html: String, expected: [String]) { #expect(names(html) == expected) }

    @Test func frameworksBringTheirParts() {
        #expect(names(#"<script src="/_next/static/chunks/turbopack-00669_q1z8o3u.js"></script>"#) == ["Next.js", "React", "Turbopack"])
        #expect(names(#"<script src="/_next/static/chunks/webpack-95fc1f1713249e81.js"></script>"#) == ["Next.js", "React", "webpack"])
        #expect(names(#"<link href="./_app/immutable/entry/start.CCL7xHps.js" rel="modulepreload">"#) == ["SvelteKit", "Svelte", "Vite"])
        #expect(names(#"<app-root ng-version="22.3.4"></app-root>"#) == ["Angular 22.3.4"])
        #expect(names("", ["x-powered-by": "Statamic"]) == ["Statamic", "Laravel", "PHP"])
        #expect(names(#"<script src="_framework/blazor.webassembly.js"></script>"#, ["x-powered-by": "ASP.NET"]) == ["Blazor", "ASP.NET", "ASP.NET Core"])
        #expect(names("<script>window.__reactRouterContext = {}</script>", ["powered-by": "Shopify, Oxygen, Hydrogen"]) == ["Shopify", "React Router", "Hydrogen", "React"])
    }

    @Test func writingAboutAToolIsNotUsingIt() {
        #expect(names(#"""
        <p>Set &lt;meta name="generator" content="WordPress 7"&gt; and load /wp-content/ or /_next/static/ with data-v-app.</p>
        <!-- see /_nuxt/ --><a href="https://b.test/wp-content/x.js">x</a><img alt="ng-version" src="/wp-content/a.png">
        <script type="application/json">window.__remixContext</script><title>__VIEWSTATE</title>
        """#).isEmpty)
        // New Relic's agent, well into its script.
        #expect(names("<script>" + String(repeating: "x", count: 300) + #"self["webpackChunk:NRBA"]=self.webpackChunk_a</script>"#).isEmpty)
    }

    @Test func anotherSitesFileMakesItOnlyLikely() {
        #expect(names(#"<script src="https://cdn.b.test/_nuxt/x.js"></script>"#) == ["~Nuxt", "~Vue"])
        #expect(names(#"<script src="//cdn.a.test/_nuxt/x.js"></script>"#) == ["Nuxt", "Vue"])
        // Something sure replaces the guess.
        #expect(names(#"<script src="https://cdn.b.test/_nuxt/x.js"></script><div id="__nuxt"></div>"#) == ["Nuxt", "Vue"])
    }

    @Test func versionsInAddresses() {
        #expect(names(#"<script src="/js/jquery-3.7.1.min.js"></script>"#) == ["jQuery 3.7.1"])
        #expect(names(#"<script src="/js/jquery.min.js?ver=3"></script>"#) == ["jQuery"])
        #expect(names(#"<script src="//cdn.jsdelivr.net/npm/docsify@5/dist/docsify.min.js"></script>"#) == ["Docsify 5"])
        // The number of a theme, not a version.
        #expect(names(#"<link rel="stylesheet" href="//www.a.test/cdn/shop/t/4159/assets/theme.css">"#) == ["Shopify"])
    }

    @Test func pluginsByTheirFolders() {
        let found = tools(#"""
        <meta name="generator" content="WordPress 7.1"><meta name="generator" content="Elementor 4.4.2">
        <script src="https://www.a.test/wp-content/plugins/elementor/a.js"></script><script src="/wp-content/plugins/weglot/b.js"></script>
        <script src="/wp-content/plugins/weglot/c.js"></script><script src="/wp-content/plugins/<b>/c.js"></script>
        <!-- This site is optimized with the Yoast SEO Premium plugin v27.3 (Yoast SEO v27.3) - https://yoast.com/ -->
        """#).filter { $0.kind == .plugin }
        #expect(found.map(\.name) == ["Elementor", "Yoast SEO Premium", "weglot"])
        #expect(found.map(\.version) == ["4.4.2", "27.3", nil])
    }

    @Test func tailwindAndItsLookalikes() {
        #expect(names("<style>/*! tailwindcss v4.1.18 | MIT License */</style>") == ["Tailwind CSS 4.1.18"])
        #expect(names(#"<p class="sm:a md:b lg:c xl:d sm:e md:f hover:g dark:h">"#) == ["~Tailwind CSS"])
        // Bootstrap 6 names its columns so.
        #expect(names(#"<p class="sm:a md:b lg:c xl:d sm:e md:f lg:g lg:h lg:i">"#).isEmpty)
    }

    @Test func viteNamesItsFiles() {
        #expect(names(#"<script type="module" crossorigin src="/assets/index-DsVsDXnX.js"></script>"#) == ["~Vite"])
        #expect(names(#"<script type="module" src="/assets/my-carousel.js"></script>"#).isEmpty)
        #expect(names(#"<script src="/assets/index-DsVsDXnX.js"></script>"#).isEmpty)
    }

    @Test func headersCookiesAndFields() {
        #expect(names("", ["x-powered-by": "PHP/8.4.2"]) == ["PHP 8.4.2"])
        #expect(names("", ["x-aspnet-version": "4.0.30319"]) == ["ASP.NET 4.0.30319"])
        #expect(names("", cookies: ["JSESSIONID"]) == ["Java"])
        #expect(names("", cookies: ["csrftoken"]) == ["~Django"])
        #expect(names(#"<input type="hidden" name="__VIEWSTATE" value="x">"#) == ["ASP.NET Web Forms", "ASP.NET"])
    }

    @Test func whatADeveloperLeftBehind() {
        #expect(tools(#"<script type="module" src="/@vite/client"></script>"#).map(\.kind) == [.leftover])
        #expect(names("<style>a{}\n/*# sourceMappingURL=a.css.map */</style>") == ["Source map"])
    }

    @Test func everyFindingSaysWhy() {
        #expect(tools(#"<div id="___gatsby"></div>"#) == [
            .init("Gatsby", nil, .framework, "An element named ___gatsby"), .init("React", nil, .framework, "Gatsby is built on it"),
            .init("webpack", nil, .build, "Gatsby is built on it"),
        ])
    }
}

@Suite struct WebPageTests {
    @Test func tagsAsBrowsersReadThem() {
        let page = WebPage(#"<SCRIPT SRC=/a.js async></SCRIPT><link rel='preload stylesheet' href = "/b.css"/><link rel=canonical href=/c><p data-x data-x=2 ID=y class=" m  n "><br/>"#.utf8)
        #expect(page.links == [.init(url: "/a.js"), .init(url: "/b.css")])
        #expect(page.attributes["data-x"] == "" && page.ids == ["y"] && page.classes == ["m", "n"])
        // A tag in a script is text.
        #expect(WebPage(#"<script>"<p id=a>"</script ><p id=b>"#.utf8).ids == ["b"])
    }

    @Test(arguments: ["<", "<a ", "<!--", "<script>", "<a b='", "<a =", "</", "<a b=", "<script></scrip", "\u{0}<é", "<style><"])
    func hostilePagesEnd(piece: String) {
        for text in [piece, String(repeating: piece, count: 100_000)] {
            let took = ContinuousClock().measure { _ = BuiltWith(html: text.utf8, headers: [:], cookies: [], host: "") }
            #expect(took < .seconds(10))
        }
    }
}
