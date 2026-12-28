# 11. Releases as on Windows: tagged by release-please, plus prereleases of main

**Status:** accepted

This follows blinkengraphs-win's ADR 0005. release-please cuts tagged releases from Conventional Commits and writes the version into `project.yml` `MARKETING_VERSION`. Every push to `main` that can change the app also publishes a prerelease, `v<next version>-prerelease.<run>`, and the newest five are kept. Each tagged release carries a zip of its nearest CI screenshots ([ADR 0028](0028-each-ci-run-earns-its-minutes.md)).

- **The download is an unsigned IPA.** Without a paid developer account there is nothing to sign it with (ADR 0003). Sideloading tools such as AltStore and Sideloadly sign it with the installer's own Apple ID; building from source in Xcode works too.
- **A tagged release doesn't wait for the last merge's prerelease.** Each has its own concurrency group in `release.yml`, because in the shared one a release waited up to 11 minutes, and a merge cancels a release still waiting. Merges still share a group, so only the newest one waiting builds. Publishing is one at a time.
- **A release can be immutable.** GitHub [locks its files](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases) once it is published. So release-please leaves a draft, `release.yml` attaches the files and publishes it, and TestFlight comes after. A rolling prerelease had to replace its file on every merge, so each now has its own tag.
- **Build-provenance attestations** (`actions/attest`) let `gh attestation verify` check that an IPA came from this repository's CI.
- **TestFlight** gets each tagged release too ([ADR 0027](0027-testflight-from-ci.md)); the unsigned IPA stays for sideloading.
