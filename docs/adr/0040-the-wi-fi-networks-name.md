# 40. The Wi-Fi network's name, when asked for

**Status:** accepted; iPhone and iPad only

The owner wants the app to say which Wi-Fi it is on. [ADR 0005](0005-history-per-link.md) did without the name; a Link is still an interface and its Gateway, and the name is only shown.

- **It costs an entitlement and a permission.** iOS gives the name to an app that has Access Wi-Fi Information and [the person's precise location](https://developer.apple.com/forums/thread/679038). The other ways in, configuring the network or running a VPN or DNS profile, aren't this app's.
- **The app asks only on a tap**, on "Show the network's name" in the Public Address card, so nobody meets a location prompt they didn't call for. Declined, the app says "Wi-Fi" as before.
- **It never reads the location.** The name is held in memory and left out of the debug report.
- **The archive is signed ad hoc with the entitlement.** Exporting keeps the entitlements of the archive's signature, and [an unsigned one has none](https://developer.apple.com/forums/thread/720887). Ad hoc needs no certificate, so the archive job still holds no secret. tvOS has no such API, so its archive stays unsigned.
- **The App ID needs the capability first**, or signing a release fails (`docs/testflight.md`).
