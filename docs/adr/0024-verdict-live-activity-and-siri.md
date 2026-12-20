# 24. The Verdict as a Live Activity, and a Siri action that says it

**Status:** accepted for the Siri action. The Live Activity was withdrawn on 2026-12-20: it showed on the Lock Screen when not driving, and "Paused · Resuming measurements" read as noise. The owner put CarPlay on hold; ADR 0004 stands unchanged.

The owner wants the Verdict on the CarPlay screen while driving, with the phone unlocked on the dash and the app open, and a Siri action that says it, on the phone or in the car. Research: `docs/research/carplay.md`.

- **A Live Activity, not a CarPlay app.** Since iOS 26 a Live Activity shows on the CarPlay Dashboard with no CarPlay entitlement; CarPlay draws its `.small` family. The `VerdictWidget` extension draws it; `Shared/VerdictActivity.swift` is its state, text and a color, since the extension doesn't link the kit.
- **Still foreground-only.** ADR 0004's measuring stands: the app sends the Verdict while it measures, at most every 10 s when nothing changes, with a stale date 30 s on. Leaving the app leaves the Live Activity up, reading Stale, rather than an old Verdict; the next launch reuses it. It replaces ADR 0004's "no Live Activity" only.
- **The screen stays on while charging.** A phone on the dash is usually charging, and Auto-Lock would end the foreground. Settings offers Never, While charging (default) and Always.
- **No small widget.** It would also show on CarPlay, but the driver has to add it and its reloads are budgeted; the Live Activity covers the use.
- **"Check the network" never opens the app.** An App Shortcut runs `CheckNetworkIntent`, which says the Verdict and returns it to Shortcuts. If the app is measuring it answers at once; otherwise it measures in the background for the settle, one Diagnostics Round and `sustain_s`, about 8 s, then stops. An intent that continues in the app is refused under CarPlay, hence no app launch. Siri's own time limit is unpublished, about 10 s by one report.

Device test 16 checks the Siri action's time on a device.
