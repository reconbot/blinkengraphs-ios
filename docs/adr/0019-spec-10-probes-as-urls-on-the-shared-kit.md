# 19. Spec 10: Probes as URLs, on the shared kit

**Status:** accepted

Spec 10.0.0 makes a Probe a URL, splits what runs into Diagnostics and the user's Probe Groups, adds the HTTPS Probe and Themes, and resets History and config on upgrade. The rules code moved to [reconbot/blinkengraphs-kit](https://github.com/reconbot/blinkengraphs-kit) ([kit ADR 0001](https://github.com/reconbot/blinkengraphs-kit/blob/main/docs/adr/0001-one-package-shared-by-the-apple-apps.md)), which the macOS app shares. Supersedes ADR 0010; ADR 0001's core now lives in the kit.

- **The kit is a package pin.** `project.yml` pins a kit version, and `scripts/kit-vectors.sh` runs the kit's tests at that pin against this repo's `spec/`, on Linux and macOS. A rules change is a kit PR; this repo holds sockets, scheduling and SwiftUI.
- **Nothing is migrated.** The first launch on this version deletes `history/` and the saved Targets (`Monitor.dropEarlierData`, keyed by `dataEpoch`), as the spec's upgrade rule says: History keys changed from Target and protocol to `<url>#<series>`.
- **One Round per Probe.** Probes that share an interval share a task on the spec's Round grid; a Hop Trace and a Public Address each run their own. A Probe of 10 s or slower (the Captive-portal and Public Address members) waits for the path to settle and the resume Pause to end, and runs again at once when the Link changes, so a portal shows without waiting a minute.
- **Names** are resolved by `getaddrinfo` in the Probe's `family` every 60 s and when the Link changes. The app connects to the address itself, so no library resolves a name on its own.
- **HTTP and HTTPS** use one `NWConnection` per Round to the resolved address, with the name set for SNI and the certificate check; an IP host is checked as the address. A HEAD is timed from the start of the connection to the end of the response headers. The Captive-portal member sends a GET and counts the body, without chunk framing. `NWConnection` isn't under App Transport Security, so the plain-HTTP exception for `cp.cloudflare.com` is gone and the member's host can be edited.
- **A TCP reset is a success:** the host answered, the port is closed.
- **Not sent is shown, not judged.** A Probe's card reads "LAN denied", "No address" or "No route" for the spec's three reasons. Local Network Privacy shows on an `NWConnection` as `unsatisfiedReason == .localNetworkDenied`; on a BSD socket it is still the assumed `EHOSTUNREACH` or `EPERM` to the Gateway.
- **Cards group by label.** "Cloudflare IPv4" holds its ICMP and HTTPS Probes, as a Target's card held its protocols. Two graphed Probes with one label are told apart in the legend by what they send.
- **Themes** come from `spec/tokens/themes/`, bundled as a folder. The Light and Dark Theme are chosen in Settings; a user's Theme file is kept in Application Support/themes. `Themed`, the root view, resolves the Theme for the color scheme and puts its colors and Style in the environment.

## Unverified, for a device

CI builds the app and renders it from demo data; it sends no Probe. `docs/device-tests.md` 11–14 cover what this change assumes: the IP-host certificate check, HTTPS on IPv6-only cellular, the Gateway's HTTPS under Local Network Privacy, and the data the HTTPS Probes use.
