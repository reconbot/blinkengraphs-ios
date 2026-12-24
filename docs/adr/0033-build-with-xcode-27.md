# 33. Build with Xcode 27

**Status:** accepted

App Store Connect warned on 4.9.2 (ITMS-90725): from April 2027 it refuses iOS and iPadOS apps built with an SDK older than 27. Apple sets [the same rule for tvOS](https://developer.apple.com/app-store/submitting/). `macos-latest` builds with Xcode 26 and the 26.5 SDK.

- **Every macOS job here runs on `xcode-27`**, GitHub's [generally available image](https://github.com/actions/runner-images/issues/15397) of macOS 27 with the Xcode 27 releases. Builds, screenshots and TestFlight move together, so the pictures show the SDK that ships.
- **The image's default Xcode is used**, not a named point release: the default is a release, while the image also carries release candidates, which TestFlight would take but the App Store wouldn't.
- **The deployment target stays iOS and tvOS 18.** The rule is about the SDK; the new minimum target is iOS 15.

The label names a major version, so the next one is a change here, made when Apple's yearly warning arrives or sooner.
