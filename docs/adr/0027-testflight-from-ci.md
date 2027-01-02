# 27. TestFlight from CI, signed in Apple's cloud

**Status:** accepted

With a paid developer account the app can go to TestFlight, as ADR 0003 planned. Every tagged release sends an iOS and a tvOS build there (`.github/workflows/testflight.yml`); a manual run can only send a published release again. Setup is in `docs/testflight.md`.

- **Only releases.** A tester's build is always a tagged version with a change log. TestFlight App Review takes at most [six builds in 24 hours](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/), and testers get a notification per build. Prereleases on GitHub carry the newest code.
- **Cloud signing.** `xcodebuild -exportArchive` signs with a certificate Apple holds, using an [App Store Connect API key](https://developer.apple.com/videos/play/wwdc2021/10204/). No certificate or profile is stored or renewed. The key needs the Admin role, so it is guarded as below.
- **The key is out of reach of repo code.** One job archives, unsigned, and holds no secrets. The second signs and uploads, checks out nothing, and reads the key from the `publish` environment, which only `main` may use. The test notes ([ADR 0044](0044-testing-steps-from-pull-requests.md)) and outside testers ([ADR 0045](0045-outside-testers-by-hand.md)) use it from scripts that have no dependencies.
- **An unsigned archive drops entitlements.** The iOS archive gets an ad hoc signature that carries them ([ADR 0040](0040-the-wi-fi-networks-name.md)).
- **Build numbers are the UTC date, hour and minute** (`261223.21.58`), so they rise whichever workflow ran.
- **fastlane only uploads.** It waits for processing; the runner image includes it. Outside testers get a build from a workflow of their own (ADR 0045, [ADR 0057](0057-finished-work-ships-itself.md)).
- **The bundle ID is `net.rbrtr.blinkengraphs`**; the Mac app keeps `io.github.reconbot`. Apple fixes it at the first upload. A copy installed under another bundle ID is a separate app with its own History.
