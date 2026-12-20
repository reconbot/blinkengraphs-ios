# Apple TV: one repo or two

Researched 2026-12-20 for an Apple TV app that diagnoses the network the TV is on and runs as a left-on dashboard.

## Findings

- **One target can hold both apps.** "iOS, iPadOS, macOS, tvOS, and visionOS apps can share a single target." Apple advises one multiplatform target when the apps share technologies, naming SwiftUI as the case, and `#if canImport` / `#if os` or per-platform file membership for the rest. ([Configuring a multiplatform app](https://developer.apple.com/documentation/xcode/configuring-a-multiplatform-app-target))
- **Universal Purchase wants one app record and one bundle ID.** "Create one app record in App Store Connect and select the platforms your app supports… The apps share the same bundle ID." ([Glossary: universal purchase](https://developer.apple.com/help/glossary/universal-purchase)) Shipping the TV app on the same record as iOS, and so through TestFlight beside it, is simplest with the same `PRODUCT_BUNDLE_IDENTIFIER`, and so with the same project.
- **tvOS has no Local Network Privacy.** TN3179's platform table lists tvOS as unsupported. Gateway Probes on tvOS are never `denied`, and `NSLocalNetworkUsageDescription` is unused there. ([TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy))
- **What tvOS lacks from this app:** CoreTelephony (`PathWatcher`'s SIMs) and MetricKit (`CrashReports`). Touch-only UI (text entry in sheets, `fileImporter` for Theme files, the share sheet) needs a focus-driven equivalent.
- **The kit already fits.** `BlinkengraphsNet` uses Darwin sockets, Network.framework and dnssd; tvOS has all three. The kit declares `.tvOS(.v18)` from its ADR 0008 on.

## Not yet verified

- Unprivileged ICMP (`SOCK_DGRAM`, `IPPROTO_ICMP`) and `IP_TTL` for Hop Trace on a real Apple TV. Expected to match iOS; needs a device run.
- Whether an unsigned IPA can be sideloaded to Apple TV the way the iOS release is. Plan on Xcode with a developer account, then TestFlight.
