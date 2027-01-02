# 57. Finished work ships itself

**Status:** accepted; replaces the by-hand choice in [ADR 0045](0045-outside-testers-by-hand.md)

The owner wants a finished feature on TestFlight without being asked, and outside testers on the newest version.

- **Whoever finishes a feature merges the release PR.** That uploads to internal testers ([ADR 0027](0027-testflight-from-ci.md)). The steps are in `CLAUDE.md`. CI doesn't merge it, because someone first has to look at every screenshot of the commit, and CI can't tell a finished feature from half of one.
- **`publish-testers.yml` runs each night and submits the latest release to `Testers`.** Several releases in a day cost outside testers one notification, and stay under Apple's six builds in 24 hours. A version overtaken the same day never goes to them.
- **The night's run leaves a release under three hours old**, since its upload may still be running.
- **An expired build doesn't fail the nightly run.** Builds last 90 days, so a quiet spell would fail every night. A rejected build does fail it: someone has to act.
- **The App Store still needs the owner's yes.**

The cost: outside testers can get a build the owner hasn't tried. Internal testers have it for at least three hours first.
