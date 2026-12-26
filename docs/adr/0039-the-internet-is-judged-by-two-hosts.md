# 39. The internet is judged by two hosts, never the target

**Status:** accepted; it changes how [ADR 0035](0035-one-target-on-iphone.md) and [ADR 0036](0036-apple-tv-answers-why.md) judge the network.

"Internet works" asked Cloudflare alone. With Cloudflare down or blocked it reported a fault while the target answered, and with Cloudflare as the target, the default, one host was both the question and the evidence.

- **Two references, one answering is enough:** Cloudflare and Google, without the target. With either as the target, the other decides alone. The Verdict reads, for each Internet role, the reference losing least (kit ADR 0013).
- **Google is pinged too**, so a network that blocks ping still shows with Cloudflare as the target. Google [doesn't block pings](https://developers.google.com/speed/public-dns/docs/troubleshooting) to these addresses but may slow them, and its FAQ says its services ["are not designed as ICMP network testing services"](https://seclists.org/nanog/2022/Feb/35) (quoted in 2022; the page itself wasn't read).
- **The target has its own judge, Cloudflare included.** Its loss is its own fault while a reference answers.
- **The Verdict's list names them** and says they aren't the target, since nobody typed them.
- **Why Google, by its policy** (read 2026-12-26): its [DNS service](https://developers.google.com/speed/public-dns/privacy) uses no personal information for ads, doesn't tie it to other Google services except for abuse, and deletes IP addresses in 24 to 48 hours. That policy describes DNS queries and not pings or an HTTPS `HEAD` to the same addresses. They carry no cookie or identifier.
- **Not Quad9:** its manager calls pinging public resolvers ["tolerated, but not encouraged"](https://seclists.org/nanog/2022/Feb/110). **Not OpenDNS:** only [Cisco's general policy](https://www.cisco.com/c/en_id/about/legal/privacy-full.html) covers it, with no fixed retention and disclosure to partners for their marketing.
- **On Apple TV** a Diagnostics member the person pointed at another host stays a reference, beside the first of ours, and one they switched off has none.

Limits: with the references blocked and the target answering, the Verdict still blames the provider; with Cloudflare as the target, a network that blocks Google is enough. If Google drops pings while its HTTPS answers, that reads as "ICMP blocked". The sign-in check and the public address still ask Cloudflare.
