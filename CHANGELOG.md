# Changelog

## [5.16.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.15.2...v5.16.0) (2027-01-02)


### Features

* every card of lookups has a button to ask again ([#194](https://github.com/reconbot/blinkengraphs-ios/issues/194)) ([2973fd9](https://github.com/reconbot/blinkengraphs-ios/commit/2973fd9a2c6ed611512fd495845222554384a718))

## [5.15.2](https://github.com/reconbot/blinkengraphs-ios/compare/v5.15.1...v5.15.2) (2027-01-02)


### Bug Fixes

* the iPhone no longer vibrates when the Verdict gets worse ([#191](https://github.com/reconbot/blinkengraphs-ios/issues/191)) ([b1e44c4](https://github.com/reconbot/blinkengraphs-ios/commit/b1e44c4ae4224c174622ded8c4b13f4cb2f50b11))

## [5.15.1](https://github.com/reconbot/blinkengraphs-ios/compare/v5.15.0...v5.15.1) (2027-01-02)


### Bug Fixes

* every screen can be read at the largest text, by VoiceOver and with Increase Contrast ([#187](https://github.com/reconbot/blinkengraphs-ios/issues/187)) ([edb2c92](https://github.com/reconbot/blinkengraphs-ios/commit/edb2c9237cc090ad317041abf85e89548ab0c9c3))

## [5.15.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.14.0...v5.15.0) (2027-01-02)


### Features

* each hostname shows its alias and addresses ([#188](https://github.com/reconbot/blinkengraphs-ios/issues/188)) ([9571770](https://github.com/reconbot/blinkengraphs-ios/commit/95717709afa9f44bd4358fdf2e004df0b69ba053))


### Bug Fixes

* leave the demo and screenshot modes out of release builds ([#185](https://github.com/reconbot/blinkengraphs-ios/issues/185)) ([fabab85](https://github.com/reconbot/blinkengraphs-ios/commit/fabab85bbde0d8a055c1e63601d9be46dbd48177))

## [5.14.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.13.0...v5.14.0) (2027-01-01)


### Features

* one list of hostnames says which are live, and a card of service records ([#184](https://github.com/reconbot/blinkengraphs-ios/issues/184)) ([6f5cd4e](https://github.com/reconbot/blinkengraphs-ios/commit/6f5cd4ee9e965f0dbc076445cb46b9d060e75791))
* the debug report says when the app last ended while on screen ([#182](https://github.com/reconbot/blinkengraphs-ios/issues/182)) ([c5de650](https://github.com/reconbot/blinkengraphs-ios/commit/c5de65000a02dde2c11d4efb92b8e663ee10154b))

## [5.13.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.12.0...v5.13.0) (2026-12-30)


### Features

* a certificate name, a server or a subdomain's domain can be made the target ([#179](https://github.com/reconbot/blinkengraphs-ios/issues/179)) ([dc9aa9f](https://github.com/reconbot/blinkengraphs-ios/commit/dc9aa9f84f00f51bd9d3b39ff43ec89b8d85f33d))


### Bug Fixes

* Cloudflare and Google are checked by name, so Domain works for them ([#180](https://github.com/reconbot/blinkengraphs-ios/issues/180)) ([1829714](https://github.com/reconbot/blinkengraphs-ios/commit/1829714a98e8c4b3d8eaa4376eff40a9aa70193f))
* public resolvers don't call one address pool different ([#177](https://github.com/reconbot/blinkengraphs-ios/issues/177)) ([8892e78](https://github.com/reconbot/blinkengraphs-ios/commit/8892e78b28d41ebefc8fb29bf09e70ba6893666c))
* the target box opens with its text selected, so typing replaces it ([#178](https://github.com/reconbot/blinkengraphs-ios/issues/178)) ([6de88a9](https://github.com/reconbot/blinkengraphs-ios/commit/6de88a9f3cc8c476e803f0610e564a730cf37ce9))


### Performance Improvements

* the unsigned IPA is stripped, and its symbols ship apart ([#175](https://github.com/reconbot/blinkengraphs-ios/issues/175)) ([65cf59f](https://github.com/reconbot/blinkengraphs-ios/commit/65cf59f432e7059d713db43f0d4e35aacd252ae1))

## [5.12.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.11.0...v5.12.0) (2026-12-28)


### Features

* a domain's public contacts are shown ([a4499b3](https://github.com/reconbot/blinkengraphs-ios/commit/a4499b3369a43ea3fa1f53ce9754ea0e5e896f29))
* provider loss is counted in pings, and blamed on nobody while the router is unseen ([a4499b3](https://github.com/reconbot/blinkengraphs-ios/commit/a4499b3369a43ea3fa1f53ce9754ea0e5e896f29))
* the debug report holds every lookup, and a lost one is tried again ([#168](https://github.com/reconbot/blinkengraphs-ios/issues/168)) ([a4499b3](https://github.com/reconbot/blinkengraphs-ios/commit/a4499b3369a43ea3fa1f53ce9754ea0e5e896f29))


### Bug Fixes

* the "Internet works" step tells the loss its headline tells ([#173](https://github.com/reconbot/blinkengraphs-ios/issues/173)) ([e2c043b](https://github.com/reconbot/blinkengraphs-ios/commit/e2c043be16c92b560e3788bf8361240b4735c21d))

## [5.11.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.10.0...v5.11.0) (2026-12-28)


### Features

* a certificate name without its certificate says when it was seen ([#169](https://github.com/reconbot/blinkengraphs-ios/issues/169)) ([6a11dd4](https://github.com/reconbot/blinkengraphs-ios/commit/6a11dd4d58534ba6449eb8d936b2c4b286ae9cbb))
* CRT scanlines show one by one, and a soft band of light rolls down ([#164](https://github.com/reconbot/blinkengraphs-ios/issues/164)) ([1222abc](https://github.com/reconbot/blinkengraphs-ios/commit/1222abca1474616350d786aaace8931f7eb79db2))
* old light fades on a CRT, and Hacker no longer glows ([#166](https://github.com/reconbot/blinkengraphs-ios/issues/166)) ([12a0788](https://github.com/reconbot/blinkengraphs-ios/commit/12a0788026f32b5830c7c216288939bbb0d604f0))


### Bug Fixes

* the target box shows what you type again ([#170](https://github.com/reconbot/blinkengraphs-ios/issues/170)) ([2fcdc56](https://github.com/reconbot/blinkengraphs-ios/commit/2fcdc562fb02085c654a719ee52f4be50efd1310))

## [5.10.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.9.0...v5.10.0) (2026-12-28)


### Features

* a domain's hostnames from public certificates ([#163](https://github.com/reconbot/blinkengraphs-ios/issues/163)) ([50deb16](https://github.com/reconbot/blinkengraphs-ios/commit/50deb1602fb096b91e910cb66a0ece5ce9f729b9))

## [5.9.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.8.0...v5.9.0) (2026-12-28)


### Features

* the Verdict's words and hosts are the spec's ([#156](https://github.com/reconbot/blinkengraphs-ios/issues/156)) ([b260692](https://github.com/reconbot/blinkengraphs-ios/commit/b26069283c83c496acb30b3f74c83d840b761527))

## [5.8.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.7.0...v5.8.0) (2026-12-28)


### Features

* CRT is a Theme of its own, with bright lines that flicker across it ([#154](https://github.com/reconbot/blinkengraphs-ios/issues/154)) ([ac6e4ff](https://github.com/reconbot/blinkengraphs-ios/commit/ac6e4ff08ddaa8712be243d860b1b80013a311ba))

## [5.7.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.6.0...v5.7.0) (2026-12-28)


### Features

* Hacker draws on a CRT ([#152](https://github.com/reconbot/blinkengraphs-ios/issues/152)) ([c7ea7a8](https://github.com/reconbot/blinkengraphs-ios/commit/c7ea7a84f4cb15a21d0e736ac481fceac619ad61))

## [5.6.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.5.1...v5.6.0) (2026-12-28)


### Features

* Domain reads registrations from whois where there is no RDAP ([#149](https://github.com/reconbot/blinkengraphs-ios/issues/149)) ([08dfc4b](https://github.com/reconbot/blinkengraphs-ios/commit/08dfc4bbbdcfa4ea5f04feb729ac36443e8f6c76))
* Email lists every server the SPF record allows ([#147](https://github.com/reconbot/blinkengraphs-ios/issues/147)) ([3d34eab](https://github.com/reconbot/blinkengraphs-ios/commit/3d34eab70b2d739b7c02afcdd2a651bea1b7b5c1))
* Hacker's text, dots and graph lines glow ([#150](https://github.com/reconbot/blinkengraphs-ios/issues/150)) ([154934f](https://github.com/reconbot/blinkengraphs-ios/commit/154934f29b33f64aadfe397a5e5f95530b56308b))
* the Domain view names the services in TXT records, and a tap copies values ([#145](https://github.com/reconbot/blinkengraphs-ios/issues/145)) ([40c7b9e](https://github.com/reconbot/blinkengraphs-ios/commit/40c7b9ee264328db8f398de6fb7f33d2e2f9c747))


### Bug Fixes

* a target losing on one IP version says which, and that the other is fine ([#151](https://github.com/reconbot/blinkengraphs-ios/issues/151)) ([d23b329](https://github.com/reconbot/blinkengraphs-ios/commit/d23b3292fc9a3b86ecacdb41648e8c31a0b081ff))
* Apple TV's answer holds still as the latency changes, over a one-minute graph ([#148](https://github.com/reconbot/blinkengraphs-ios/issues/148)) ([158b8f2](https://github.com/reconbot/blinkengraphs-ios/commit/158b8f27bff0495ee6a4d158dc6c8bd0d6760148))

## [5.5.1](https://github.com/reconbot/blinkengraphs-ios/compare/v5.5.0...v5.5.1) (2026-12-27)


### Bug Fixes

* Email says the From address can be forged, not that anyone can send ([#143](https://github.com/reconbot/blinkengraphs-ios/issues/143)) ([f357305](https://github.com/reconbot/blinkengraphs-ios/commit/f35730509e7a74b64b35b8fa4d64490c8da7664c))
* keep odd text from other people's servers in its place ([#142](https://github.com/reconbot/blinkengraphs-ios/issues/142)) ([cf21b3a](https://github.com/reconbot/blinkengraphs-ios/commit/cf21b3ab9f3536ff6d2288ec6b0723eaf484fe26))

## [5.5.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.4.0...v5.5.0) (2026-12-27)


### Features

* Apple TV is one page about one target, and the provider goes by its name ([#133](https://github.com/reconbot/blinkengraphs-ios/issues/133)) ([0e70253](https://github.com/reconbot/blinkengraphs-ios/commit/0e702535ffcdd789822036f030f85d52c58fca31))
* the Domain view names what a website was made with ([#138](https://github.com/reconbot/blinkengraphs-ios/issues/138)) ([65afdca](https://github.com/reconbot/blinkengraphs-ios/commit/65afdca26238dd8f18f56d66e873220041bf44a3))
* the Email view shows the domain's brand logo ([#134](https://github.com/reconbot/blinkengraphs-ios/issues/134)) ([fbdfc2b](https://github.com/reconbot/blinkengraphs-ios/commit/fbdfc2b52383e124836598023100c99a4e882a5a))


### Bug Fixes

* Built with's closed rows take a tap anywhere, and CI draws them ([#140](https://github.com/reconbot/blinkengraphs-ios/issues/140)) ([340d331](https://github.com/reconbot/blinkengraphs-ios/commit/340d331055788b0bb1ecf5bcec74f88718e26267))
* limits on what the lookups read, contact and draw ([#141](https://github.com/reconbot/blinkengraphs-ios/issues/141)) ([458a759](https://github.com/reconbot/blinkengraphs-ios/commit/458a759eb5cb06be71dbadbb41b2b38be4b4c88a))

## [5.4.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.3.0...v5.4.0) (2026-12-27)


### Features

* the Domain view names who runs a site, its address, DNS and mail ([#132](https://github.com/reconbot/blinkengraphs-ios/issues/132)) ([314264a](https://github.com/reconbot/blinkengraphs-ios/commit/314264a10a9bd28e7cb6da351d995e44e7b2a3ac))
* the Email view checks a domain's brand logo and its certificate (BIMI) ([#130](https://github.com/reconbot/blinkengraphs-ios/issues/130)) ([c24520c](https://github.com/reconbot/blinkengraphs-ios/commit/c24520c8919b48decf2a51681b37b19f353b62eb))

## [5.3.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.2.0...v5.3.0) (2026-12-27)


### Features

* a Services view finds what runs on a host's common ports ([#128](https://github.com/reconbot/blinkengraphs-ios/issues/128)) ([2532fcc](https://github.com/reconbot/blinkengraphs-ios/commit/2532fccfa178a4d134f1c7b67800b6eeb5ba30ba))
* check all of an SPF record against RFC 7208 ([#126](https://github.com/reconbot/blinkengraphs-ios/issues/126)) ([f6dd8db](https://github.com/reconbot/blinkengraphs-ios/commit/f6dd8db399120d2abe9d6f9b6e4bb49e6a34f493))
* judge the internet by two hosts, never the target ([#120](https://github.com/reconbot/blinkengraphs-ios/issues/120)) ([de2c224](https://github.com/reconbot/blinkengraphs-ios/commit/de2c22441eb38dddd6fcfa4f8c1859ea60375d2f))
* show the Wi-Fi network's name when asked for ([#125](https://github.com/reconbot/blinkengraphs-ios/issues/125)) ([e2dbbb2](https://github.com/reconbot/blinkengraphs-ios/commit/e2dbbb25b370a55ec3b29ba2bc4faf624b57e75e))
* web certificate, mail encryption policy, DNS spread, DNSSEC and network owner ([#127](https://github.com/reconbot/blinkengraphs-ios/issues/127)) ([9c4a962](https://github.com/reconbot/blinkengraphs-ios/commit/9c4a962e24bb498e1287f73e5c4cee7ccda8e685))


### Bug Fixes

* loss on the local network is not blamed on the ISP ([#122](https://github.com/reconbot/blinkengraphs-ios/issues/122)) ([4fb90c1](https://github.com/reconbot/blinkengraphs-ios/commit/4fb90c1428f31a8f59441da0c0637528f9d58b3b))
* the mail test no longer crashes, and target search, speed test and Debug reworked ([#124](https://github.com/reconbot/blinkengraphs-ios/issues/124)) ([e316ee0](https://github.com/reconbot/blinkengraphs-ios/commit/e316ee07cf757824e21c289e223ceb5cddd2ed44))

## [5.2.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.1.0...v5.2.0) (2026-12-26)


### Features

* Domain and Email views, the target's addresses, and a speed test ([#119](https://github.com/reconbot/blinkengraphs-ios/issues/119)) ([580aa34](https://github.com/reconbot/blinkengraphs-ios/commit/580aa34d1d35cc6cbf1d4db2ac5604211bcc7f8e))
* plain Verdict, a graph that scrolls back, and one address card ([#116](https://github.com/reconbot/blinkengraphs-ios/issues/116)) ([9016de8](https://github.com/reconbot/blinkengraphs-ios/commit/9016de8e936a578dac9743789fd2e09e46497b24))
* read a domain's DNS, registration and mail records ([#118](https://github.com/reconbot/blinkengraphs-ios/issues/118)) ([9295d82](https://github.com/reconbot/blinkengraphs-ios/commit/9295d82149538864efdadcfd48c693c83959deba))

## [5.1.0](https://github.com/reconbot/blinkengraphs-ios/compare/v5.0.0...v5.1.0) (2026-12-26)


### Features

* Apple TV opens on why the internet isn't working ([#114](https://github.com/reconbot/blinkengraphs-ios/issues/114)) ([1a7fcfe](https://github.com/reconbot/blinkengraphs-ios/commit/1a7fcfe50c3427e5921832d11f0c7ef3e9e1928c))

## [5.0.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.12.0...v5.0.0) (2026-12-26)


### ⚠ BREAKING CHANGES

* on iPhone and iPad the app no longer keeps History between launches, and Probe lists, longer ranges and side-by-side networks are gone. Apple TV is unchanged.

### Features

* the iPhone and iPad app measures one target ([#112](https://github.com/reconbot/blinkengraphs-ios/issues/112)) ([f246aab](https://github.com/reconbot/blinkengraphs-ios/commit/f246aaba9e7a55dc0fc08d8670528998965aa07f))

## [4.12.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.11.0...v4.12.0) (2026-12-26)


### Features

* Settings opens the privacy policy, and Apple TV shows its text ([#110](https://github.com/reconbot/blinkengraphs-ios/issues/110)) ([7ac6525](https://github.com/reconbot/blinkengraphs-ios/commit/7ac6525944ce99094961d97d8527a9bf9efa5fb7))

## [4.11.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.10.1...v4.11.0) (2026-12-26)


### Features

* latency is p95 of the last 10 s, in the Verdict and the Path too ([#106](https://github.com/reconbot/blinkengraphs-ios/issues/106)) ([26fc7e4](https://github.com/reconbot/blinkengraphs-ios/commit/26fc7e42b1a1deed5c26f29038f6361d3ed233f2))

## [4.10.1](https://github.com/reconbot/blinkengraphs-ios/compare/v4.10.0...v4.10.1) (2026-12-26)


### Bug Fixes

* a Probe set to Wi-Fi, Cellular or Ethernet keeps running while iOS switches networks ([#103](https://github.com/reconbot/blinkengraphs-ios/issues/103)) ([ebf63df](https://github.com/reconbot/blinkengraphs-ios/commit/ebf63df19bcfaaa893a59dca56fef448d424c7e4))

## [4.10.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.9.2...v4.10.0) (2026-12-25)


### Features

* a Probe or Hop Trace can be set to Wi-Fi, Cellular or Ethernet ([#101](https://github.com/reconbot/blinkengraphs-ios/issues/101)) ([1a84a55](https://github.com/reconbot/blinkengraphs-ios/commit/1a84a554568219ee39540cab95b869f0b7e86be8))


### Bug Fixes

* build with the iOS 27 and tvOS 27 SDKs ([#99](https://github.com/reconbot/blinkengraphs-ios/issues/99)) ([eb1889b](https://github.com/reconbot/blinkengraphs-ios/commit/eb1889b9af6e0aeccad5ac1bb7cebc8baa4370a8))

## [4.9.2](https://github.com/reconbot/blinkengraphs-ios/compare/v4.9.1...v4.9.2) (2026-12-24)


### Bug Fixes

* every graph scrolls, and a line ends in a solid dot ([#96](https://github.com/reconbot/blinkengraphs-ios/issues/96)) ([7e5e947](https://github.com/reconbot/blinkengraphs-ios/commit/7e5e947d798588ce53e8200a40f6e36328b4e4eb))
* graphs stay live under a scroll, and lines end without a dot ([#98](https://github.com/reconbot/blinkengraphs-ios/issues/98)) ([3d89386](https://github.com/reconbot/blinkengraphs-ios/commit/3d89386f4e88e37240ec2f312171455fc51c7fe1))

## [4.9.1](https://github.com/reconbot/blinkengraphs-ios/compare/v4.9.0...v4.9.1) (2026-12-24)


### Bug Fixes

* the graphs load without jumps, and Paused is quiet ([#95](https://github.com/reconbot/blinkengraphs-ios/issues/95)) ([174294e](https://github.com/reconbot/blinkengraphs-ios/commit/174294e637b0eaee8efffa0f823ddff1d932a4f9))
* the Latency chart scrolls smoothly ([#93](https://github.com/reconbot/blinkengraphs-ios/issues/93)) ([b7c0e32](https://github.com/reconbot/blinkengraphs-ios/commit/b7c0e3209d5c329ac6ae45b84d9a77e01688dd90))

## [4.9.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.8.0...v4.9.0) (2026-12-24)


### Features

* releases go to TestFlight for iPhone, iPad and Apple TV ([#86](https://github.com/reconbot/blinkengraphs-ios/issues/86)) ([19fe80e](https://github.com/reconbot/blinkengraphs-ios/commit/19fe80e718723f53657b056856a2a7f5c55d8f43))


### Bug Fixes

* the bundle ID is net.rbrtr.blinkengraphs ([#91](https://github.com/reconbot/blinkengraphs-ios/issues/91)) ([fe8444b](https://github.com/reconbot/blinkengraphs-ios/commit/fe8444bba46f6cd496ee3983f749052e14dab28f))

## [4.8.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.7.0...v4.8.0) (2026-12-23)


### Features

* the Verdict opens into a flow chart, and is never green unmeasured ([#83](https://github.com/reconbot/blinkengraphs-ios/issues/83)) ([aefe845](https://github.com/reconbot/blinkengraphs-ios/commit/aefe845e23ac8b32024325a45364725e2f961862))


### Bug Fixes

* a Probe's address keeps its case under the flow chart ([#85](https://github.com/reconbot/blinkengraphs-ios/issues/85)) ([4e55071](https://github.com/reconbot/blinkengraphs-ios/commit/4e5507118eff1dbbcd1de65315e92c5a47b93fbf))

## [4.7.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.6.0...v4.7.0) (2026-12-22)


### Features

* a latency graph under each Hop ([#80](https://github.com/reconbot/blinkengraphs-ios/issues/80)) ([d7fabef](https://github.com/reconbot/blinkengraphs-ios/commit/d7fabef58bef80fb8a6343f7f338cc9de31176d0))

## [4.6.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.5.0...v4.6.0) (2026-12-21)


### Features

* the Path, from this iPhone or Apple TV to the internet, under Connection ([#78](https://github.com/reconbot/blinkengraphs-ios/issues/78)) ([01695bb](https://github.com/reconbot/blinkengraphs-ios/commit/01695bb769df4e398668f9ef77d84bcd6aa72785))

## [4.5.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.4.1...v4.5.0) (2026-12-21)


### Features

* Apple TV network name, local addresses, and full-screen Settings ([#76](https://github.com/reconbot/blinkengraphs-ios/issues/76)) ([9874ee5](https://github.com/reconbot/blinkengraphs-ios/commit/9874ee5b079937df5b8b33625e1787a0f22de827))

## [4.4.1](https://github.com/reconbot/blinkengraphs-ios/compare/v4.4.0...v4.4.1) (2026-12-21)


### Bug Fixes

* Device tests' steps stay open; diagnostics can be cleared and drop older builds' reports ([#74](https://github.com/reconbot/blinkengraphs-ios/issues/74)) ([666bd47](https://github.com/reconbot/blinkengraphs-ios/commit/666bd471defd26029f45e644efce0eb1cfe280bd))

## [4.4.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.3.0...v4.4.0) (2026-12-20)


### Features

* Apple TV app ([#68](https://github.com/reconbot/blinkengraphs-ios/issues/68)) ([52eeca7](https://github.com/reconbot/blinkengraphs-ios/commit/52eeca7c2c352eb70ba41ccce80e5dfd2bef992e))
* show the Verdict as a Live Activity on CarPlay, a Siri action that says it, and Device Tests ([#70](https://github.com/reconbot/blinkengraphs-ios/issues/70)) ([b2051ce](https://github.com/reconbot/blinkengraphs-ios/commit/b2051ce6e8591a72191e835dbe3f550ba235e905))


### Bug Fixes

* remove the Live Activity, name Paused bands and the Probe behind a Link's loss ([#73](https://github.com/reconbot/blinkengraphs-ios/issues/73)) ([1d238bc](https://github.com/reconbot/blinkengraphs-ios/commit/1d238bc3b6f0925eb8f27b0ba768aabe99d51189))

## [4.3.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.2.0...v4.3.0) (2026-12-20)


### Features

* Sign in button on a Captive Portal Finding ([#66](https://github.com/reconbot/blinkengraphs-ios/issues/66)) ([946d376](https://github.com/reconbot/blinkengraphs-ios/commit/946d376f261026e81401be8f3d0e5f11c63f1d21))

## [4.2.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.1.0...v4.2.0) (2026-12-20)


### Features

* **app:** name each SIM and label route-change markers ([#59](https://github.com/reconbot/blinkengraphs-ios/issues/59)) ([716ef22](https://github.com/reconbot/blinkengraphs-ios/commit/716ef220c1c524dfb26f8da4b06266a3f682dc08))
* follow spec 13.2.0 on kit 4.1.0: the Verdict settles ([#61](https://github.com/reconbot/blinkengraphs-ios/issues/61)) ([02f4ecb](https://github.com/reconbot/blinkengraphs-ios/commit/02f4ecbf1de3a8085c013846ed10fedf7ab1c9fa))


### Bug Fixes

* Probe cards keep colors of their own; offline and sign-in states read plainly ([#65](https://github.com/reconbot/blinkengraphs-ios/issues/65)) ([54a710a](https://github.com/reconbot/blinkengraphs-ios/commit/54a710afd2089ebd1e770cd5ceff4a7cf0d5c616))

## [4.1.0](https://github.com/reconbot/blinkengraphs-ios/compare/v4.0.0...v4.1.0) (2026-12-09)


### Features

* **app:** Settings is one page, laid out as the Windows pane is ([#57](https://github.com/reconbot/blinkengraphs-ios/issues/57)) ([93b0e53](https://github.com/reconbot/blinkengraphs-ios/commit/93b0e53c825262dbcd480dcd9b763fbaa6103386))

## [4.0.0](https://github.com/reconbot/blinkengraphs-ios/compare/v3.3.0...v4.0.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* History and saved Targets from earlier versions are deleted on first launch, as the spec's upgrade rule says.

### Features

* **app:** follow spec 10.2.0 on kit 3.1.0 ([#56](https://github.com/reconbot/blinkengraphs-ios/issues/56)) ([029aac1](https://github.com/reconbot/blinkengraphs-ios/commit/029aac1e55cf2ac2888362dbab5b2c68f14a71a7))
* follow spec 10.0.0 on the shared kit: Probes as URLs, HTTPS, Themes ([#54](https://github.com/reconbot/blinkengraphs-ios/issues/54)) ([c74b3f2](https://github.com/reconbot/blinkengraphs-ios/commit/c74b3f290486b64331dfba3436a681ba27191c17))


### Bug Fixes

* **app:** keep the "your traffic" chip on one line ([#51](https://github.com/reconbot/blinkengraphs-ios/issues/51)) ([03d2abe](https://github.com/reconbot/blinkengraphs-ios/commit/03d2abe07fd45b99a5aa718947b33be59283f35a))
* **app:** pin kit 3.0.0 and two cosmetic fixes ([#55](https://github.com/reconbot/blinkengraphs-ios/issues/55)) ([908e71d](https://github.com/reconbot/blinkengraphs-ios/commit/908e71d62f4d0ea76df692925aa1a9bfa5170e6a))

## [3.3.0](https://github.com/reconbot/blinkengraphs-ios/compare/v3.2.0...v3.3.0) (2026-11-23)


### Features

* follow spec 6.2.0: platform-neutral Local Metrics, a Pause at first launch, system_dns_domain ([#50](https://github.com/reconbot/blinkengraphs-ios/issues/50)) ([1d76f83](https://github.com/reconbot/blinkengraphs-ios/commit/1d76f83b3dbed7efa9f61f26794712c133af2a1f))


### Bug Fixes

* Targets keep one row each, System DNS measures DNS only; tap a Public Address to copy it ([#46](https://github.com/reconbot/blinkengraphs-ios/issues/46)) ([55c915f](https://github.com/reconbot/blinkengraphs-ios/commit/55c915f1d93ff2ab31977710ec348fbf0b64c84a))
* the latency chart draws off the main actor without trapping ([#49](https://github.com/reconbot/blinkengraphs-ios/issues/49)) ([a6bec5c](https://github.com/reconbot/blinkengraphs-ios/commit/a6bec5c032fa943b1fd770a7adebf3b84a83be1f))

## [3.2.0](https://github.com/reconbot/blinkengraphs-ios/compare/v3.1.0...v3.2.0) (2026-11-23)


### Features

* History that crashes launch twice in a row is deleted ([#44](https://github.com/reconbot/blinkengraphs-ios/issues/44)) ([37ee200](https://github.com/reconbot/blinkengraphs-ios/commit/37ee200ad7e953bbba5fd189fed88fc3cdea69e4))


### Bug Fixes

* launch no longer crashes when no History is saved yet ([#42](https://github.com/reconbot/blinkengraphs-ios/issues/42)) ([789068f](https://github.com/reconbot/blinkengraphs-ios/commit/789068fe83a2a6599e47ae6fd20125ce5363e942))

## [3.1.0](https://github.com/reconbot/blinkengraphs-ios/compare/v3.0.0...v3.1.0) (2026-11-22)


### Features

* a Networks card; the chart shows one network or compares them ([#40](https://github.com/reconbot/blinkengraphs-ios/issues/40)) ([4a8da9f](https://github.com/reconbot/blinkengraphs-ios/commit/4a8da9f90130a8dc100eaddd271c6463e90e01cd))
* History survives a relaunch; a kill leaves a Pause from the last save ([#37](https://github.com/reconbot/blinkengraphs-ios/issues/37)) ([2affa15](https://github.com/reconbot/blinkengraphs-ios/commit/2affa1516aeadb45351f2e9a48f711f415656c01))
* measure every active Link, each pinned to its interface ([#38](https://github.com/reconbot/blinkengraphs-ios/issues/38)) ([0f96625](https://github.com/reconbot/blinkengraphs-ios/commit/0f96625222e394ecb02e5c0c18e806d226bf0b49))

## [3.0.0](https://github.com/reconbot/blinkengraphs-ios/compare/v2.0.0...v3.0.0) (2026-11-22)


### ⚠ BREAKING CHANGES

* stored Rollups are deleted and history restarts empty.

### Features

* clearer Target editor (preset autocomplete, TCP toggle, DNS transport) ([#32](https://github.com/reconbot/blinkengraphs-ios/issues/32)) ([c2b6053](https://github.com/reconbot/blinkengraphs-ios/commit/c2b6053c4001846979341c10873f285669c694cc))
* follow spec 5.2.0: History is Raw plus Archives, Pauses, stats from now ([#35](https://github.com/reconbot/blinkengraphs-ios/issues/35)) ([56f3504](https://github.com/reconbot/blinkengraphs-ios/commit/56f35046c169aeae4e6a55306c77f5d7267138e6))
* Probes wait for the network to settle; MetricKit diagnostics ([#30](https://github.com/reconbot/blinkengraphs-ios/issues/30)) ([066eb9c](https://github.com/reconbot/blinkengraphs-ios/commit/066eb9cc23cfdbcbc8607d60e95cffc84477d628))


### Bug Fixes

* leaving the app no longer clears the graph or reports false loss ([#28](https://github.com/reconbot/blinkengraphs-ios/issues/28)) ([3bdb64d](https://github.com/reconbot/blinkengraphs-ios/commit/3bdb64d9196fc01df4777a7adb8e2e719a290836))

## [2.0.0](https://github.com/reconbot/blinkengraphs-ios/compare/v1.0.0...v2.0.0) (2026-11-22)


### ⚠ BREAKING CHANGES

* the app follows spec 3.0.0: whole-millisecond RTTs, history graphs per rules/history.md, p95 readouts by default.

### Features

* follow spec 3.0.0 ([#27](https://github.com/reconbot/blinkengraphs-ios/issues/27)) ([ef98ccb](https://github.com/reconbot/blinkengraphs-ios/commit/ef98ccb43811484b60c53f267f41eecf4e074b41))
* history follows spec 2.0.0 rules/history.md ([#25](https://github.com/reconbot/blinkengraphs-ios/issues/25)) ([9f2fc23](https://github.com/reconbot/blinkengraphs-ios/commit/9f2fc23659d0860d7092530985c8dad5d8d66327))

## [1.0.0](https://github.com/reconbot/blinkengraphs-ios/compare/v0.1.0...v1.0.0) (2026-11-22)


### Features

* 1h/24h/7d history, p95 graphs and readout settings, smooth scrolling, screenshots on PRs ([#19](https://github.com/reconbot/blinkengraphs-ios/issues/19)) ([aaa56a1](https://github.com/reconbot/blinkengraphs-ios/commit/aaa56a1f24470560ec453358b855cade02af27ca))
* Copy and Share a text report, with a redacted variant; skip translated Hop Traces ([#14](https://github.com/reconbot/blinkengraphs-ios/issues/14)) ([f982da0](https://github.com/reconbot/blinkengraphs-ios/commit/f982da08340eed7663054d197446ec70ce7985ff))
* dashboard redesign, light and dark with a Theme setting, app icon from the spec ([#18](https://github.com/reconbot/blinkengraphs-ios/issues/18)) ([f06bf09](https://github.com/reconbot/blinkengraphs-ios/commit/f06bf09b69e6b4a563c988f96e8ec88057d707db))
* editable Targets, smooth scrolling, system DNS, Captive Portal, Public Address, release-please ([#20](https://github.com/reconbot/blinkengraphs-ios/issues/20)) ([02c79ac](https://github.com/reconbot/blinkengraphs-ios/commit/02c79acc65598c467e157fe8234c44d2ac57417e))
* graph aggregate per-minute storage and histogram ([#11](https://github.com/reconbot/blinkengraphs-ios/issues/11)) ([faa457c](https://github.com/reconbot/blinkengraphs-ios/commit/faa457cd4f63dec7db3669e1573487a30394e7e4))
* ICMP, DNS and Gateway Probes, Hop Trace, and path state ([#6](https://github.com/reconbot/blinkengraphs-ios/issues/6)) ([4ea8a31](https://github.com/reconbot/blinkengraphs-ios/commit/4ea8a31b371f2132279adf20e95391e49d876dee))
* merge defaults.override.json over the spec's shared defaults; pin spec v1.2.0 ([#10](https://github.com/reconbot/blinkengraphs-ios/issues/10)) ([4cd8040](https://github.com/reconbot/blinkengraphs-ios/commit/4cd804034ce03e30b71064add1a2deee6da08c4b))
* name the VPN in the Verdict; collapse a Hop Trace's silent tail; pin spec v1.5.0 ([#16](https://github.com/reconbot/blinkengraphs-ios/issues/16)) ([c90798a](https://github.com/reconbot/blinkengraphs-ios/commit/c90798a78b7691eb88ad943860512c454ba11af0))
* Offline, IPv6 Probes and Hop Trace, per-family Verdict rule, Hop names; pin spec v1.4.0 ([#13](https://github.com/reconbot/blinkengraphs-ios/issues/13)) ([636e743](https://github.com/reconbot/blinkengraphs-ios/commit/636e74346e354eebfa8cf8023baef8a6cd846ef3))
* show cellular radio technology, IPv4/IPv6/DNS support and link quality ([#7](https://github.com/reconbot/blinkengraphs-ios/issues/7)) ([2f20a0a](https://github.com/reconbot/blinkengraphs-ios/commit/2f20a0a92a6d116c12923862c9b077c866937e6b))
* Swift rules engine passing every spec vector, app skeleton, CI ([#5](https://github.com/reconbot/blinkengraphs-ios/issues/5)) ([f701ee3](https://github.com/reconbot/blinkengraphs-ios/commit/f701ee354f631c886ffcde7a4517bd17644edb50))


### Bug Fixes

* a fresh ICMP identifier per echo so concurrent sockets can't take each other's replies ([#17](https://github.com/reconbot/blinkengraphs-ios/issues/17)) ([2ea1592](https://github.com/reconbot/blinkengraphs-ios/commit/2ea15926055e514f5fcb5d406b0763d73b4e731b))
* per-Link History, no Gateway on 464XLAT, ICMP never denied; diagnostics probe Quad9 ([#9](https://github.com/reconbot/blinkengraphs-ios/issues/9)) ([0441708](https://github.com/reconbot/blinkengraphs-ios/commit/044170841ba3e79b0377db72f8dac5e137536dd7))
* report columns fit long hostnames; offline report details; real app version ([#15](https://github.com/reconbot/blinkengraphs-ios/issues/15)) ([01a4d0f](https://github.com/reconbot/blinkengraphs-ios/commit/01a4d0fc47b63b05dd99bb7a81928a73786d2c38))
* TCP Probe uses a BSD socket so IPv4 Targets work on IPv6-only cellular ([#12](https://github.com/reconbot/blinkengraphs-ios/issues/12)) ([9045984](https://github.com/reconbot/blinkengraphs-ios/commit/9045984838236f52650f6b8c52a0f41a43ebc337))
