# 42. Apple TV is one page about one target

**Status:** accepted; it replaces Details in [ADR 0036](0036-apple-tv-answers-why.md) and, for Apple TV, [ADR 0016](0016-history-on-disk.md), the Probe editor of [ADR 0019](0019-spec-10-probes-as-urls-on-the-shared-kit.md) and the editable Probes of [ADR 0023](0023-apple-tv-in-this-repo.md)

Details was the iPhone app from before [ADR 0035](0035-one-target-on-iphone.md): two Verdicts, chips, Networks, a second Path and a wall of Probes, one button away from a screen that had already answered. The owner asked for the iPhone's Connection view and nothing else, under the answer.

- **One page.** The answer, the Path and the graph fill the first screen. Below it, a scroll of the remote away, are the Verdict's steps, the target's checks, the provider with the public addresses, and the Hop Traces. The first screen stops short of the edge so that "Details" shows under it. The app opens with focus on Test speed, and focus returning to the first screen scrolls it to the top, since tvOS scrolls only until the focused card shows. `RemoteTests/` presses the remote in the simulator to check both, since a drawn screenshot has no focus.
- **The graph has two lines, one minute and a legend.** Router and target: a rise in both is the Wi-Fi's, a rise in the target's alone is past the router. The checks below have a small graph each. It showed five minutes at first; the owner asked for one, as on iPhone.
- **A live number never moves the page.** "9 ms" becoming "12 ms" wrapped a sentence onto a second line, and the graph below it jumped. A sentence with a live number ends its line, and `SteadyText` holds the room three digits need, on iPhone too.
- **Less on the first screen.** The Path has no graphs of its own, and "Your internet is working" suggests nothing to try.
- **The Speed card is a button.** It is on the first screen before any test, since the owner found the empty card the best invitation to run one.
- **The graph and the Speed card end level**, at the bottom of the first screen, whatever the Speed card says. The owner asked for it.
- **Settings is a gear at the top right.** Apple's guidelines give Settings no fixed place on tvOS, but name a settings icon as something [a tab bar](https://developer.apple.com/design/human-interface-guidelines/tab-bars) at the top can hold. This app has no tabs, so the gear stands alone where the bar would end.
- **No Probes of one's own, and no History on disk**, as on iPhone. The first launch of this version deletes what earlier ones kept.
- **The built-in dark Theme is drawn on black.** Its near-black surfaces, right on a phone's screen, glowed bright blue on the owner's TV. The other Themes keep their colors, since they were picked for them.
- **The Privacy Policy is one text view.** SwiftUI's ScrollView moves only from one focusable view to the next, which made each paragraph a stop.

Limit: tvOS has no way to read [the Wi-Fi network's name](0040-the-wi-fi-networks-name.md). [`NEHotspotNetwork`](https://developer.apple.com/documentation/networkextension/nehotspotnetwork) and [its entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.wifi-info) leave tvOS out.
