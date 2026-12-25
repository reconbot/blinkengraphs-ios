# 34. A Probe, Hop Traces included, picks its connection

**Status:** accepted

The spec's `via` sets any network Probe to one adapter. This app refused it, because iOS names interfaces `en0` and `pdp_ip0`, so a Hop Trace could only follow the default route. The spec now names an adapter by its kind on Apple platforms (`rules/probe.md`, "Parameters"), which a person can pick.

- **The Probe editor has a Connection picker:** Automatic, Wi-Fi, Cellular (iPhone) or Ethernet. It writes `via` into the URL, so the URL stays the Probe's whole identity.
- **Picking Cellular is consent.** The Probe runs there while Wi-Fi carries the default route, whatever "Measure cellular while on Wi-Fi" says; the picker says it uses the data plan.
- **Its card, graph line and hop table show its own Link's results,** whichever Link carries the default route. While that connection is off they say so.
- **Diagnostics stays on the default route** (ADR 0014), so its members have no picker. To trace another connection, add a Hop Trace to a group.
- **A Hop Trace never runs on every Link.** Automatic is the default route alone.
