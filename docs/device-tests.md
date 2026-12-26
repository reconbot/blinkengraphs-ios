# Device tests

What CI and the Simulator can't show. Settings → Debug → Device tests records most of them in real use and copies one report (spec `rules/device-tests.md`, ADR 0025): tests 1 and 2 from the `measure`, `phase` and `settle` lines, and 16 from `siri`. Each result goes into `docs/research/`, and the ADR named beside it takes the measured value. A sideloaded build from `main` is enough (ADR 0003).

| # | Test | How | Sets |
|---|---|---|---|
| 1 | Settle time after a return to the app | On Wi-Fi, cellular and a VPN: leave for 1 min, 10 min and 1 h, return, and note how long until every Target card shows a number with no loss | ADR 0015's 2 s |
| 2 | Lifecycle order | Leave by Home, the app switcher, the lock button and an incoming call; check the Pause in History starts within a second of leaving | ADR 0016 |
| 3 | Kill (Apple TV) | Force-quit from the app switcher, and run Xcode's memory-warning loop until iOS ends the app; relaunch: the gap draws as Paused, starting at the last save | ADR 0016 |
| 4 | Pause written under lock (no longer applies: ADR 0035) | Settings → Face ID & Passcode → Require Passcode Immediately; lock the phone with the app open; reopen: no gap missing its Pause | ADR 0016 |
| 5 | Write volume | A 1 h session at the 5 s cadence; Apple TV only since ADR 0035. The estimate is about 6 MB an hour | ADR 0016 |
| 6 | Launch with 2 h of Raw (Apple TV) | Measure 2 h, kill, relaunch: time to first frame and to the first Round | ADR 0016 |
| 7 | Cellular while on Wi-Fi | Advanced → Connection → Cellular: every check answers over the carrier, the Path's first stop says Cellular, and Settings → Cellular shows the app's data | ADR 0035 |
| 8 | Per-app cellular off | Settings → Cellular → blinkengraphs off, then Advanced → Connection → Cellular: the checks must not read as loss | ADR 0035 |
| 9 | VPN | A full-tunnel and a split-tunnel VPN: the Verdict names VPN, the Gateway still reads (from Wi-Fi), and Targets outside a split tunnel aren't measured on it | ADR 0017 |
| 10 | iCloud Private Relay | On and off: does a VPN row appear, and does System DNS change | ADR 0017 |
| 11 | HTTPS to an IP host | On Wi-Fi, the target Cloudflare shows "HTTPS IPv4" and "HTTPS IPv6" with a number, not 100% loss: the certificate's IP addresses were accepted | ADR 0019 |
| 12 | HTTPS on IPv6-only cellular | Wi-Fi off on a NAT64 carrier: `https://1.1.1.1/` reads a number or "No route", never loss. An earlier `NWConnection` to an IPv4 literal stayed in `.waiting` (`docs/research/ipv6-only-cellular.md`) | ADR 0019 |
| 13 | A target on the LAN, Local Network denied | Decline the Local Network prompt and enter the router's address: HTTPS and DNS read "Local Network is off". Allow it: "no answer yet" or a number, never loss before a first answer | ADR 0035 |
| 14 | Data used by HTTPS Probes | 1 h on cellular with the defaults; Settings → Cellular shows the app's data. Two HTTPS members open a TLS connection each second | ADR 0019, the switch's text |
| 15 | Dual SIM | Two lines, Wi-Fi off. the Public Address card reads "Cellular · SIM 1" or "SIM 2". Switch Settings → Cellular → Cellular Data to the other line: the stats and the Latency chart restart, and switching back shows the first line's results again. Note whether the number matches the slot. Name both lines in Settings → Cellular: the Public Address card, the Path's first stop and the dashed switch line on the chart show the names | ADR 0014 |
| 16 | Siri on the phone | "Check the network with blinkengraphs", with the app open and with it closed: Siri says the Verdict, and with the app closed it answers before Siri gives up. Note the time | ADR 0024's 8 s |
| 17 | A Hop Trace on Cellular | On Wi-Fi, Advanced → Connection → Cellular: the Hop Trace fills in with the carrier's routers, not the Wi-Fi Gateway. Turn cellular data off: it reads "Cellular isn't connected" | ADR 0034 |

The nine binding tests in `docs/research/multi-link-probing.md` ("For this app") go deeper on 7–10.
