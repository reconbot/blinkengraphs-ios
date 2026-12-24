# 29. The Latency chart moves by the pixel

**Status:** accepted; [ADR 0032](0032-graphs-stay-live-under-a-scroll.md) replaces the hollow end and the hold during a scroll

A 60 fps screen recording from an iPhone showed the 1m chart stuttering. The frame interval was `span / 600`, 10 frames a second, so the line stood still for six screen frames and then stepped 1.6 pixels. At the right edge, the newest reading was a dot apart from the line, and both jumped a second's width at every refresh.

- **A frame moves the line half a pixel**, from the chart's width in pixels, at most 60 frames a second: about 30 on an iPhone's 1m chart, one every half second for 15m.
- **The line's end stays 3 s behind the clock** (`ChartMotion.hold`), sliding along the segment to the next point. A result takes up to about that long to be sent, answered and refreshed into the chart, so the next point is known before the end reaches it. The settled line already ended that far back. A reply slower than that still extends the line in one step.
- **The provisional points join the line, and its end is hollow** while it can still change (spec `rules/history.md`, "Drawing").
- **A scroll holds the chart where the clock is**, not at the last refresh, which moved it back by up to a second.

Loss marks and Paused bands aren't held back: they show as soon as they are known.

The cost: three times the frames on 1m, and the newest reading reaches the chart one to two seconds later than its dot did. The Probe cards still show it at once.
