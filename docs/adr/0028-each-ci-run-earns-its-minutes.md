# 28. Each CI run earns its minutes

**Status:** accepted

The owner asked for CI to build less. Screenshots were nearly three quarters of this repo's macOS minutes, most of them capturing on the simulator, and `main` compiled the app again in `ci.yml`.

- **Changes to only docs, Markdown or other workflows start no build.** No check is required on `main`, so a skipped workflow can't block a merge. If one becomes required, it has to stop using `paths`.
- **`ci.yml` builds the iOS and tvOS apps on a pull request only.** `screenshots.yml` and `release.yml` build `main`.
- **The kit's vectors run on Linux, when a pin moves** (`vectors.yml`). The kit's own CI runs them on macOS on every kit change.
- **Screenshots are opt-in on a pull request.** The `screenshots` label renders them, and each later push until the label comes off. `main` renders every commit that can change a picture, so the README stays current and the pictures can be reviewed before a release. release-please's release commit changes only the version, so it renders nothing.
- **A release shows its nearest rendered ancestor.** `release-screenshots.yml` looks back from the tag, and waits for a render still running.
- **`docs`, `ci` and `test` commits publish no `main-latest`**, since the app they build is the one already published.
- **Artifacts last 3 days between release jobs and 7 days elsewhere.**

The cost: a layout regression nobody labelled for shows on `main`, before the release rather than before the merge.
