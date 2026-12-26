<p align="center"><img src="https://raw.githubusercontent.com/reconbot/blinkengraphs/main/brand/icon.svg" width="96" height="96" alt="blinkengraphs icon: three bars in blue, green and light blue"></p>

<h1 align="center">blinkengraphs for iPhone, iPad and Apple TV</h1>

<p align="center"><strong>Is it your Wi-Fi, your internet provider, or the site you're trying to reach?</strong></p>

<p align="center"><a href="https://github.com/reconbot/blinkengraphs-ios/releases/latest"><b>Download</b></a> · <a href="#install">Install</a> · <a href="#apple-tv">Apple TV</a> · <a href="PRIVACY.md">Privacy</a> · <a href="https://github.com/reconbot/blinkengraphs#download">Windows and Mac</a></p>

Open blinkengraphs when the internet misbehaves. It checks your router, your provider and the wider internet every second, and says in plain words where the connection is failing.

<p align="center">
  <img align="top" src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/isp-loss-dark-top.png" width="230" alt="Gateway OK, losing 28%: ISP problem, with the path from iPhone to internet colored by loss">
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

<p align="center"><img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/tv-isp-loss-dark-top.png" width="640" alt="Apple TV during a provider fault: the Verdict, the path, latency, networks and public address"></p>

The same app runs on Apple TV (tvOS 18 or later), over Ethernet or Wi-Fi, to diagnose the network the TV is on ([ADR 0023](docs/adr/0023-apple-tv-in-this-repo.md)). The first screen holds the Verdict, the latency chart and Networks, so it can be left up as a monitor; Settings → Display → Keep the screen on holds off the screen saver. Probes are edited in Settings with the remote; a long press on one of your Probes moves or deletes it. Apple TV has no Local Network Privacy, cellular, Report menu or Theme import. There is no Apple TV download yet: build it from source below, choosing your Apple TV as the run destination.

## What it shows

- **Verdict:** names the fault, following the spec's rules: LAN or Wi-Fi, ISP, IPv4 or IPv6 broken, DNS, a remote host, ping filtering, a VPN or its exit, a captive portal, or no network at all. It says "All clear" only once a Probe has reported since the app opened, resumed or changed network; before that it says "Resuming measurements" or "Checking the network". Tap it for a flow chart of how it was reached; tap a step for the Probes it read ([ADR 0026](docs/adr/0026-the-verdict-as-a-flow-chart.md)).
- **Networks:** every network the phone is on, each judged on its own: the one carrying your traffic first, then Wi-Fi or cellular beside it. Tap one to chart it ([ADR 0017](docs/adr/0017-every-active-link-measured.md)).
- **Latency:** a gping-style chart with one line per graphed Probe (the Gateway, and Cloudflare by ping and HTTPS over IPv4 and IPv6) and a loss strip, or Compare networks: one Probe on every network. Ranges are 1m, 15m, 1h, 24h, 7d and All, and each point shows p95 by default. Time the app was closed is shaded as Paused.
- **Probes:** ping, HTTPS, TCP and DNS, one card per host with sparklines. A Probe that sent nothing says why: denied by Local Network Privacy, no address, or no route.
- **Hop Trace:** mtr-style, on your current connection or one you pick, with router names, a latency graph per hop that shows where a spike began, and each run of silent hops folded into one line.
- **Public Address:** your IPv4 and IPv6 as the internet sees them, from a DNS and an HTTPS lookup, flagged when the two disagree.
- **Siri:** "Check the network with blinkengraphs" says the Verdict without opening the app. With the app closed it measures for about 8 s first ([ADR 0024](docs/adr/0024-verdict-live-activity-and-siri.md)).
- **Device tests:** Settings → Device tests records real use for a report you copy and paste back ([ADR 0025](docs/adr/0025-device-tests.md)).
- **Reports:** copy or share a plain-text report, optionally redacted, for bug reports.
- **Themes:** blinkengraphs and the spec's eleven others, as a Light Theme and a Dark Theme, or your own Theme file.

| | | |
|---|---|---|
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/wifi-light-top.png" width="220" alt="All clear on Wi-Fi"><br>All clear on Wi-Fi | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/cellular-light-top.png" width="220" alt="On 5G"><br>On 5G | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/vpn-dark-top.png" width="220" alt="Through a VPN"><br>Through a VPN |
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/offline-dark-top.png" width="220" alt="Offline"><br>Offline | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/theme-synthwave-84.png" width="220" alt="SynthWave '84 Theme"><br>SynthWave '84 Theme | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/settings-dark.png" width="220" alt="Settings"><br>Settings |

Screenshots are rendered by CI from demo data on every change to `main`.

## Settings

- **Probes:** a Probe is a URL, such as `icmp://1.1.1.1`, `tcp://example.com:443`, `dns://9.9.9.9`, `https://example.com/` or `trace://example.com`. Diagnostics holds the Probes the Verdict reads: each can be changed or switched off, not removed, and switching Diagnostics off leaves no Verdict. Your own Probes go in the Default group ([ADR 0019](docs/adr/0019-spec-10-probes-as-urls-on-the-shared-kit.md)). Reset returns to the spec's defaults.
- **Graph values** and **Card values:** p50, p95, p99, average or maximum, for the graph lines and the latency on each card. The Verdict and the Path always use p95 of the last 10 seconds.
- **Measure cellular while on Wi-Fi:** off by default, since it spends your data plan while the app is open.
- **Appearance:** System, Light or Dark. **Light Theme** and **Dark Theme** pick the colors and graph style for each.

## Limits

- Measures only while the app is open: no widget, no Live Activity ([ADR 0004](docs/adr/0004-foreground-only.md)).
- History is kept per network: every result for 2 hours, then 5-minute, hourly and daily summaries for 24 hours, 7 days and a year. Time the app was closed shows as Paused ([ADR 0015](docs/adr/0015-history-follows-spec-5.md), [ADR 0016](docs/adr/0016-history-on-disk.md)).
- No system-wide CPU or memory: iOS doesn't expose them to apps.
- After launch or a return to the app, measurements resume after a 2 s settle, and the Verdict reads "Resuming measurements" until they do, then "Checking the network" until the first result. After a network change, Probes wait for the route to hold for 1 s, so a Wi-Fi to cellular switch isn't recorded as loss ([ADR 0013](docs/adr/0013-probes-wait-for-the-path-to-settle.md), [ADR 0015](docs/adr/0015-history-follows-spec-5.md)).
- iOS Local Network Privacy asks before the app sends TCP, HTTPS or DNS to the Gateway; if you decline, those Probes show as `denied`, never as loss. ICMP isn't gated, and you can change the choice in Settings > Privacy & Security > Local Network ([research](docs/research/local-network-privacy.md)).

## Network traffic

Besides your own Probes, the app contacts only these hosts, all from the spec's [`defaults.json`](https://github.com/reconbot/blinkengraphs/blob/main/defaults.json):

| Host | Why |
|---|---|
| `1.1.1.1`, `2606:4700:4700::1111` | Diagnostics: ping, an HTTPS HEAD, a DNS query and a Hop Trace |
| `cp.cloudflare.com` | Captive portal check: a plain-HTTP GET that a sign-in page intercepts |
| `ns3.cloudflare.com` | Public Address: a TXT query for `whoami.cloudflare.com` |
| `ipv4.icanhazip.com`, `ipv6.icanhazip.com` | Public Address over HTTPS, to compare with the DNS answer |
| Your DNS resolver | Name lookups for Probes, System DNS (a random name under `microsoft.com`), and reverse DNS for Hop names |

There is no analytics or account. MetricKit crash and hang reports stay on the device until you share them from the Report menu. TestFlight builds also send Apple's crash and usage data to the developer. The [privacy policy](PRIVACY.md) covers all of it.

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
| `project.yml` | XcodeGen project spec; the `.xcodeproj` is generated |
| `docs/adr/` | Decisions |

## License

[MIT](LICENSE)
