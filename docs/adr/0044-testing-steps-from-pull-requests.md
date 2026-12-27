# 44. Testing steps come from pull requests

**Status:** accepted

TestFlight's What to Test held only the change log, the same for iPhone and Apple TV, and a tester saw it as empty on 5.4.0. Apple's API did hold the text for both builds then, so the upload had set it; why it wasn't seen is not known.

- **Each `feat` or `fix` pull request says what to try**, per device, in its body. The person who made the change knows how to test it, and steps can be corrected after the merge. A file of notes in the repo would conflict between branches and need clearing at each release. `.github/workflows/test-notes.yml` fails a pull request without steps.
- **A build's note is its own device's steps, then every change.** A device with none is told there is nothing new to test.
- **We set the text through the [App Store Connect API](https://developer.apple.com/documentation/appstoreconnectapi/beta-build-localizations) and read it back.** fastlane sets it too, so an external group's review has it, but its log can't settle whether Apple has the text: 2.243.0's `changelog` only edits languages the build already has, and logs success when there are none. `scripts/test-notes.mjs` logs what Apple holds, adds the app's main language, and the job fails if the text isn't there on a later read.
