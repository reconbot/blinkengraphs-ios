# A crash report can be read

**Status:** accepted; corrects [ADR 0051](0051-the-unsigned-ipa-is-stripped.md) on where TestFlight's symbols are kept

A crash report holds addresses, which only the symbols of that very build can name. TestFlight's were in an artifact that expired after 7 days, and the symbols on the release belong to the unsigned IPA, a separate build with another ID.

- **`testflight.yml` keeps each build's symbols for 90 days**, as `symbols-<platform>-<build number>`: how long [a TestFlight build works](https://developer.apple.com/help/app-store-connect/test-a-beta-version/overview-of-testflight/), and the longest GitHub keeps an artifact of a public repository. They can't go on the release, which is published, and so locked, before the archive is made.
- **`scripts/crash-lines.mjs` names the lines** in a debug report's crash and hang reports, on Linux too. It matches build IDs, because symbols of another build give wrong lines without an error.
- **The report says when the app last ended while on screen** (`LastRun`). MetricKit [only counts](https://developer.apple.com/forums/thread/812269) the times iOS ends an app for its memory. The note can't tell that from a crash or a phone that ran out of battery; a crash has a report beside it. It is kept until the app is updated.
- **The signed app is checked before it is uploaded:** its signature, build number and, on iPhone, the Wi-Fi name entitlement ([ADR 0040](0040-the-wi-fi-networks-name.md)). The archive was checked, but signing makes the entitlements anew.
