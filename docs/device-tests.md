# Device tests

What CI and the Simulator can't show. Settings → Device tests records most of them in real use and copies one report (spec `rules/device-tests.md`, ADR 0025): tests 1 and 2 from the `measure`, `phase` and `settle` lines, 16 from `phase`, `audio`, `live` and `screen`, and 17 and 18 from `siri`. Each result goes into `docs/research/`, and the ADR named beside it takes the measured value. A sideloaded build from `main` is enough (ADR 0003).

| # | Test | How | Sets |
|---|---|---|---|
| 1 | Settle time after a return to the app | On Wi-Fi, cellular and a VPN: leave for 1 min, 10 min and 1 h, return, and note how long until every Target card shows a number with no loss | ADR 0015's 2 s |
| 2 | Lifecycle order | Leave by Home, the app switcher, the lock button and an incoming call; check the Pause in History starts within a second of leaving | ADR 0016 |
| 3 | Kill | Force-quit from the app switcher, and run Xcode's memory-warning loop until iOS ends the app; relaunch: the gap draws as Paused, starting at the last save | ADR 0016 |
| 4 | Pause written under lock | Settings → Face ID & Passcode → Require Passcode Immediately; lock the phone with the app open; reopen: no gap missing its Pause | ADR 0016 |
| 5 | Write volume | A 1 h session at the 5 s cadence; MetricKit `MXDiskIOMetric` from the Report menu's diagnostics. The estimate is about 6 MB an hour | ADR 0016 |
| 6 | Launch with 2 h of Raw | Measure 2 h, kill, relaunch: time to first frame and to the first Round | ADR 0016 |
| 7 | Cellular beside Wi-Fi | Turn on "Measure cellular while on Wi-Fi": the Cellular row fills in, and Settings → Cellular shows the app's data. Compare with the 20–55 MB an hour the switch quotes | ADR 0017, the switch's text |
| 8 | Per-app cellular off | Settings → Cellular → blinkengraphs off, then turn the app's switch on: the row must not read as loss | ADR 0017 |
| 9 | VPN | A full-tunnel and a split-tunnel VPN: the Verdict names VPN, the Gateway still reads (from Wi-Fi), and Targets outside a split tunnel aren't measured on it | ADR 0017 |
| 10 | iCloud Private Relay | On and off: does a VPN row appear, and does System DNS change | ADR 0017 |
| 11 | HTTPS to an IP host | On Wi-Fi, the "Cloudflare IPv4" and "Cloudflare IPv6" cards show an HTTPS row with a number, not 100% loss: the certificate's IP addresses were accepted | ADR 0019 |
| 12 | HTTPS on IPv6-only cellular | Wi-Fi off on a NAT64 carrier: `https://1.1.1.1/` reads a number or "No route", never loss. An earlier `NWConnection` to an IPv4 literal stayed in `.waiting` (`docs/research/ipv6-only-cellular.md`) | ADR 0019 |
| 13 | HTTPS to the Gateway, Local Network denied | Add `https://gateway/` to Default, decline the Local Network prompt: the row reads "LAN denied". Allow it: 100% loss, since a router's certificate can't be checked | ADR 0019 |
| 14 | Data used by HTTPS Probes | 1 h on cellular with the defaults; Settings → Cellular shows the app's data. Two HTTPS members open a TLS connection each second | ADR 0019, the switch's text |
| 15 | Dual SIM | Two lines, Wi-Fi off. The chip reads "Cellular 5G SIM 1" or "SIM 2". Switch Settings → Cellular → Cellular Data to the other line: the stats restart, the Latency chart starts a new History, and switching back shows the first line's History again. Reboot: each line still finds its own History (the identifier must be stable). Note whether the number matches the slot. Name both lines in Settings → Cellular: the chip, the Networks row and the dashed switch line on the 1m chart show the names | ADR 0014 |
| 16 | CarPlay, app open | iOS 26, phone unlocked on the dash, charging, app open; connect CarPlay. The app keeps measuring (the 1m graph has no Paused gap), the screen stays on, and the CarPlay Dashboard shows the Verdict; it changes within 10 s of the phone's. Lock the phone: CarPlay reads Stale within 30 s | ADR 0024 |
| 17 | Siri on the phone | "Check the network with blinkengraphs", with the app open and with it closed: Siri says the Verdict, and with the app closed it answers before Siri gives up. Note the time | ADR 0024's 8 s |
| 18 | Siri in CarPlay | The same phrase through the car's Siri: does it run and speak, or refuse while driving | ADR 0024 |

The nine binding tests in `docs/research/multi-link-probing.md` ("For this app") go deeper on 7–10.
