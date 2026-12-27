<p align="center"><img src="https://raw.githubusercontent.com/reconbot/blinkengraphs/main/brand/icon.svg" width="96" height="96" alt="blinkengraphs icon: three bars in blue, green and light blue"></p>

<h1 align="center">blinkengraphs for iPhone, iPad and Apple TV</h1>

<p align="center"><strong>Is it your Wi-Fi, your internet provider, or the site you're trying to reach?</strong></p>

<p align="center"><a href="https://github.com/reconbot/blinkengraphs-ios/releases/latest"><b>Download</b></a> · <a href="#install">Install</a> · <a href="#apple-tv">Apple TV</a> · <a href="PRIVACY.md">Privacy</a> · <a href="https://github.com/reconbot/blinkengraphs#download">Windows and Mac</a></p>

Type a site or an address, or leave it on Cloudflare. blinkengraphs checks it every second, checks your router and provider beside it, and says in plain words where the connection is failing.

The same box looks up the site's domain and email: the companies that run its website, address, DNS and mail, what the website was made with, registration, name servers, DNS records with every TXT record, SPF, DMARC, DKIM, the brand logo (BIMI) and its certificate, and whether its mail servers answer. **Services** tries common ports and names the software behind the open ones.

<p align="center">
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/isp-loss-dark-top.png" width="230" alt="An ISP problem, with the path from iPhone to Cloudflare colored by loss">
  &nbsp;
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/captive-dark-top.png" width="230" alt="Sign-in page is blocking the internet, with a Sign in button">
  &nbsp;
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/hops-read-wifi-dark.png" width="230" alt="A graph for each router between the phone and the internet">
</p>

<p align="center"><sub>Left to right: a fault at the internet provider, Wi-Fi waiting for a sign-in, and each router on the way.</sub></p>

Inspired by [gping](https://github.com/orf/gping) and [mtr](https://www.bitwizard.nl/mtr/).

## Install

blinkengraphs isn't on the App Store yet ([ADR 0003](docs/adr/0003-sideload-first.md)), so installing it takes a computer and a few minutes. It needs iOS or iPadOS 18 or later.

1. Set up [AltStore](https://altstore.io) or [Sideloadly](https://sideloadly.io) on your computer. Either one signs the app with your own Apple ID.
2. Download [`blinkengraphs-unsigned.ipa`](https://github.com/reconbot/blinkengraphs-ios/releases/latest/download/blinkengraphs-unsigned.ipa) from the [latest release](https://github.com/reconbot/blinkengraphs-ios/releases/latest) and open it with that tool.
3. Allow **Local Network** access when iOS asks, so the app can check your router.

An app installed this way expires after 7 days unless the tool refreshes it ([AltStore's explanation](https://faq.altstore.io/altstore-classic/your-altstore)). To skip the tools, [build it with Xcode](#building). The rolling [`main-latest`](https://github.com/reconbot/blinkengraphs-ios/releases/tag/main-latest) prerelease carries the newest build.

## Apple TV

<p align="center"><img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/tv-wifi-loss-dark.png" width="640" alt="Apple TV saying the Wi-Fi is dropping data, what to try, the path and 15 minutes of latency"></p>

On Apple TV (tvOS 18 or later) the app answers one question: why isn't the internet working? It says whether the fault is your Wi-Fi, your provider or the site, how it can tell, and what to try, with the path and the last 15 minutes beside it ([ADR 0036](docs/adr/0036-apple-tv-answers-why.md)). **Test speed** downloads from Cloudflare and uploads to it, for up to 8 seconds each, and says whether that is enough for video ([ADR 0037](docs/adr/0037-a-speed-test-when-asked.md)). It checks Cloudflare unless you set another target in Settings.

Details holds everything measured on the network the TV is on, Ethernet or Wi-Fi ([ADR 0023](docs/adr/0023-apple-tv-in-this-repo.md)): the Verdict and its steps, the latency chart, Networks, your Probes and Hop Traces. Settings → Display → Keep the screen on holds off the screen saver. It keeps up to a year of history on the TV, with graphs from 1 minute to all of it. Probes are edited in Settings with the remote; a long press on one of your Probes moves or deletes it. Apple TV has no Local Network Privacy, cellular, reports or Theme import. There is no Apple TV download yet: build it from source below, choosing your Apple TV as the run destination.

## What it shows

- **Target:** any host name, address, `host:port` or pasted link, in the box at the top. Recent targets, Cloudflare, Google and your router are one tap away ([ADR 0035](docs/adr/0035-one-target-on-iphone.md)).
- **Verdict:** names the fault, following the spec's rules: LAN or Wi-Fi, ISP, IPv4 or IPv6 broken, DNS, ping filtering, a VPN or its exit, a captive portal, or no network at all. When your network is fine and the target isn't, it says so. Tap it for every step it checked, in order, and what each one read.
- **Path:** your phone, your router, your provider and the target, each with its latency and loss.
- **Checks:** ping and HTTPS over IPv4 and IPv6, DNS, and a TCP port if you give one, on one graph of the last 5 minutes that scrolls back through 15. A check that has never answered says "no answer yet" and keeps trying; it counts only once it has answered.
- **Services:** a button tries 40 common ports on the target, such as web, mail, SSH, file sharing and databases, and names what answers: "OpenSSH 9.6p1", "Proxmox Virtual Environment". It warns about Telnet, and about a Redis or MQTT server that needs no password ([ADR 0041](docs/adr/0041-services-on-common-ports.md)).
- **Advanced:** which connection to use (automatic, Wi-Fi or cellular), how often to check, the IP version, and which checks run.
- **Public Address:** Wi-Fi or cellular, and the IPv4 and IPv6 addresses the internet sees. If one is missing, it says whether the network doesn't support it or the lookup failed. A DNS and an HTTPS lookup are compared, and you are told when they disagree.
- **Hop Trace:** mtr-style, to the target, with router names, a latency graph per hop that shows where a spike began, and each run of silent hops folded into one line.
- **Siri:** "Check the network with blinkengraphs" says the Verdict without opening the app. With the app closed it measures for about 8 s first ([ADR 0024](docs/adr/0024-verdict-live-activity-and-siri.md)).
- **Reports:** Settings → Debug shares one plain-text report for a bug, with any crash reports in it and, if you choose, addresses and names hidden.
- **Themes:** blinkengraphs and the spec's eleven others, as a Light Theme and a Dark Theme, or your own Theme file.

| | | |
|---|---|---|
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/wifi-light-top.png" width="220" alt="All clear on Wi-Fi"><br>All clear on Wi-Fi | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/cellular-light-top.png" width="220" alt="On 5G"><br>On 5G | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/vpn-dark-top.png" width="220" alt="Through a VPN"><br>Through a VPN |
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/offline-dark-top.png" width="220" alt="Offline"><br>Offline | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/theme-synthwave-84.png" width="220" alt="SynthWave '84 Theme"><br>SynthWave '84 Theme | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/settings-dark.png" width="220" alt="Settings"><br>Settings |

Screenshots are rendered by CI from demo data on every change to `main`.

## Settings

- **Appearance:** System, Light or Dark. **Light Theme** and **Dark Theme** pick the colors and graph style for each.
- **Debug:** one report to share.
- **Reset** clears the target, the recent ones and Advanced; on Apple TV, your Probes too.
- **Apple TV** also has Probes, where each check is a URL such as `icmp://1.1.1.1` or `trace://example.com` ([ADR 0019](docs/adr/0019-spec-10-probes-as-urls-on-the-shared-kit.md)), and what the graph and card values show.

## Limits

- Measures only while the app is open: no widget, no Live Activity ([ADR 0004](docs/adr/0004-foreground-only.md)).
- On iPhone and iPad, results stay in memory and are gone when the app closes.
- HTTPS needs a certificate iOS trusts. A router or NAS that signs its own reads "no answer yet"; check it with `http://` or a TCP port.
- No system-wide CPU or memory: iOS doesn't expose them to apps.
- After launch or a return to the app, measurements resume after a 2 s settle, and the Verdict reads "Taking measurements" until the first result. After a network change, Probes wait for the route to hold for 1 s, so a Wi-Fi to cellular switch isn't recorded as loss ([ADR 0013](docs/adr/0013-probes-wait-for-the-path-to-settle.md), [ADR 0015](docs/adr/0015-history-follows-spec-5.md)).
- iOS Local Network Privacy asks before the app sends TCP, HTTPS or DNS to the Gateway; if you decline, those Probes show as `denied`, never as loss. ICMP isn't gated, and you can change the choice in Settings > Privacy & Security > Local Network ([research](docs/research/local-network-privacy.md)).

## Network traffic

Besides your target, and on Apple TV your own Probes, the app contacts only these hosts. The Diagnostics and Public Address ones come from the spec's [`defaults.json`](https://github.com/reconbot/blinkengraphs/blob/main/defaults.json), and the ones that show whether the internet works from [ADR 0039](docs/adr/0039-the-internet-is-judged-by-two-hosts.md):

| Host | Why |
|---|---|
| `1.1.1.1`, `2606:4700:4700::1111` | Diagnostics: ping, an HTTPS HEAD, a DNS query and a Hop Trace |
| `8.8.8.8`, `2001:4860:4860::8888` (Google) | Whether the internet works, beside Cloudflare: ping and an HTTPS HEAD. The target is never one of the hosts that decide |
| `cp.cloudflare.com` | Captive portal check: a plain-HTTP GET that a sign-in page intercepts |
| `ns3.cloudflare.com` | Public Address: a TXT query for `whoami.cloudflare.com` |
| `ipv4.icanhazip.com`, `ipv6.icanhazip.com` | Public Address over HTTPS, to compare with the DNS answer |
| `speed.cloudflare.com` | The speed test, only when you press Test speed: up to 200 MB down and 100 MB up |
| `1.1.1.1` and `8.8.8.8` | Domain view, on iPhone and iPad: DNS queries for the target, to compare with its own name servers, and for DNSSEC |
| `data.iana.org`, and the registries it names for the domain and the address | iPhone and iPad: registration details, and who runs the target's address, over RDAP |
| The target's web server, and where it redirects to | Domain view: a request for the front page's headers and one for the page, to tell who hosts the site and what it was made with |
| `mta-sts.` and the domain | Email view: its mail encryption policy, where it publishes one |
| The web servers a domain's BIMI record names, and the revocation lists of the certificate's issuer | Email view: the brand logo and its certificate, where the domain publishes them |
| The domain's name servers and mail servers, and Microsoft's or Google's sending server where the domain uses their mail | Domain and Email views: DNS queries, and a mail connection that ends before a password or message |
| `route1.mx.cloudflare.net` | Email view: a mail server known to be up, tried only when none of the domain's answers |
| Your DNS resolver | Name lookups for the target and Probes, the records the Domain and Email views show, System DNS (a random name under `microsoft.com`), and reverse DNS for Hop names |

There is no analytics or account. MetricKit crash and hang reports stay on the device until you share them from Settings. TestFlight builds also send Apple's crash and usage data to the developer. The [privacy policy](PRIVACY.md) covers all of it.

## Repositories

| Repo | Contents |
|---|---|
| [blinkengraphs](https://github.com/reconbot/blinkengraphs) | Start here: what it is, downloads, and the shared spec |
| [blinkengraphs-win](https://github.com/reconbot/blinkengraphs-win) | Windows 11 app and command line (Rust) |
| [blinkengraphs-linux](https://github.com/reconbot/blinkengraphs-linux) | Linux command line (Rust) |
| [blinkengraphs-mac](https://github.com/reconbot/blinkengraphs-mac) | macOS menu bar app and command line (Swift) |
| [blinkengraphs-ios](https://github.com/reconbot/blinkengraphs-ios) | iPhone, iPad and Apple TV app (Swift) |
| [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit) | Swift package the Apple apps share |
| [blinkengraphs-rs](https://github.com/reconbot/blinkengraphs-rs) | Rust crates the Windows and Linux programs share |

## Building

The vocabulary, Verdict rules, test vectors and design tokens come from the [spec](https://github.com/reconbot/blinkengraphs). The rules code is [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit), shared with the Mac app; CI runs the spec's vectors against it.

Needs Xcode 26 or later (CI and releases use Xcode 27, [ADR 0033](docs/adr/0033-build-with-xcode-27.md)) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
git clone --recurse-submodules https://github.com/reconbot/blinkengraphs-ios
cd blinkengraphs-ios
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set your team and bundle ID prefix
xcodegen generate
open Blinkengraphs.xcodeproj
```

To run on an Apple TV, pair it with Xcode (Settings → Remotes and Devices → Remote App and Devices on the TV, then Window → Devices and Simulators in Xcode) and pick it as the run destination.

The rules engine is the kit, a plain Swift package. This runs its tests, at the version `project.yml` pins, against the pinned spec's vectors, anywhere Swift runs, Linux included:

```bash
scripts/kit-vectors.sh
```

| Path | Contents |
|---|---|
| `spec/` | The spec, pinned to a release tag as a git submodule |
| `defaults.override.json` | This platform's overrides of the spec's shared defaults |
| `App/` | The SwiftUI app: probing and UI |
| `Target/` | The target, its checks and its part in the Verdict, and Apple TV's answer, tested on Linux |
| `Lookups/` | What DNS, registration, mail and service replies mean, tested on Linux |
| `project.yml` | XcodeGen project spec; the `.xcodeproj` is generated |
| `docs/adr/` | Decisions |

## License

[MIT](LICENSE). Service names come from [Recog](https://github.com/rapid7/recog), under its [BSD license](Lookups/Sources/Lookups/Resources/recog-license.txt).
