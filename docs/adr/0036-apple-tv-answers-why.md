# 36. Apple TV opens on why the internet isn't working

**Status:** accepted; it replaces the first screen of [ADR 0023](0023-apple-tv-in-this-repo.md), which becomes Details. [ADR 0042](0042-apple-tv-one-page-one-target.md) replaces Details, the 15 minutes and the person's own Probes. Builds on [ADR 0035](0035-one-target-on-iphone.md).

The owner's case: a streaming app misbehaved, the children were upset, and the Wi-Fi was the suspect. The dashboard answered in the Verdict's terms, "Gateway OK, icmp://[2606:4700:4700::1111] losing 28%", to a room that wanted to know whose fault it was and what to do.

- **Cloudflare is checked; Settings changes it.** The screen asks nothing. The target of ADR 0035, with its checks, its judge and its Path, is a row in Settings that takes any name or address. A row of streaming services on the first screen was tried and dropped: their web addresses answering says nothing about the servers their video comes from.
- **The answer is a sentence, a reason and something to try.** `Answer` in `Target/` words what the Verdict and `TargetJudge` found; it measures and judges nothing new. The advice is Apple's for an Apple TV ([126311](https://support.apple.com/en-us/126311), [102346](https://support.apple.com/en-us/102346)).
- **The nearest fault that explains the loss leads.** When the Wi-Fi loses 28%, everything past the router loses 28% too. The Verdict then led with "ISP problem", until spec 15.0.1 judged loss past the Gateway (spec ADR 0013). `Answer` also compares pings to the router with pings through it: loss that is mostly on the way there is the Wi-Fi's, and the provider is named only for what is lost past the router. A router that ignores pings while traffic passes through it isn't blamed.
- **The Path and 15 minutes of graph share the screen**, because bad Wi-Fi comes and goes.
- **The person's Probes and History stay.** The target's checks run beside them as one more Probe Group. Details has the whole dashboard, the Verdict's steps and the target's checks.

Limits: loss and latency don't show speed, so a slow connection that loses nothing reads as working until the speed test is run ([ADR 0037](0037-a-speed-test-when-asked.md)). Any HTTP status counts as an answer from a site.
