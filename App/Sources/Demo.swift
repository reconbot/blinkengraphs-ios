import BlinkengraphsCore
import BlinkengraphsNet
import Foundation
import Target

/// Fixed, seeded states for screenshots and previews: launch with `-demo <name>`.
/// The Verdict and stats come from the real rules, fed with generated results.
enum Demo: String, CaseIterable {
    case wifi, ispLoss = "isp-loss", cellular, vpn, offline, captive
    /// The first moment after launch, and an unsteady LAN in front of a losing ISP: two Findings.
    case checking, lanAndISP = "lan-and-isp"
    /// Wi-Fi that started losing a few minutes ago.
    case wifiLoss = "wifi-loss"
    /// A target that stopped answering on a good network, and one that never has.
    case targetDown = "target-down", targetWaiting = "target-waiting"

    static var fromLaunchArguments: Demo? {
        UserDefaults.standard.string(forKey: "demo").flatMap(Demo.init(rawValue:))
    }

    /// `-range` at launch; nil (as in previews) means any range may be shown.
    private static var launchRange: GraphRange? {
        #if os(iOS)
        // The one range the app draws.
        return .fifteenMinutes
        #else
        UserDefaults.standard.string(forKey: "range").flatMap(GraphRange.init(rawValue:))
        #endif
    }

    private var plan: TargetPlan {
        let target: PingTarget = switch self {
        case .targetDown: PingTarget("shop.example.com")!
        case .targetWaiting: PingTarget("nas.local")!
        default: .cloudflare
        }
        return TargetPlan(target, defaults: SpecResources.defaults.probeConfig)
    }

    /// `-ready <token>`: once the first screen has drawn, write an empty file named `token` to
    /// Documents, so the screenshot script waits exactly as long as needed instead of a fixed sleep.
    @MainActor
    static func signalReady() async {
        guard let token = UserDefaults.standard.string(forKey: "ready"),
              let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        // Two frames: the first lays out, the second has drawn.
        try? await Task.sleep(for: .milliseconds(100))
        FileManager.default.createFile(atPath: docs.appendingPathComponent(token).path, contents: nil)
    }

    @MainActor
    /// `resumed`: seconds since the app came back from a Pause of a few minutes; nil without one.
    func dashboard(defaults: Defaults = SpecResources.defaults, now: Double = 1_800_000_000, resumed: Double? = nil) -> Dashboard {
        var rng = SplitMix64(seed: rawValue.seed)
        var d = Dashboard(path: path, now: now)
        // Raw for the range shown; the screenshot of 1h needs an hour, the others 15 minutes.
        let rawSpan = Self.launchRange == .oneHour ? 3600.0 : 900
        let start = now - rawSpan
        let end = self == .offline ? now - 95 : now
        // The same Measurements the app runs, fed generated results, so a screenshot shows what the
        // rules would really show.
        let link = d.path.link
        var m = Measurements(defaults: defaults, settle: 0)
        let plan = self.plan
        #if os(iOS)
        let config = plan.config
        #else
        let config = plan.config(beside: defaults.probeConfig)
        #endif
        m.setConfig(config, supports: SpecResources.supports)
        let schedule = m.schedule
        let layout = ProbeLayout(schedule)
        // The Probes that time a round trip; Hop Traces and Public Addresses are filled in below.
        let timed = schedule.filter { s in layout.cards.contains { $0.probe == s.probe } }
        // A week of A1 Rows before Raw begins takes a while in a Debug build: only for a range that shows them.
        if (Self.launchRange?.span ?? .max) > Int(rawSpan) {
            m = Measurements(defaults: defaults, settle: 0,
                             history: archives(defaults: defaults, probes: layout.graphed.map(\.probe), start: start, link: link, rng: &rng))
            m.setConfig(config, supports: SpecResources.supports)
        }
        m.setPath(link: link, up: true, viaVPN: d.path.vpn)
        m.resume(at: start)
        m.setActiveLinks([link])
        var t = start + 0.2, tick = 0
        while t <= end {
            if let resumed, t > now - 300, t < now - resumed {
                m.pause(at: t)
                t += 300 - resumed
                m.resume(at: t)
            }
            // Each Probe on its own interval: the Captive-portal member once a minute.
            for s in timed where tick % max(1, s.intervalMs / 1000) == 0 {
                if let outcome = outcome(s, at: t, before: now, rng: &rng) {
                    m.commit(.init(start: t, end: t + 0.3, link: link, probe: s.probe, outcome: outcome))
                }
            }
            t += 1
            tick += 1
        }
        m.setPath(link: link, up: d.path.satisfied, viaVPN: d.path.vpn)
        m.advance(now: now)
        m.judgeSettled(now: now)
        let snapshot = m.snapshot(now: now)
        d.findings = snapshot.findings
        d.state = snapshot.state
        d.walk = snapshot.walk
        d.stats = snapshot.stats
        d.judged = snapshot.judged
        d.notSent = snapshot.notSent
        d.window = snapshot.window
        d.links = snapshot.links
        d.history = m.history
        d.schedule = schedule
        d.layout = layout
        d.captivePortal = snapshot.captivePortal
        // Documentation addresses (RFC 5737, RFC 3849), never a real one.
        d.publicAddress = switch self {
        case .offline, .captive, .checking: [:]
        case .cellular: [.ipv4: PublicAddressReading(state: .nat64, address: "192.0.2.44"),
                         .ipv6: PublicAddressReading(state: .agree, address: "2001:db8:5a::17", asn: "64496")]
        case .vpn: [.ipv4: PublicAddressReading(state: .differ, dns: "198.51.100.23", https: "203.0.113.7", asn: "64497"),
                    .ipv6: PublicAddressReading(state: .none)]
        default: [.ipv4: PublicAddressReading(state: .agree, address: "203.0.113.7", asn: "64500"),
                  .ipv6: PublicAddressReading(state: .agree, address: "2001:db8:1:4000::1", asn: "64500")]
        }
        if ![.offline, .captive, .checking, .targetWaiting].contains(self) {
            let (v4, v6, names) = hops
            let traces = schedule.map(\.probe).filter { $0.scheme == .trace }
            for probe in traces { d.hops[probe] = probe.family == .ip6 ? v6 : v4 }
            d.hopNames = names
        }
        if self == .wifi { d.wifiName = "Example Wi-Fi" }
        d.targetAddresses = ["192.0.2.10", "2001:db8::10"]
        // Each second of the last minute, each from the network's own state, so the target's fault settles.
        var judge = TargetJudge()
        let network = d
        for clock in 0..<60 {
            d = network
            d.measure(plan, on: link, judge: &judge, clock: Double(clock))
        }
        return d
    }

    /// One Round's result for `s`, or nil where the scenario doesn't measure it.
    private func outcome(_ s: ScheduledProbe, at t: Double, before now: Double, rng: inout SplitMix64) -> Measurements.Outcome? {
        // A portal answers the check itself: a page where an empty 204 was asked for.
        if s.role == .captivePortal {
            if self == .cellular || self == .checking { return nil }
            return .success(ms: 24 + abs(rng.normal()) * 4, details: self == .captive
                ? ProbeDetails(httpStatus: 200, bodyBytes: 4096) : ProbeDetails(httpStatus: 204, bodyBytes: 0))
        }
        // A web shop has no DNS server, and went silent a minute ago; the NAS never answered.
        if s.probe.host == "shop.example.com", s.probe.scheme == .dns || t > now - 60 { return .failure }
        if s.probe.host == "nas.local" { return .failure }
        guard let shape = (self == .wifiLoss && t < now - 400 ? .wifi : self).shape(s.probe) else { return nil }
        let spike = shape.spikeEvery > 0 && Int(t) % shape.spikeEvery < 20
        // Only the ISP scenario loses Probes in its spikes; elsewhere a spike is latency alone.
        let lost = rng.unit() < shape.loss + (spike && self == .ispLoss ? 0.25 : 0)
        let rtt = shape.base + abs(rng.normal()) * shape.jitter + (spike ? shape.base * 0.8 : 0)
        return lost ? .failure : .success(ms: rtt)
    }

    /// Eight days of A1 Rows before Raw begins, from which the app's own writer builds A2 and A3.
    /// The phone was in use by day and the app closed overnight, so nights are Pauses. In the ISP
    /// scenario the trouble starts two hours ago.
    private func archives(defaults: Defaults, probes: [Probe], start: Double, link: Link, rng: inout SplitMix64) -> History {
        var h = History(defaults: defaults)
        let step = 300, last = Int(start) / step * step - step, first = last - 8 * 86_400
        for probe in probes {
            for m in stride(from: first, through: last, by: step) {
                let hour = (m / 3600) % 24
                if (1...6).contains(hour) && last - m > 7200 { continue }
                let troubled = self == .ispLoss && last - m <= 7200
                guard let shape = (troubled || self != .ispLoss ? self : .wifi).shape(probe) else { continue }
                var row = Row()
                for _ in 0..<20 {
                    let lost = rng.unit() < shape.loss
                    row.record(lost ? nil : (shape.base + abs(rng.normal()) * shape.jitter * 0.6).rounded())
                }
                h.insert(row, key: HistoryKey(link: link, probe: probe), level: 0, m: m)
            }
        }
        // The same nights the Rows skip: 01:00–07:00, ending where the last two hours begin.
        for day in stride(from: first / 86_400 * 86_400, through: last, by: 86_400) {
            let end = min(day + 7 * 3600, last - 7200)
            if end > day + 3600 { h.add(Pause(begin: Double(day + 3600), end: Double(end))) }
        }
        return h
    }

    fileprivate struct Shape { var base: Double; var jitter: Double; var loss: Double; var spikeEvery = 0 }

    fileprivate func shape(_ p: Probe) -> Shape? {
        let v6 = p.family == .ip6
        let gw = p.isGateway
        // An HTTPS Round is a TCP handshake, a TLS handshake and a request: about three round trips.
        let factor: Double = switch p.scheme {
        case .tcp, .http: 1.15
        case .dns: 1.3
        case .https: 2.8
        default: 1
        }
        switch self {
        case .wifi, .offline, .targetDown, .targetWaiting:
            if gw { return Shape(base: 2.5, jitter: 1.2, loss: 0) }
            return Shape(base: (v6 ? 11 : 13) * factor, jitter: 2.5, loss: 0, spikeEvery: 240)
        case .ispLoss:
            if gw { return Shape(base: 3, jitter: 1.5, loss: 0) }
            return Shape(base: (v6 ? 78 : 86) * factor, jitter: 16, loss: 0.21, spikeEvery: 150)
        case .wifiLoss:
            // Everything past the router shares its loss and its delay.
            if gw { return Shape(base: 48, jitter: 60, loss: 0.24) }
            return Shape(base: 60 * factor, jitter: 60, loss: 0.25)
        case .cellular:
            if gw { return nil }
            return Shape(base: (v6 ? 31 : 38) * factor, jitter: 9, loss: 0, spikeEvery: 200)
        case .vpn:
            if gw { return Shape(base: 3, jitter: 1.4, loss: 0) }
            return Shape(base: (v6 ? 44 : 47) * factor, jitter: 6, loss: 0, spikeEvery: 300)
        case .lanAndISP:
            if gw { return Shape(base: 9, jitter: 6, loss: 0.12) }
            return Shape(base: (v6 ? 78 : 86) * factor, jitter: 16, loss: 0.21, spikeEvery: 150)
        case .checking: return nil
        case .captive:
            // The portal answers the Gateway and swallows everything else.
            if gw { return Shape(base: 3.5, jitter: 1.5, loss: 0) }
            return Shape(base: 20, jitter: 2, loss: 1)
        }
    }

    private var path: PathState {
        var p = PathState()
        p.ipv4 = true; p.ipv6 = true; p.dns = true; p.linkQuality = "Good"
        switch self {
        case .wifi, .ispLoss, .captive, .checking, .lanAndISP, .targetDown, .targetWaiting, .wifiLoss:
            p.interfaces = ["Wi-Fi"]; p.interfaceName = "en0"; p.gateway = "192.168.1.1"
            p.addresses = ["192.168.1.20", "2001:db8:1:4000::20"]
        case .cellular:
            p.interfaces = ["Cellular"]; p.interfaceName = "pdp_ip0"; p.radio = "5G"
            p.ipv4 = false; p.expensive = true; p.addresses = ["2001:db8:a::5"]
        case .vpn:
            p.interfaces = ["VPN", "Wi-Fi"]; p.interfaceName = "utun4"; p.gateway = "192.168.1.1"; p.vpn = true
            p.addresses = ["10.64.0.7"]
        case .offline:
            p.satisfied = false; p.interfaces = []; p.ipv4 = false; p.ipv6 = false; p.dns = false
            p.linkQuality = nil
        }
        return p
    }

    /// The IPv4 and IPv6 hop tables, and the hops' names. Hops 4 and 5 over IPv4 never answer,
    /// so they fold into one line (spec rules/hop-trace.md, "Silent hops"). Latency spikes
    /// from the second hop on, so the graphs show where it began.
    private var hops: (v4: [HopRow]?, v6: [HopRow], names: [String: String]) {
        let window = SpecResources.defaults.hopTrace.hopWindow
        var rng = SplitMix64(seed: rawValue.seed)
        func table(_ path: [(addr: String?, ms: Double)], loss: Double = 0) -> [HopRow] {
            var trace = HopTrace(hopWindow: window, latencyWindow: SpecResources.defaults.hopTrace.latencyWindow)
            for sweep in 0..<window {
                let spike = (38..<43).contains(sweep) ? 1.6 : 1
                trace.record(sweep: path.enumerated().map { i, hop in
                    let lost = hop.addr == nil || (i > 0 && rng.unit() < loss)
                    let rtt = hop.ms * (0.9 + 0.1 * abs(rng.normal())) * (i > 0 ? spike : 1)
                    return HopResult(ttl: i + 1, addr: lost ? nil : hop.addr, rttMs: lost ? nil : rtt.rounded(),
                                     reached: !lost && i + 1 == path.count)
                })
            }
            return trace.table
        }
        let loss = [.ispLoss, .lanAndISP, .wifiLoss].contains(self) ? 0.22 : 0
        let scale = loss > 0 ? 6.5 : self == .vpn ? 3.4 : 1
        let v4 = table([("192.168.1.1", 2.4), ("100.64.0.1", 7.9 * scale), ("203.0.113.9", 9.6 * scale), (nil, 0), (nil, 0),
                        ("198.51.100.17", 12.1 * scale), (self == .targetDown ? nil : "1.1.1.1", 12.8 * scale)], loss: loss)
        let v6 = table([("2001:db8:1::1", 2.6), ("2001:db8:ff::1", 8.4 * scale), ("2001:db8:ff:10::2", 10.2 * scale),
                        (self == .targetDown ? nil : "2606:4700:4700::1111", 11.3 * scale)], loss: loss)
        let names = ["192.168.1.1": "router.lan", "203.0.113.9": "ae2.cr1.example.net",
                     "198.51.100.17": "cloudflare.ix.example.net", "1.1.1.1": "one.one.one.one",
                     "2001:db8:ff::1": "lo0.bras1.example.net", "2606:4700:4700::1111": "one.one.one.one"]
        switch self {
        case .cellular:
            return (nil, table([(nil, 0), ("2001:db8:ff::1", 24), (nil, 0), ("2001:db8:ff:10::2", 29),
                                ("2606:4700:4700::1111", 31)]), names)
        default:
            return (v4, v6, names)
        }
    }
}

/// Deterministic, so every screenshot run draws the same lines.
struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    /// Box–Muller.
    mutating func normal() -> Double { (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit()) }
}

private extension String {
    /// `hashValue` changes per launch; screenshots need the same seed every run.
    var seed: UInt64 { utf8.reduce(5381) { ($0 << 5) &+ $0 &+ UInt64($1) } }
}
