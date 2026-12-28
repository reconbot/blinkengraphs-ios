# 28. Each CI run earns its minutes

**Status:** accepted

The owner asked for CI to build less. Screenshots were nearly three quarters of this repo's macOS minutes, most of them capturing on the simulator, and `main` compiled the app again in `ci.yml`.

- **Changes to only docs, Markdown or other workflows start no build.** No check is required on `main`, so a skipped workflow can't block a merge. If one becomes required, it has to stop using `paths`.
- **`ci.yml` builds the iOS and tvOS apps on a pull request only.** `screenshots.yml` and `release.yml` build `main`.
- **The kit's vectors run on Linux, when a pin moves** (`vectors.yml`). The kit's own CI runs them on macOS on every kit change.
- **Screenshots are opt-in on a pull request.** The `screenshots` label renders them, and each later push until the label comes off. `main` renders every commit that can change a picture, so the pictures can be reviewed before a release. release-please's release commit changes only the version, so it renders nothing.
- **A release carries its nearest rendered ancestor's screenshots.** `main_screenshots.sh` looks back from the tag, and waits for a render still running.
- **Pictures stay out of a clone.** A clone downloads every branch, and one `ci-screenshots` branch that kept every render had grown to over 1 GB.
  - **A pull request's** go to `screenshots-pr-<number>`, one commit that each render replaces, and a comment shows them. `clean-screenshots.yml` deletes the branch a day after the pull request closes, merged or not, and the comment's pictures break.
  - **`main`'s** are a workflow artifact, kept 30 days.
  - **A release** carries them all in `blinkengraphs-<version>-screenshots.zip`, from its nearest rendered ancestor. Its notes show none.
  - **The README's** are the files in `docs/screenshots/`. `readme-screenshots.yml` puts `main`'s newest on the release pull request, so they change with each release. The spec's README shows some of them too.
- **`docs`, `ci` and `test` commits publish no `main-latest`**, since the app they build is the one already published.
- **Artifacts last 3 days between release jobs and 7 days elsewhere.**

The cost: a layout regression nobody labelled for shows on `main`, before the release rather than before the merge.
