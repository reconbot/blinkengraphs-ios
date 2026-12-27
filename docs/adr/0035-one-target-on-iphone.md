# 35. The iPhone and iPad app measures one target

**Status:** accepted; for iPhone and iPad it replaces [ADR 0016](0016-history-on-disk.md), the second Link of [ADR 0017](0017-every-active-link-measured.md), the Probe editor of [ADR 0019](0019-spec-10-probes-as-urls-on-the-shared-kit.md) and the flow chart of [ADR 0026](0026-the-verdict-as-a-flow-chart.md). Apple TV keeps all but the flow chart, which it never had, and has a target of its own since [ADR 0036](0036-apple-tv-answers-why.md).

The app is open for a minute when something is wrong, never long enough for a baseline, so a week of graphs, Probe lists and per-graph settings earned little. The owner's description of what it is for: a graphical version of the command line, with better defaults, a Verdict and a Path.

- **One target, in a text box at the top.** It starts as Cloudflare. A name, an address, `host:port` or a pasted link all work; a link's path, query and user are dropped, since they may be private and no check needs them. Tapped, the box becomes a search with Cancel beside it, and a list drops over the dimmed measurements: Cloudflare, Google and the router as tiles, then what was typed before. The three aren't text, so picking another never starts by editing the word "Cloudflare".
- **Every check is shown.** Ping, HTTPS and DNS run against any target, and a TCP port when one is given. One that has never answered reads "no answer yet" and keeps trying. Hiding it would hide what a bad network caused; counting it as loss would blame a host for a service it doesn't run. It counts once it has answered since the app opened.
- **The network is judged by other hosts.** The Verdict still judges it by hosts known to answer, so its rules and vectors are untouched; which hosts is [ADR 0039](0039-the-internet-is-judged-by-two-hosts.md). The target's checks run beside them as one Probe Group.
- **The target is blamed last.** Its loss is a Finding only while no network fault explains it, with the spec's thresholds and Settling. A target on the local network isn't excused by a fault past the router. With nothing answered yet, the Verdict says that instead of "All clear".
- **The Verdict opens into a list.** The owner found the flow chart didn't work and still wanted every step. The list (`VerdictList`) is made from the kit's walk, so it can't disagree with the Verdict, but asks each thing once: rules that read the same numbers share a row (the router's two; unreachable and provider loss), and "measuring" shows only while there is nothing to judge. The target's own row comes last.
- **The Verdict speaks plainly.** No address or URL in a headline, and "Taking measurements" until there is a result. "One host is losing, another is fine" speaks of a reference, never the target, so it is dropped and doesn't excuse the target.
- **The Latency graph shows five minutes** and scrolls back through the rest.
- **15 minutes, in memory.** No History is written, and the first launch of this version deletes what earlier ones kept.
- **One connection at a time.** Advanced picks the default route, Wi-Fi, cellular or Ethernet, the interval, the IP version and which checks run.
- **One card for the connection, Public Address:** Wi-Fi or cellular, and the IPv4 and IPv6 addresses the internet sees. A missing address says whether the network doesn't support it or the lookup failed. The router, DNS server and sign-in rows went: the Path and the Verdict's steps have them.
- **The provider is a hop that answers.** The spec's rule can pick a silent router, 100% lost, while the target loses a little; hops that never answered are left out before it runs. The router and the provider keep their rows while nothing is measured, so the graph below doesn't jump when they arrive.
- **Settings holds the look and Debug** (one report, with any crash reports in it), behind a button at the bottom right.

`Target/` is a Swift package with no UI, so its rules are tested on Linux: what counts as a target, the Probes it takes, how they stand, and who is to blame.

Limits: HTTPS needs a certificate iOS trusts, so a router or NAS with its own reads "no answer yet"; `http://` or a TCP port checks it. The Public Address isn't looked up on a pinned connection.
