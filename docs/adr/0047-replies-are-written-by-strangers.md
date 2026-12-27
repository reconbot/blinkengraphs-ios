# 47. Replies are written by strangers

**Status:** accepted; bounds what [ADR 0038](0038-the-target-has-three-views.md) and [ADR 0041](0041-services-on-common-ports.md) read.

The owner asked for hostile replies to everything the app looks up. Whoever runs the target writes its DNS records, headers, policies, certificates and greetings, and none of it may stop the app, stall it, fill its memory or mislead the person reading.

- **Everything has a size.** A file is read as it arrives and dropped past 1 MB (64 KB for an MTA-STS policy), a DNS name stops at 255 bytes ([RFC 1035 section 2.3.4](https://www.rfc-editor.org/rfc/rfc1035#section-2.3.4)), and a service is listened to for 8 seconds in all, since a byte every so often never goes quiet.
- **Web replies are read by `Web`**, over Network.framework, with 64 KB for the headers. `URLSession` has no limit on those. It asks for HTTP/1.1 and no compression, and follows redirects itself. The speed test keeps `URLSession`: its server is Cloudflare's.
- **Only so many servers are contacted.** One reply can name thousands, and each is a connection: 32 name servers and 32 mail servers, 8 published sending servers of each kind.
- **Text is made fit to draw** (`printable`, `tidy`): control characters, right-to-left overrides and zero-width characters go, accents stack four high at most, and length is counted in scalars, because one Character can hold a megabyte. A record is drawn on one line, and other text on 40 at most. `CheckRow`, `FactRow`, `EvidenceRow` and `LookupHeadline` do it for whatever they are given.
- **A list draws 24 rows** and says how many more there are. The TXT card draws 100 and a button shows the next 100, because the owner wanted every record in reach: of 6,000 popular domains, 818 have over 24 and 14 over 100 (December 2026).
- **`Fuzz/` looks for the next one.** [libFuzzer](https://llvm.org/docs/LibFuzzer.html) with AddressSanitizer changes good replies at random, led by the code they reach. It fails on a trap, on ten seconds spent, and on text too long to show. `scripts/fuzz.sh` runs it on Linux, and CI does for a minute when `Lookups/` changes. A finding becomes a test in `HostileTests`.
- **The sockets are tried against hostile servers on loopback** (`.github/diagnostics/hostile`), on macOS since they need Apple's frameworks. CI does when one of them changes. Each server is tried in a process of its own, and memory is read again after the app has given up, since a connection can outlive its request.
- **The screens are drawn full of it.** The `hostile` Demo (`Hostile.swift`) answers every lookup with the longest, tallest, widest and most backward text the readers let through. CI draws each of the views from top to bottom with the other screenshots, and prints how long each screenful took.
- **Not covered:** Apple's own readers. Linux has another `XMLParser`, which stops on names that aren't UTF-8, so the fuzzer skips those.
