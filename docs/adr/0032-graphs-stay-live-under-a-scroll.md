# 32. Graphs stay live under a scroll, and lines end plainly

**Status:** accepted

Since 3.1.0 the dashboard froze while a finger scrolled it and caught up at the end: redrawing every second under the finger made scrolling jitter. The owner read the freeze as a bug. Swift Charts drew the Probe cards' graphs then; every graph is a Canvas on the clock now ([ADR 0030](0030-the-graphs-load-without-jumps.md), [ADR 0031](0031-every-graph-scrolls.md)).

- **Nothing waits for a scroll.** The graphs, numbers and Verdict update under the finger as they do at rest.
- **A line ends without a mark**, replacing the hollow ring and the solid dot. The departure from the spec is in [ADR 0014](0014-ios-departures-from-the-spec.md). A lone reply between losses is still a small dot, since it has no line to be part of.

The cost: a refresh reads the graphs' points on the main thread during a scroll too. For five Probes that took 1 to 5 ms by range on a Linux server, against 8.3 ms for a frame at 120 Hz; an iPhone hasn't been measured. If scrolling jitters again, move that work off the main thread rather than freezing the screen.
