# 21. Probes and the History store come from the kit

The macOS app runs the same Probes and keeps History the same way, so the code moved to reconbot/blinkengraphs-kit 4.3.0 (kit ADR 0005, 0006) instead of being copied:

- `BlinkengraphsNet`: `Sockets`, `HTTPProbe`, `ProbeRunners`/`ProbeRun`, `SystemDNS`, `PublicAddressLookup`. `LinkPath.Kind` is now the kit's `LinkKind`.
- `BlinkengraphsCore`: `HistoryStore` (same files, plus `episodes.json`) and `DNSRecord`.

This app keeps `Monitor`, `PathWatcher` and the SwiftUI. Files written by the old `HistoryStore` read unchanged: the kit's is the same code at the same directory, `HistoryStore.applicationSupport`.
