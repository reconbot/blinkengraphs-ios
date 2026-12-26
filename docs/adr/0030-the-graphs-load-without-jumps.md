# 30. The graphs load without jumps

**Status:** accepted; the line's end has no mark since [ADR 0032](0032-graphs-stay-live-under-a-scroll.md), and Paused is a hairline on the floor, no longer a wash ([ADR 0014](0014-ios-departures-from-the-spec.md))

A screen recording from launch showed what [ADR 0029](0029-the-latency-chart-moves-by-the-pixel.md) left: about 2.5 s in, the Path card appeared and pushed the Latency chart down; the scale snapped four times in the first minute; a new range replaced the chart in one frame; and the Probe cards' graphs stepped once a second. A solid Paused band covered most of the chart for its first minute.

- **The Path card holds its place from launch**, saying "Measuring…" until there is a Path. With no network or no Internet member there is none on its way, and no card.
- **The scale eases to its new top, and a new range zooms to its span**, over 0.4 s; Reduce Motion turns both off. The ages fade out during a zoom, where they would crowd together.
- **The Probe cards' graphs are drawn as the Latency chart is**, on the same clock and with the same held-back end. Swift Charts redrew each one every second and moved it about four pixels. They now draw about 15 frames a second on 1m and one a second on 15m. Their lines are straight between points, no longer curved.
- **The clock decides whether the line's end is hollow.** The points' own provisional flags are up to a second old, so the mark blinked once a second.
- **Paused is a faint wash between thin edges**, in the Theme's weak text color, and keeps its label: an unlabelled band was once read as loss. The card-edge color it used is as strong as a Theme likes, and in Synthwave '84 it was a purple slab. The part before the first point is fainter still.

The spec asks only that Paused is shaded and never drawn as loss (`rules/history.md`, "Drawing"), so this is not a departure.
