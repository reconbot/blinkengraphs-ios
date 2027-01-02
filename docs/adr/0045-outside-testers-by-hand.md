# 45. Outside testers get a build by hand

**Status:** accepted, except that a nightly run now sends the latest release ([ADR 0057](0057-finished-work-ships-itself.md)); replaces the external group in [ADR 0027](0027-testflight-from-ci.md)

Every release goes to internal testers. A person picks which ones go further, by running `.github/workflows/publish-testers.yml`, because each one takes a TestFlight App Review and notifies people outside the project. The `TESTFLIGHT_EXTERNAL_GROUP` variable, which sent every release, is gone.

- **It sends the build internal testers already have.** Nothing is built or uploaded, so outside testers get what was tried.
- **`scripts/testers.mjs` calls the App Store Connect API itself.** fastlane skips a group name that matches nothing and still reports success. The script fails instead, names empty Test Information before Apple refuses it, and reads the result back.
- **It turns on automatic notification.** Without it an [approved build waits](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/) for someone to press Start Testing.
- **A second run is safe.** Steps Apple already has are skipped, so a run where one platform failed can be repeated.
