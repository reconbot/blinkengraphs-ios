# blinkengraphs for iOS

Native Swift/SwiftUI. Scope is in `README.md`: network diagnosis only, no system CPU or memory.

The spec repo, reconbot/blinkengraphs, is the authority, except where iOS departs for its normal use (spec ADR 0002; the departures are ADR 0014). Pin a tagged version, and run its vectors in CI:
- `CONTEXT.md`: vocabulary. Use its terms in code and UI.
- `rules/`: Probe, Probe Group, Verdict (network half), Probe stats, Hop Trace, History, Graph aggregate, Defaults, and what the phone and TV apps share: Chosen Target, Network View, plain words, speed test, lookups.
- `vectors/`: conformance tests. An implementation conforms when every vector passes, except those an ADR skips by name.
- `defaults.json`: Diagnostics, Probe Groups, intervals, timeouts, history lengths, Themes. `defaults.override.json` here merges over it (`rules/defaults.md`); each override needs an ADR.
- `tokens/`, `fixtures/`: the blinkengraphs Theme and `tokens/themes/`, thresholds; data for previews and screenshots.

The rules code is reconbot/blinkengraphs-kit's `BlinkengraphsCore`, and the Probe sockets, runner and lookups the Mac shares are its `BlinkengraphsNet`; a change to either is a kit PR (ADR 0019, 0021). `project.yml` pins the kit; `scripts/kit-vectors.sh` runs its tests against `spec/`. This repo holds iOS code only: path watching (`Monitor`, `PathWatcher`; scheduling is the kit's `ProbeEngine`, ADR 0022), and SwiftUI.
- `brand/icon.svg`: the app icon, rendered into the asset catalog at build time.

`Target/` is a package with no UI: the target, its Probes, and its part in the Verdict (ADR 0035), and Apple TV's plain-words `Answer` (ADR 0036) and `Speed` (ADR 0037). `project.yml` and `Target/Package.swift` pin the same kit; move both together.

`Lookups/` is a package with no UI and no sockets for what the target's DNS, registration and mail records mean (ADR 0038), for naming the services on its ports (ADR 0041) and the internet provider (ADR 0043), and for what its website was made with (`built-with.txt`, ADR 0046). Its `recog*.json` files are written by `scripts/recog.py`; don't edit them. All it reads is a stranger's (ADR 0047): bound its size, and draw its text through `printable` or `tidy`. `scripts/fuzz.sh` fuzzes it on Linux; run it after changing a reader, and add a new reader to `Fuzz/`.

Local checks: `scripts/kit-vectors.sh`, `swift test --package-path Target`, `swift test --package-path Lookups`, and `swiftc -frontend -parse App/Sources/*.swift` for syntax; the app builds only with Xcode, so on Linux CI is its first build. Where a Swift toolchain is on `PATH` (`swift --version`), run these before pushing; CI is the second check. On Linux with none, unpack the swift.org release tarball for the distro to `/opt/swift` and add `/opt/swift/usr/bin` to `PATH`.

Changes that touch more than one repo follow the spec's `docs/sync.md`: when the spec releases, bump the kit version and `spec/` together in one PR.

A rule this app needs but the spec lacks is a spec PR first, with its vectors, then a kit PR, unless it is a departure for iOS's normal use: then it goes in ADR 0014.

iOS Local Network Privacy gates TCP and UDP to the LAN, not ICMP (`docs/research/local-network-privacy.md`). A Probe it blocks is `denied`, never loss.

Project memory lives in the repo: decisions `docs/adr/`, research `docs/research/`. Record learnings there.

Skills (`mattpocock-skills`): `domain-modeling` when a term or decision changes, `codebase-design` when shaping a module interface, `tdd` for features and fixes, `writing-for-agents` for any doc or CLAUDE.md edit.

Comments carry only what code can't: the why, the platform gotcha, the source URL. Prose earns each sentence.

Commits follow Conventional Commits. Commits, PRs and comments stay free of session links and personal or employer details; the repo is public.

Never force-push `main` once the repo has a release.

A PR that changes what the app draws gets the `screenshots` label; CI renders a PR only then (ADR 0028). Batch commits into one push: each push builds.

Feature PRs merge when tests pass. A completed feature or fix then ships to TestFlight without asking (ADR 0057):
1. It is complete when every PR it needs is on `main`, stacked ones included.
2. Look at every screenshot of the commit being released, not only the ones the change touches: `GITHUB_REPOSITORY=reconbot/blinkengraphs-ios .github/scripts/main_screenshots.sh main <dir> 30`.
3. All look right: merge the release PR (release-please). One looks wrong: leave the release PR open, fix it, and start again from 2.
4. Done when `testflight.yml` has succeeded for the new tag on iOS and tvOS.

Sending anything to the App Store needs the owner's yes each time.

TestFlight: each release uploads the iOS and tvOS builds (`testflight.yml`, ADR 0027); `publish-testers.yml` submits the latest to outside testers each night (ADR 0057), so leave that to it; setup, failures and reading a crash report (`scripts/crash-lines.mjs`, ADR 0053) are in `docs/testflight.md`. A `feat` or `fix` PR body carries testing steps for TestFlight, as a list under `## What to test on iPhone and iPad`, `## What to test on Apple TV` or both; CI fails without them (same doc, What to Test).

Releases: release-please cuts them from Conventional Commits and writes the version into `project.yml` `MARKETING_VERSION`. `release-as` in `release-please-config.json` pins the next version; remove it once that release is out.
