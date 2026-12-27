# 23. Apple TV is a destination of this app

**Status:** accepted; its editable Probes are replaced by [ADR 0042](0042-apple-tv-one-page-one-target.md)

An Apple TV app diagnoses the network the TV is on, over Ethernet or Wi-Fi, with editable Probes, and can be left running as a dashboard. It ships from this repo as a tvOS destination of the same app, not a new repo.

- Apple recommends one multiplatform target for SwiftUI apps that share technologies, and Universal Purchase and TestFlight want one app record with one bundle ID (`docs/research/apple-tv.md`).
- The app is about 2,900 lines over the kit, which already holds the Probes, Verdict and History. A second repo would add a CI, a release-please and a spec pin to keep in step for the few files that differ.
- One release and one version cover both platforms; each release carries the iOS IPA and, once signing allows, the tvOS build.
- iOS-only code (CoreTelephony, MetricKit, touch-only sheets) sits behind `#if os(iOS)` or per-platform file membership. tvOS departures from the spec go in ADR 0014 beside iOS's.
