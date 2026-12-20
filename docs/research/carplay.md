# Showing the Verdict on CarPlay

**On hold (2026-12-20).** The Live Activity shipped in one test build and was withdrawn (ADR 0024); the owner set CarPlay aside. The research stands for when it returns; a small CarPlay widget, which shows only where the driver adds it, is the next candidate.

Question: can the Verdict appear on a CarPlay screen while the app is open on the phone, so a driver can see why the internet isn't working? Read 2026-12-20. Lines marked *unconfirmed* have no primary source or need a device test.

## Answer

Yes, without a CarPlay entitlement, through a Live Activity. Since iOS 26, a Live Activity started on the phone shows on the CarPlay Dashboard with no CarPlay app and no code for CarPlay. A small widget also shows, but the driver must add it, and its reloads are budgeted. Either one shows only what the app measured, and the app measures only in the foreground (ADR 0004), so the phone must stay unlocked on the app for the Verdict to stay live.

## Live Activity

- "If your app includes a small widget or Live Activity, it will automatically appear in CarPlay with no changes required" ([CarPlay](https://developer.apple.com/carplay/)). "When a supported Live Activity begins on iPhone, it automatically shows up in CarPlay Dashboard"; if the Dashboard isn't showing, it appears as a notification ([WWDC25 216, Turbocharge your app for CarPlay](https://developer.apple.com/videos/play/wwdc2025/216/)).
- CarPlay draws the `.small` activity family, and falls back to the compact leading and trailing Dynamic Island views without it (WWDC25 216). Live Activities in CarPlay are non-interactive: "Buttons and toggles on Live Activities don't perform actions in CarPlay" ([Displaying live data with Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)).
- The app starts it in the foreground with `Activity.request`, and may update it from the foreground or while it runs in the background. A Live Activity "can't access the network"; it shows only what the app sends. Content is capped at 4 KB. It lasts up to 8 hours, then stays on the Lock Screen up to 4 more (same page).
- `staleDate` marks content outdated; the view reads `isStale` (same page). Set it a few Probe intervals ahead on each update, so a suspended app shows "Stale" rather than an old Verdict.
- It is rendered by a widget extension, which this app doesn't ship yet. Updates from the app need no server and no push entitlement.

## Small widget

- Needs only the `systemSmall` family; it shows "even if you don't have a CarPlay app" (WWDC25 216). The driver adds it in Settings, General, CarPlay on the iPhone. Interaction works on touchscreen cars; opening an app from it needs a CarPlay app.
- A widget using data protection class A or B "likely won't work in CarPlay because most people use CarPlay while iPhone is locked" (WWDC25 216). The shared file would need Complete Until First User Authentication, the default (`lifecycle-and-storage.md`).
- Budget: 40 to 70 reloads a day, but reloads don't count "when the widget's containing app is in the foreground" ([Keeping a widget up to date](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)). Entries should be at least about 5 minutes apart (same page). The app would write the Verdict to an App Group container and call `WidgetCenter.reloadTimelines` on each change.

The Live Activity fits better: it appears without setup, follows each Verdict change, and goes stale on its own.

## Siri

Two separate questions: opening the app from Siri in CarPlay, and a Siri action that speaks the Verdict.

**Opening the app.** A Siri request to open an app that isn't a CarPlay app, made through CarPlay, is reported to answer "Sorry, I can't do that while you're driving" ([forum thread 733589](https://developer.apple.com/forums/thread/733589), 2023, no Apple reply). A custom intent that ends in `.continueInApp` fails the same way under CarPlay while working on the phone ([thread 709496](https://developer.apple.com/forums/thread/709496), 2022–23, no Apple reply). *Unconfirmed* on iOS 26. So "Siri, switch to blinkengraphs" won't put the app on the car screen; the Live Activity is how the Verdict gets there.

**"Check the network" action.** An App Intent with an App Shortcut phrase ("Check the network with blinkengraphs") that never opens the app and returns the Verdict as spoken dialog. On the phone this is ordinary App Intents. Under CarPlay it avoids the `.continueInApp` failure above, but no Apple source says Siri in CarPlay runs a third-party App Shortcut and speaks its result: *unconfirmed*, a device test.

- Time: "App intents generally have 30 seconds to run on most Apple platforms … However, Siri may also enforce its own time limits on how long it'll wait" (Apple Frameworks Engineer, [thread 832257](https://developer.apple.com/forums/thread/832257)). Apple gives no Siri number ([thread 764501](https://developer.apple.com/forums/thread/764501)); a developer there saw about 10 s. `LongRunningIntent` (WWDC26) extends past 30 s with a system Live Activity (thread 832257); not needed if the check fits.
- With the app open and measuring, the intent runs in the app's process and reads the current Verdict: instant, and settled.
- With the app closed, the intent launches it in the background and must measure from cold. The Verdict reads "Resuming measurements" for the 2 s settle, and most rules wait `sustain_s` (5 s, `defaults.json` `verdict`) before they show (`rules/verdict.md`, settling). That is about 7 s before a fault can show, near the reported Siri limit. Either answer after a fixed time (about 8 s) with whatever has shown, saying when nothing settled yet, or speak the Findings firing in the last run without waiting `sustain_s`. The second departs from the spec's settling and needs an entry in ADR 0014.
- Local Network Privacy still applies; a `denied` Gateway Probe is spoken as such, never as loss.

## Measuring while driving

- In the foreground, Probes run (ADR 0004). CarPlay is a separate screen, so the phone can show the app while the car shows the Dashboard. *Unconfirmed*: that the app stays `.active` with CarPlay attached; check on a device.
- Auto-Lock would end the foreground. `UIApplication.isIdleTimerDisabled` keeps the screen on while the app is open; set it only while the Live Activity runs. *Unconfirmed* that CarPlay changes this.
- With the phone locked, the app pauses (ADR 0015) and the Live Activity goes stale. ADR 0004 names `BGContinuedProcessingTask` (iOS 26) for a "keep watching for N minutes" mode; whether it allows a drive-length run of network Probes is *unconfirmed*.

## Distribution

The extension needs its own App ID and an App Group to share data (the Live Activity alone needs no App Group). A free Apple ID's limits on App IDs and capabilities, and how AltStore or Sideloadly sign an extension, are *unconfirmed*; check before relying on a free account.

## Confidence

High: Live Activities and small widgets show on CarPlay Dashboard in iOS 26 without an entitlement, and a Live Activity shows only what the app sends. Medium: the phone can stay on the app with CarPlay attached. Medium: a Siri action can speak the Verdict on the phone within the time limit. Low: anything Siri does through CarPlay for an app that isn't a CarPlay app, and background measuring with the phone locked.

## Plan

Decided 2026-12-20: the phone sits unlocked on the dash with the app open, so foreground measuring (ADR 0004) is enough and nothing runs in the background.

1. An ADR that replaces ADR 0004's "no widget and no Live Activity" with a Live Activity, still foreground-only.
2. A widget extension with one `ActivityConfiguration`: the Verdict headline and its color, the Link carrying traffic, and the time of the last update, with a `.small` layout for CarPlay and the Lock Screen and Dynamic Island views ActivityKit requires.
3. In the app, start the Live Activity when measuring starts (or from a Settings switch), update it when the Verdict or Link changes, set `staleDate` a few Probe intervals ahead. Leave it running when the app goes to the background, so CarPlay shows "Stale" rather than nothing; on the next launch, reuse or end any left over. Keep `isIdleTimerDisabled` on while it runs.
4. A device test with CarPlay attached: the app stays `.active`, the Dashboard shows the Verdict, and a lock shows "Stale".

5. A "Check the network" App Intent and App Shortcut, on iOS generally (Francis, 2026-12-20): it speaks the current Verdict when the app is measuring, and runs an 8 s check when it isn't. A device test covers whether it runs from Siri in CarPlay.

Left out: a small widget (the Live Activity covers the use), opening the app from Siri in CarPlay, and background measuring.
