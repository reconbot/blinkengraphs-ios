# 44. Testing steps come from pull requests

**Status:** accepted

TestFlight's What to Test was empty on 5.4.0, though the upload logged that it had set it. The text it meant to send was also only the change log, the same for iPhone and Apple TV.

- **Each `feat` or `fix` pull request says what to try**, per device, in its body. The person who made the change knows how to test it, and steps can be corrected after the merge. A file of notes in the repo would conflict between branches and need clearing at each release. `.github/workflows/test-notes.yml` fails a pull request without steps.
- **A build's note is its own device's steps, then every change.** A device with none is told there is nothing new to test.
- **We set the text through the [App Store Connect API](https://developer.apple.com/documentation/appstoreconnectapi/beta-build-localizations) and read it back.** fastlane 2.243.0's `changelog` only edits languages the build already has: with none it writes nothing and [still logs success](https://github.com/fastlane/fastlane/issues/16575). `scripts/test-notes.mjs` adds the app's main language, and the job fails if the text isn't there on a later read.
