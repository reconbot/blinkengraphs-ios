# 39. The internet is judged by two hosts, never the target

**Status:** accepted; it changes how [ADR 0035](0035-one-target-on-iphone.md) and [ADR 0036](0036-apple-tv-answers-why.md) judge the network.

"Internet works" asked Cloudflare alone. With Cloudflare down or blocked it reported a fault while the target answered, and with Cloudflare as the target, the default, one host was both the question and the evidence.

- **Two references, one answering is enough.** The first two of Cloudflare, Quad9 and OpenDNS that aren't the target. Three candidates, so that two are left whichever is the target. The Verdict reads, for each Internet role, the reference losing least (kit ADR 0013).
- **The target has its own judge, Cloudflare included.** Its loss is its own fault while a reference answers.
- **The Verdict's list names them** and says they aren't the target, since nobody typed them.
- **Not Google:** the owner preferred another. Quad9 is a non-profit; OpenDNS is Cisco's. Both answer an HTTPS `HEAD` with a certificate for their address, checked from a GitHub runner on 2026-12-26: Quad9 with 505, since it [ended HTTP/1.1](https://quad9.net/news/blog/doh-http-1-1-retirement/) for DNS queries, and OpenDNS with 501. Any status is an answer (spec `probe.md`).
- **On Apple TV** a Diagnostics member the person pointed at another host stays a reference, beside the first of ours, and one they switched off has none.

Limits: Quad9's manager calls pinging public resolvers ["tolerated, but not encouraged"](https://seclists.org/nanog/2022/Feb/110). If either host starts dropping pings, the other and HTTPS still answer. With both references blocked and the target answering, the Verdict still blames the provider. The sign-in check and the public address still ask Cloudflare.
