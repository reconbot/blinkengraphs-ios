# 25. Device Tests on iOS

**Status:** accepted

Spec `rules/device-tests.md` sets the shape; this is what iOS records and changes.

- **Settle Time 0 while recording.** The `settle` lines show each Diagnostics result in the first 15 s after measuring starts, so the report shows when the network is usable after a return, which is what device test 1 sets. The engine takes the Settle Time at launch, so it applies from the next launch after Start; the report header names the value in use.
- **iOS kinds:** `audio` (the output route; a `CarPlay` port is the one sign of CarPlay an app without its entitlement can read), `live` (the Live Activity starting, failing or refused), `screen` (the idle timer and battery state), `siri` (each Check the network run: time taken, whether the app was measuring, foreground or background, and what it said).
- **Where it lives:** Settings → Device tests, a bar on the Network View while recording, and the Report menu. The log is `Application Support/device-tests.log`, trimmed to 1 MB past 2 MB.
