# 20. Spec 13: the Verdict settles

**Status:** accepted

Spec 11 to 13.2 name a member's URL in headlines, settle the Verdict, and keep Episodes. Kit 4 implements all three ([kit ADR 0004](https://github.com/reconbot/blinkengraphs-kit/blob/main/docs/adr/0004-settling-and-episodes-in-measurements.md)).

- **Settling runs once per Diagnostics `interval_ms`.** `Monitor` calls `Measurements.judge` on that beat with a `ContinuousClock` reading, then publishes. The beat replaces the 1 s refresh that ran only when nothing was measured that often, so the screen still follows the clock.
- **Episodes are derived but not yet kept or shown.** The kit keeps them while the app runs. Storing them beside Raw and a Recent events list come with the Recent events screen; until then an Episode open at a kill is lost, which spec `rules/episodes.md` asks to keep.
