# 55. No screenshot mode in a release

**Status:** accepted

`-demo` and `-capture` (`Demo.swift`, `ScreenshotRun.swift`) were compiled into every build, App Store ones included. They draw made-up results, and nothing in the app mentions them. Apple's [App Review Guideline 2.5.19](https://developer.apple.com/app-store/review/guidelines/#software-requirements) bars "any hidden, dormant, or undocumented features".

- **They are compiled only when `DEBUG` is set**, with the previews and the made-up answers they use. CI draws its screenshots and runs `RemoteTests` from Debug builds; `release.yml` and `testflight.yml` build Release.
- **The views keep their few `…Preview` environment values.** Nothing in a release sets them.
- **Each workflow that builds the app prints `xcodebuild -version`**, since the image's default Xcode moves ([ADR 0033](0033-build-with-xcode-27.md)).
