# 26. The Verdict opens into a flow chart

**Status:** the severity rule is accepted; the flow chart is replaced by a list in [ADR 0035](0035-one-target-on-iphone.md)

The app showed "All clear" on a launch that had measured nothing, and "Resuming measurements" beside live samples. Spec 14 puts the Verdict in one state (`rules/verdict-state.md`), and the kit's `VerdictMachine` implements it (kit ADR 0009). This app adds two things.

- **No severity color without a judgement.** `Dashboard.severity` is nil in Off, Paused and Checking, and the banner, the wordmark, the Latency card and the Networks row draw in weak text then.
- **Tapping the Verdict opens a flow chart**, on iPhone and iPad. The owner picked it from mock-ups over a list of the path taken and over the desktop's list of rules, because it shows every other outcome and why it wasn't reached.

The chart draws `Snapshot.walk`: fixed steps in the order they are checked, each with its exit. The app holds no copy of the rules' order.

- The chart omits the kit's upload, CPU, memory and disk steps, which iOS can't measure (ADR 0014).
- A step reads as passed, fired, not measured or not checked by symbol and border, not only by color.
- "LAN unstable", "One IP family" and "DNS problem" light their exit and the walk goes on; two can be lit at once.
- The tapped step shows one graph of the Probes it read, over the window the Verdict judged. The owner chose it over a small graph per Probe; losses are marks under the lines, because full-height bars hid them.
- Settling makes the walk and the Verdict differ for seconds. A step firing for less than `sustain_s` is drawn gray with a clock and a dashed route; a Finding held after its step passed keeps its exit outlined. The detail box says which.
- Rows are at least 44 pt, [Apple's touch target](https://developer.apple.com/design/human-interface-guidelines/accessibility), so the chart is about a screen tall and a tap scrolls the step's graph into view.
- Apple TV has no chart: its first screen is a monitor, and the remote would need twelve focus stops to cross it.
