# 22. Probe scheduling comes from the kit

The macOS app schedules Probes the way this app did, so `Monitor`'s scheduling moved to the kit's `ProbeEngine` (kit ADR 0007). `Monitor` now watches the path, reports it to the engine, and builds the Dashboard from its snapshot.

What stays here is what only iOS has: naming a Link by its data SIM (ADR 0014), asking before measuring cellular (ADR 0017, through `measuresLink`), and holding a background task until the engine's save on `stop()` ends.

The engine also keeps Episodes in `episodes.json` with History, so Recent events survive a relaunch.
