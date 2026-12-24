# 31. Every graph scrolls, and a line ends in a solid dot

**Status:** accepted; [ADR 0032](0032-graphs-stay-live-under-a-scroll.md) removes the solid dot

[ADR 0030](0030-the-graphs-load-without-jumps.md) left two graphs that still stepped once a second: the ones under each Hop, by a whole sweep, about 11 pixels, and the one in the Verdict's flow chart, by about 30. The owner also found the hollow ring at the end of the Latency lines odd: the line ran through it, and past 1m the chart's edge cut it in half.

- **The Hop graphs slide one sweep at a time** (`HopMotion`). A hop table has no times, so new sweeps are found by matching its rows against the last ones, and the graphs catch up over two sweeps. They trail the table by one to two sweeps, which keeps them moving when a refresh brings none. All rows of a table share the motion, so a sweep still lines up down the table. While a finger reads the table, the graphs show the newest sweep at the edge, as the spec has it.
- **The flow chart's graph runs on the clock** with the Latency chart's held-back end. Live, it shows two seconds less than the stats window, so its oldest result leaves past the edge rather than vanishing at it.
- **Their scales ease** to a new top, as the Latency chart's does.
- **A line that can still change ends in a solid dot** in the line's color, over every line, with room for it right of "now". A thin gap around the dot was tried, and cut it off from its line. The spec asks that a provisional point is marked, not how (`rules/history.md`, "Drawing").

The cost: the Hop graphs draw 30 frames a second while on screen.
