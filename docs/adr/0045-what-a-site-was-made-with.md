# 45. Domain names what a website was made with

**Status:** accepted; adds a card to the Domain view of [ADR 0038](0038-the-target-has-three-views.md). iPhone and iPad only.

The owner wanted the target's HTML read for generator tags and evidence of frameworks and build tools, after a look at the tools that do this already.

- **The rules are our own,** in `BuiltWith.swift`. The large open list, [Wappalyzer's last open version](https://github.com/enthec/webappanalyzer), is GPL-3.0, and this repo is MIT. [httpx's detector](https://github.com/projectdiscovery/wappalyzergo) is MIT code that downloads that list, and [Nuclei's `tech-detect`](https://github.com/projectdiscovery/nuclei-templates) is titled "Wappalyzer Technology Detection", so neither is a way around it. [WhatWeb](https://github.com/urbanadventurer/WhatWeb) is GPL-2.0. Don't copy patterns from any of them: add a rule from the framework's own documentation, or from what a site made with it sends.
- **What those tools taught:** show the evidence, mark weak signs as only likely, let one finding bring another (Nuxt means Vue), and take a version where the mark carries one.
- **One request, and no scripts run.** WhatWeb's default is the same. Marks that only exist once a page's scripts have run are missed, so a finding is a floor and an empty card isn't proof of plain HTML.
- **Tags are read, not text searched.** Of some 170 sites fetched in December 2026, eight contained the word "lovable", most of them only writing about it. `WebPage` therefore parses tags in one pass, whose time grows only with the page's length, and looks at an inline script's first 256 characters: Next.js puts the page's text in scripts, and New Relic's agent carries a `webpackChunk` name of its own further in.
- **A generator tag the table doesn't know is shown as it is.** [HTML defines it](https://html.spec.whatwg.org/multipage/semantics.html#meta-generator) for this.
- **A file from another site makes its mark only likely,** since pages embed other companies' widgets.
- **Redirects are followed,** unlike in the request that tells the host, because `example.com` often only leads to `www.example.com`. The card names the host it read from when it differs.
- **webpack and Rspack** share the names of their files outside Next.js, so they are told as one.
- **A site can refuse the app.** Some answer 403 to anything but a browser. The card says so, and the app doesn't pretend to be one.
