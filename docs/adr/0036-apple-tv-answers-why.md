# 36. Apple TV opens on why the internet isn't working

**Status:** accepted; it replaces the first screen of [ADR 0023](0023-apple-tv-in-this-repo.md), which becomes Details. Builds on [ADR 0035](0035-one-target-on-iphone.md).

The owner's case: a streaming app misbehaved, the children were upset, and the Wi-Fi was the suspect. The dashboard answered in the Verdict's terms, "Gateway OK, icmp://[2606:4700:4700::1111] losing 28%", to a room that wanted to know whose fault it was and what to do.

- **One question, as buttons.** "What isn't working?" offers everything (Cloudflare), four streaming services, and Other for any name or address, since typing with a remote is slow. A choice becomes the target of ADR 0035, with its checks, its judge and its Path.
- **The answer is a sentence, a reason and something to try.** `Answer` in `Target/` words what the Verdict and `TargetJudge` found; it measures and judges nothing new. The advice is Apple's for an Apple TV ([126311](https://support.apple.com/en-us/126311), [102346](https://support.apple.com/en-us/102346)).
- **The nearest fault that explains the loss leads.** The Verdict puts the most severe Finding first. When the Wi-Fi loses 28%, everything past the router loses 28% too, and the Verdict leads with "ISP problem". `Answer` compares pings to the router with pings through it: loss that is mostly on the way there is the Wi-Fi's, and the provider is named only for what is lost past the router. A router that ignores pings while traffic passes through it isn't blamed.
- **The Path and 15 minutes of graph share the screen**, because bad Wi-Fi comes and goes.
- **The person's Probes and History stay.** The target's checks run beside them as one more Probe Group. Details has the whole dashboard, the Verdict's steps and the target's checks.
- **The choice isn't kept.** It lasts until the app closes, or 30 minutes: a TV can be left on for days, and a service shouldn't be asked every second because of one bad evening.

Limits: it doesn't measure speed, so a slow connection that loses nothing reads as working, and the screen says so. The service checked is its web address, not the servers its video comes from, and any HTTP status counts as an answer. So it can't see a provider slowing one service down.

**fast.com isn't built in.** It tests against Netflix's own servers, but has no published API: its engineer [answered "not at the moment"](https://ripe74.ripe.net/presentations/105-Ripe74-Fast.com-1.pdf) on embedding it, unofficial clients copy a token out of the site's code, and Netflix's [terms](https://help.netflix.com/legal/termsofuse) forbid automated access to its service. With all fine and Netflix picked, the screen suggests opening it on a phone instead.
