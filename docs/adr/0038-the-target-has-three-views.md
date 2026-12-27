# 38. The target has three views: Connection, Domain and Email

**Status:** accepted; builds on [ADR 0035](0035-one-target-on-iphone.md). iPhone and iPad only.

The owner wanted diagnostics about the target itself, not the way to it, with [MXToolbox](https://mxtoolbox.com) as the model: forward and reverse DNS, registration, name servers, SPF, DMARC, DKIM, the mail servers and a speed test.

- **Three views under the one target box, not a tab bar.** Every lookup is about the same target, so it is typed once. Each view opens with one line, as the Connection opens with the Verdict.
- **The target's addresses are on the Connection view**: its aliases, every address, each one's reverse name, and which ones the checks go to. A name with several addresses is measured at one per IP version.
- **Lookups run once, when their view is opened** for a target, and again when pulled down. They take no part in the Verdict.
- **Silence is never read as absence.** A lookup that went unanswered says so; "No record" needs an answer.
- **Registration is RDAP only**, from the registry [IANA lists](https://data.iana.org/rdap/dns.json). The owner chose to leave whois out. IANA lists no server for .io, .de, .us or .co (December 2026), and the app says so. The registrant is not shown.
- **Name servers are asked directly** for the zone's SOA over UDP, and shown with what they said. The only warning is a registration whose name servers don't match the NS records, by the owner's choice: a silent server may only be out of this network's reach.
- **TXT sets are read whole from the domain's name servers, over TCP.** 5.2.0 showed 7 of a domain's 14 TXT records and called its SPF record missing. A resolver on the way can cut a long set to one 512-byte datagram without setting the truncated flag, and dnssd then reports the part as everything; with the flag set it retries over TCP and delivers all of it (both reproduced on macOS 27 with a fake resolver). The system's answer stands where those servers can't be reached or where it holds records they don't, as on a network that answers for a domain itself. Behind such a resolver with outgoing TCP port 53 blocked, a set can still be cut.
- **SPF is checked against [RFC 7208](https://www.rfc-editor.org/rfc/rfc7208.html), and tested with its [test suite](https://github.com/sdgathman/pyspf/blob/master/test/rfc7208-tests.yml)** (BSD license, converted to JSON in `Lookups/Tests/LookupsTests/RFC7208/`). What makes receivers return an error (syntax, over 10 lookups, over 2 that find nothing, an `mx` with over 10 servers, a bad include) leads the headline as broken. What only misleads (`ptr`, terms after `all`, an include listed twice, the retired SPF record type) is a warning in the card. The app reads the record without a sender, so it assumes one that no term matches: every lookup counts, and terms with macros are checked for syntax only.
- **Sending is tested over TLS, on 465 and then 587** ([RFC 8314](https://www.rfc-editor.org/rfc/rfc8314.html)), up to where a password would be sent. The server is seldom the MX. It is the one the domain publishes in SRV records, else the one Microsoft or Google documents for its customers, else a guess at `smtp.` and `mail.`. A guess that fails is "not found", never a fault.
- **Receiving is tested on port 25**, the only port mail between servers uses. Many networks block it, so when no MX answers, the app tries a mail server known to be up (Cloudflare Email Routing's). If that is silent too, the network is named, not the domain.
- **DKIM selectors can't be listed**, so common ones are tried and one can be typed. Finding none is not a fault. A made-up selector is asked first, since a wildcard record would answer for every one.
- **DMARC follows [RFC 9989](https://datatracker.ietf.org/doc/rfc9989/)**, which walks up the DNS tree and needs no Public Suffix List.

`Lookups/` is a Swift package with no UI and no sockets, so what the records mean is tested on Linux. `LookupSockets` sends. Mail runs over `URLSessionStreamTask`, since [Network.framework can't start TLS on an open connection](https://developer.apple.com/forums/thread/109149). Its handlers can run twice: a read that times out calls back, and cancelling the task then calls back again (seen on macOS 2026-12-27, and as a crash in 5.2.0). So its `async` methods aren't used, and each step takes only the first answer.

Sending servers are tried together, and one conversation has 8 s in all. In turn, a domain with no published server held the view on "Connecting…" for half a minute.

Limits: lookups leave by the default route, whatever connection Advanced names. Blocklists aren't checked. A zone larger than a datagram's SOA answer isn't retried over TCP.
