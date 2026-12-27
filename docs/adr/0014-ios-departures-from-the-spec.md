# 14. Where iOS departs from the spec

**Status:** accepted

Spec [ADR 0002](https://github.com/reconbot/blinkengraphs/blob/main/docs/adr/0002-platforms-may-depart-for-their-normal-use.md) lets a platform depart from a rule where its normal use calls for it. iOS measures only while the app is open (ADR 0004): a check-up opened when something is wrong, with most of every hour and day a Pause. This ADR lists the departures that follow; each entry names the spec rule it replaces and the vectors skipped. Probe stats, the Verdict, and Row fields and their merge stay on the spec.

| Departure | Spec rule replaced | Vectors skipped | State |
|---|---|---|---|
| Apple TV charts one Link at a time, with a Networks strip and Compare networks; iPhone and iPad measure one Link at a time (ADR 0035) | `history.md` Graph ranges: one line per Link by default | none | accepted by the owner after the prototype; code lands with the graph PR |
| No local Probes: the `cpu`, `memory`, `disk` and `net` members never run, and Settings doesn't list them. iOS shows an app none of them | `probe-group.md` Diagnostics: one member per role | none; the kit passes the Local vectors | follows the app's scope (`README.md`) |
| On Apple TV, Diagnostics' `via` stays `auto`. A Probe without `via`, Hop Traces and Public Addresses aside, also runs on every other active Link (ADR 0017); one with `via` runs on that Link alone (ADR 0034) | `probe-group.md` `via`; `probe.md` Parameters: one Link at a time | none | the Networks strip compares the Links, so there is no one adapter to pin |
| Each data SIM is its own Link: the Link's name is the interface plus CoreTelephony's data service identifier, and a data-SIM switch is a Link change. Only the data SIM is measured: iOS gives apps no supported way to pick the other line's interface ([forum 798519](https://developer.apple.com/forums/thread/798519)). Apps get no carrier name since iOS 16.4, so the person names each SIM in Settings; unnamed, it is "SIM 1" or "SIM 2" in identifier order | `CONTEXT.md` Link: an interface and its Gateway | none | two SIMs share one interface and have no Gateway, so two carriers' History and stats merged |
| A Hop Trace uses ICMP: `proto=tcp:<port>` is refused | `probe.md` Parameters: `proto` | none | no unprivileged way to read the ICMP errors of a TCP SYN |
| The latency graph draws one line per graphed Probe, in Section colors by slot, and fills under a line only when it is the one line shown | `tokens/README.md` The latency graph: drawn in `section.latency`; Style `fill-opacity` | none | the gping-style chart predates Themes; several fills hide each other |
| Corner radius is the Theme's times 3, capped at 28 pt; graph lines are a third wider | `tokens/README.md` Style: lengths in points | none | the tokens are sized for the desktop Panel's small cards |
| A line's newest point is drawn like the rest, though it can still change | `history.md` Drawing: a provisional point is marked as such | none | the owner found every mark tried on a moving line odd: a hollow ring, a dot with a gap, a solid dot ([ADR 0032](0032-graphs-stay-live-under-a-scroll.md)) |
| A Pause is a gray hairline on the graph's floor, and nothing before the first result is marked, so a new target starts clean | `history.md` Drawing: a Paused bucket is shaded | none | switching apps leaves a Pause each time, and the owner found the bands looked broken; the chart keeps one background |
| On iPhone and iPad the Path's provider is never a hop that hasn't answered | `path.md`: the ISP stop is the first lossy hop while the target loses | none | a silent router read as a provider losing 100% (ADR 0035) |
| iPhone and iPad keep History in memory and chart its last 15 minutes | `history.md`: Raw on disk within 10 s, Archives, Graph ranges | none; the kit passes them | the app is never open long enough for a baseline (ADR 0035) |
| iPhone and iPad measure one target beside Diagnostics, and its loss is a Finding only while no network fault explains it. A check that has never answered counts for nothing | `probe-group.md`: groups the person edits; `verdict.md`: only Diagnostics is judged | none | the target is the question the app is opened with (ADR 0035) |
| The internet is judged by two hosts, never the target, and works while either answers | `probe-group.md` Diagnostics: one Probe per Internet role, all Cloudflare's; `verdict.md`: a role reads its member | none; the rules read one Probe per role as before | with one host, its outage, or a network that blocks it, reads as no internet (ADR 0039) |
| Apple TV's first screen words the Verdict for someone who isn't technical, and leads with the nearest fault that explains the loss, where the Verdict leads with the most severe | `verdict.md`: headlines, most severe first | none; Details shows the Verdict | when the Wi-Fi loses, everything past the router does too, and the Verdict leads with the ISP (ADR 0036) |
| iPhone, iPad and Apple TV have a speed test on a button, which is no Probe and feeds no Verdict | none: the spec has no speed test | none | video needs speed that pings don't show (ADR 0037) |
| No Device Tests | `device-tests.md` | none | the owner found Debug had too many choices to know which to send, and one report now carries the crash reports too |

Considered and declined: drawing any bucket with measured time instead of the spec's half-Paused rule. The owner kept the spec's rule, so 7d and All show a short session as Paused.

Details: `docs/plan-spec-5.md`; the spec 10 rows, ADR 0019.
