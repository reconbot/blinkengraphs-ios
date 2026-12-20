# blinkengraphs for iOS

A network diagnosis tool for iPhone and iPad. It shows live latency, DNS, path state and a hop trace, and gives a plain-language Verdict on where the network is failing: your Wi-Fi, your ISP, DNS, a VPN, a sign-in page or the far end.

<p>
  <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/isp-loss-dark-top.png" width="230" alt="Verdict during ISP packet loss, with the latency chart">
  <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/range-24h-isp-loss-dark.png" width="230" alt="24 hours of latency history">
  <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/wifi-light-bottom.png" width="230" alt="Hop Trace in light mode">
</p>

**Status:** released, not on the App Store yet ([ADR 0003](docs/adr/0003-sideload-first.md)). Needs iOS 18 or later. Each [release](https://github.com/reconbot/blinkengraphs-ios/releases/latest), and the rolling [`main-latest`](https://github.com/reconbot/blinkengraphs-ios/releases/tag/main-latest) prerelease, carries an unsigned IPA to sideload with AltStore or Sideloadly, which sign it with your Apple ID. Or build from source below. It is the iOS member of the [blinkengraphs](https://github.com/reconbot/blinkengraphs) family; the [Windows version](https://github.com/reconbot/blinkengraphs-win) also ships.

## Apple TV

The same app runs on Apple TV (tvOS 18 or later), over Ethernet or Wi-Fi, to diagnose the network the TV is on ([ADR 0023](docs/adr/0023-apple-tv-in-this-repo.md)). The first screen holds the Verdict, the latency chart and Networks, so it can be left up as a monitor; Settings → Display → Keep the screen on holds off the screen saver. Probes are edited in Settings with the remote; a long press on one of your Probes moves or deletes it. Apple TV has no Local Network Privacy, cellular, Report menu or Theme import. There is no Apple TV download yet: build it from source below, choosing your Apple TV as the run destination.

## What it shows

- **Verdict:** names the fault, following the spec's rules: LAN or Wi-Fi, ISP, IPv4 or IPv6 broken, DNS, a remote host, ping filtering, a VPN or its exit, a captive portal, or no network at all.
- **Networks:** every network the phone is on, each judged on its own: the one carrying your traffic first, then Wi-Fi or cellular beside it. Tap one to chart it ([ADR 0017](docs/adr/0017-every-active-link-measured.md)).
- **Latency:** a gping-style chart with one line per graphed Probe (the Gateway, and Cloudflare by ping and HTTPS over IPv4 and IPv6) and a loss strip, or Compare networks: one Probe on every network. Ranges are 1m, 15m, 1h, 24h, 7d and All, and each point shows p95 by default. Time the app was closed is shaded as Paused.
- **Probes:** ping, HTTPS, TCP and DNS, one card per host with sparklines. A Probe that sent nothing says why: denied by Local Network Privacy, no address, or no route.
- **Hop Trace:** mtr-style, with router names and each run of silent hops folded into one line.
- **Public Address:** your IPv4 and IPv6 as the internet sees them, from a DNS and an HTTPS lookup, flagged when the two disagree.
- **Siri:** "Check the network with blinkengraphs" says the Verdict without opening the app. With the app closed it measures for about 8 s first ([ADR 0024](docs/adr/0024-verdict-live-activity-and-siri.md)).
- **Reports:** copy or share a plain-text report, optionally redacted, for bug reports.
- **Themes:** blinkengraphs and the spec's eleven others, as a Light Theme and a Dark Theme, or your own Theme file.

## Settings

- **Probes:** a Probe is a URL, such as `icmp://1.1.1.1`, `tcp://example.com:443`, `dns://9.9.9.9`, `https://example.com/` or `trace://example.com`. Diagnostics holds the Probes the Verdict reads: each can be changed or switched off, not removed, and switching Diagnostics off leaves no Verdict. Your own Probes go in the Default group ([ADR 0019](docs/adr/0019-spec-10-probes-as-urls-on-the-shared-kit.md)). Reset returns to the spec's defaults.
- **Graphs show** and **Numbers show:** p50, p95, p99, average or maximum, for the graph lines and the latency on each card. The Verdict always uses the median.
- **Show on Lock Screen and CarPlay** and **Keep the screen on:** the Live Activity, and Never, While charging or Always while the app is open, for a phone on the dash.
- **Measure cellular while on Wi-Fi:** off by default, since it spends your data plan while the app is open.
- **Appearance:** System, Light or Dark. **Light Theme** and **Dark Theme** pick the colors and graph style for each.

| | | |
|---|---|---|
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/wifi-dark-top.png" width="220"><br>All clear | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/cellular-light-top.png" width="220"><br>5G, IPv6-only | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/vpn-dark-top.png" width="220"><br>Through a VPN |
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/captive-dark-top.png" width="220"><br>Captive portal | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/offline-dark-top.png" width="220"><br>Offline | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/range-7d-wifi-light.png" width="220"><br>7 days |
| <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/settings-dark.png" width="220"><br>Settings | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/probes-light.png" width="220"><br>Probes | <img src="https://raw.githubusercontent.com/reconbot/blinkengraphs-ios/ci-screenshots/main/theme-synthwave-84.png" width="220"><br>SynthWave '84 |

Screenshots are rendered by CI from demo data on every change to `main`.

## Scope

- Measures only while the app is open ([ADR 0004](docs/adr/0004-foreground-only.md)). While it does, the Verdict shows as a Live Activity on the Lock Screen, in the Dynamic Island and, on iOS 26, on the CarPlay Dashboard; it reads Stale once the app stops measuring ([ADR 0024](docs/adr/0024-verdict-live-activity-and-siri.md)).
- History is kept per network: every result for 2 hours, then 5-minute, hourly and daily summaries for 24 hours, 7 days and a year. Time the app was closed shows as Paused ([ADR 0015](docs/adr/0015-history-follows-spec-5.md), [ADR 0016](docs/adr/0016-history-on-disk.md)).
- No system-wide CPU or memory: iOS doesn't expose them to apps.
- After launch or a return to the app, measurements resume after a 2 s settle, and the Verdict reads "Resuming measurements" until they do. After a network change, Probes wait for the route to hold for 1 s, so a Wi-Fi to cellular switch isn't recorded as loss ([ADR 0013](docs/adr/0013-probes-wait-for-the-path-to-settle.md), [ADR 0015](docs/adr/0015-history-follows-spec-5.md)).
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

There is no analytics or account. MetricKit crash and hang reports stay on the device until you share them from the Report menu.

## Spec

The vocabulary, Verdict rules, test vectors and design tokens live in [reconbot/blinkengraphs](https://github.com/reconbot/blinkengraphs). The rules code is [reconbot/blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit), shared with the macOS app; this repo's CI runs the spec's test vectors against it.

## Repositories

| Repo | Contents |
|---|---|
| [blinkengraphs](https://github.com/reconbot/blinkengraphs) | Landing page and shared spec |
| [blinkengraphs-win](https://github.com/reconbot/blinkengraphs-win) | Windows 11 app (Rust) |
| [blinkengraphs-mac](https://github.com/reconbot/blinkengraphs-mac) | macOS menu bar app |
| [blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit) | The Swift rules package the Apple apps share |
| [blinkengraphs-ios](https://github.com/reconbot/blinkengraphs-ios) | iOS network diagnosis app |

## Building

Needs Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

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
