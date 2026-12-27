# 37. A speed test, when asked for

**Status:** accepted

Weak Wi-Fi resends what it loses, so it can pass every ping and still be too slow for video. The checks send a few packets a second and can't see that. The owner asked for a speed test against a generic service.

- **It downloads from `speed.cloudflare.com/__down`, then uploads zeros to `/__up`**, a host the app's checks already share an owner with, and the addresses [Cloudflare's own open-source client](https://github.com/cloudflare/speedtest) uses. Cloudflare documents [tokens](https://developers.cloudflare.com/network-quality/guides/authorization-tokens/) for businesses running tests on their own account, and doesn't say what it promises anyone without one. If it refuses, the card says so.
- **Not M-Lab**, whose servers are open to any app: it [publishes the address](https://www.measurementlab.net/aup/) of everyone who tests.
- **Only on a button.** Each direction takes up to 8 s, and 200 MB down or 100 MB up. The first 2 s are left out, while TCP speeds up and, for upload, the system's send buffers fill. An upload that fails leaves the download's result standing.
- **Under 8 Mbps down is slow**, [Apple's figure for HD](https://support.apple.com/en-us/118405). With nothing else wrong, that becomes the answer. The app can't tell which side of the router is slow, so it suggests comparing with a phone beside the TV.
- **The router's ping is shown before and during the test.** One that jumps while the test runs points at the Wi-Fi. It is shown, not judged: routers answer pings [after forwarding traffic](https://blog.ipspace.net/2009/05/ping-priority-on-cisco-ios/), so a busy one can be slow to answer while the Wi-Fi is fine.
- **The card keeps the last result until the app closes**, with its age, and the connection it was run on once that isn't the one in use. Only for its first 15 minutes on that connection does it decide the answer.
- **The test doesn't blame itself.** Filling the line can lose pings, so an answer of "working" is held until 45 s after the test, past the 30 s window and the Verdict's hold. The Verdict's steps show it as it is.

**No ping flood to the router.** It would measure how fast the router's processor answers pings, not what the Wi-Fi carries, and it could make the fault it looks for. A download loads the Wi-Fi with the traffic that matters.

`SpeedTest` and `SpeedCard` build for iPhone too; what a result means is `Speed` in `Target/`.
