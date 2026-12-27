import BlinkengraphsCore

/// What a speed test measured (ADR 0037). Losing nothing isn't the same as being fast: weak Wi-Fi
/// can resend its way to no loss at a speed no video plays at.
public struct Speed: Equatable, Sendable {
    /// Download.
    public var mbps: Double
    /// Upload; nil when that half gave no result.
    public var upload: Double?
    /// When it finished, in the results' clock.
    public var at: Double
    public var link: Link
    /// The router's median ping before the test and during it, where both were measured.
    public var router: (before: Double, during: Double)? {
        before.flatMap { b in during.map { (b, $0) } }
    }
    private var before: Double?
    private var during: Double?

    /// `pings` are the router's results, some from before `began`.
    public init(mbps: Double, upload: Double? = nil, began: Double, at: Double, link: Link, pings: [ProbeResult]) {
        self.mbps = mbps; self.upload = upload; self.at = at; self.link = link
        before = Self.median(pings.filter { $0.at < began }.compactMap(\.rttMs))
        during = Self.median(pings.filter { $0.at >= began && $0.at <= at }.compactMap(\.rttMs))
    }

    /// Apple's figure for HD, https://support.apple.com/en-us/118405; it gives none for 4K, so
    /// that is Netflix's, https://help.netflix.com/en/node/306.
    static let hd = 8.0, uhd = 15.0

    public var isSlow: Bool { mbps < Self.hd }
    public var grade: String {
        isSlow ? "Too slow for HD video" : mbps < Self.uhd ? "Enough for HD video, not for 4K" : "Enough for 4K video"
    }
    public var text: String { Self.text(mbps) }

    public static func text(_ mbps: Double) -> String {
        mbps < 10 ? "\((mbps * 10).rounded() / 10) Mbps" : "\(Int(mbps.rounded())) Mbps"
    }

    static func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }
}

/// Turns bytes moved so far into a rate, leaving out the start, when TCP is still speeding up.
public struct SpeedMeter: Sendable {
    private var samples: [(t: Double, bytes: Int)] = [(0, 0)]

    public init() {}

    /// `t` is seconds since the test began.
    public mutating func add(bytes: Int, at t: Double) { samples.append((t, bytes)) }

    public var mbps: Double? {
        guard let last = samples.last, last.bytes > 0, last.t > 0 else { return nil }
        let ramp = min(2, last.t / 3)
        guard let first = samples.last(where: { $0.t <= ramp }), last.t > first.t else { return nil }
        return Double(last.bytes - first.bytes) * 8 / 1e6 / (last.t - first.t)
    }
}

extension Answer {
    /// The answer once the speed is known: a slow connection is a fault only when nothing else is.
    public func with(_ speed: Speed, device: String, connection: Connection) -> Answer {
        guard severity == .ok else { return self }
        var a = self
        guard speed.isSlow else {
            let up = speed.upload.map { " and uploads at \(Speed.text($0))" } ?? ""
            a.reason = "\(evidence) It downloads at \(speed.text)\(up)."
            a.advice = adviceOnceFast
            return a
        }
        a.severity = .warn
        a.headline = "Your internet is slow"
        a.reason = "Nothing is lost, but it downloads at \(speed.text), and HD video needs \(Int(Speed.hd))."
        let near = connection == .wifi ? "this \(device)'s Wi-Fi is weak" : "the trouble is this \(device)'s connection"
        a.advice = "Run a speed test on a phone beside the TV. If the phone is much faster, \(near). If it's as slow, it's the router or your provider."
        return a
    }
}
