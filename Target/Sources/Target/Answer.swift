import BlinkengraphsCore
import Foundation

/// Why the internet isn't working, for someone who doesn't know what a gateway is (ADR 0036): what
/// is at fault, how the app can tell, and what to try. It only words and orders what the Verdict
/// and `TargetJudge` found.
public struct Answer: Equatable, Sendable {
    /// Nil while nothing can be judged.
    public var severity: Severity?
    public var headline: String
    /// A sentence with a live number ends its line, so a digit more moves no other words.
    public var reason: String
    /// Nil where there is nothing the person can do.
    public var advice: String?
    /// A second fault that fixing the first won't cure.
    public var also: String?

    init(_ severity: Severity?, _ headline: String, _ reason: String, try advice: String? = nil) {
        self.severity = severity; self.headline = headline; self.reason = reason; self.advice = advice
    }

    /// Nil for a provider's name that would push the answer off the headline: a registry wrote it.
    /// One letter can draw as wide as a sentence: U+FDFA counts as the letters it stands for, and a
    /// symbol such as U+FDFD stands for none.
    static func fitting(_ name: String) -> String? {
        let letters = name.precomposedStringWithCompatibilityMapping
        return letters.count <= 40 && !letters.unicodeScalars.contains { $0.properties.generalCategory == .otherSymbol } ? name : nil
    }

    /// How the device reaches the router.
    public enum Connection: Sendable { case wifi, ethernet, other }

    /// `findings` are the Verdict's, the target's own fault among them; `stats` gives a Diagnostics
    /// member's. `provider` is the internet provider's name, where it is known.
    public init(state: VerdictState, findings: [Finding], shown: TargetJudge.Shown, reading: TargetReading,
                device: String, connection: Connection, provider: String? = nil, stats: (Role) -> ProbeStats?) {
        let provider = provider.flatMap(Self.fitting)
        let words = Words(target: reading.target, device: device, connection: connection, provider: provider, router: stats(.gateway))
        switch state {
        case .off:
            self.init(nil, "Diagnostics is off", "Without it the app can't tell where a fault is.", try: "Turn Diagnostics on in Settings.")
            return
        case .paused, .checking:
            self.init(nil, "Checking your connection…", "This takes a few seconds.")
            return
        case .offline:
            self = words.offline
            return
        case .judged: break
        }

        let network = findings.filter { f in f.rule != nil && shown != .fault(f) }
        var faults = Self.order.compactMap { rule in network.first { $0.rule == rule } }
        var also: String?
        if let lan = faults.first(where: { $0.rule == .lanUnstable }) {
            switch Self.router(stats, pingFiltered: network.contains { $0.rule == .icmpFiltered }) {
            case .explains(let beyond):
                // The rules name the provider too, and rank it first: everything past the router
                // shares the loss on the way there.
                faults = faults.filter { $0.rule == .captivePortal }
                faults.insert(lan, at: 0)
                if beyond >= 0.1 { also = "\(provider ?? "Your internet provider") is losing data too." }
            case .aside: faults = faults.filter { $0 != lan } + (faults.count > 1 ? [] : [lan])
            case .quiet: faults.removeAll { $0 == lan }
            }
        }

        if let first = faults.first {
            self = words.network(first)
        } else if case .fault(let fault) = shown {
            self = words.target(fault)
        } else if shown == .waiting {
            self = words.waiting(unresolved: !reading.rows.isEmpty && reading.rows.allSatisfy { $0.state == .notSent(.unresolved) })
        } else {
            self = words.fine(reading.lead?.stats)
        }
        self.also = also
    }

    /// Which fault answers "why isn't it working": what stops everything, then nearest first. One
    /// missing here doesn't keep a stream from playing: ping filtered, or IPv6 alone broken.
    private static let order: [Rule] = [.gatewayUnreachable, .captivePortal, .internetUnreachable, .ipv4Broken, .lanUnstable, .ispLoss, .dns, .remoteLoss]

    private enum Router {
        /// Loss on the way to the router is most of what the internet loses; `beyond` is what is lost past it.
        case explains(beyond: Double)
        /// It loses some, but most is lost past it.
        case aside
        /// Pings through it arrive, so it is slow to answer its own rather than losing anyone's.
        case quiet
    }

    /// Compares pings to the router with pings through it: HTTPS hides loss by resending.
    private static func router(_ stats: (Role) -> ProbeStats?, pingFiltered: Bool) -> Router {
        let pings = pingFiltered ? [] : [Role.icmpIP4, .icmpIP6].compactMap { stats($0)?.loss }
        guard let near = stats(.gateway)?.loss, near < 1,
              let far = pings.min() ?? [Role.httpsIP4, .httpsIP6].compactMap({ stats($0)?.loss }).min()
        else { return stats(.gateway)?.loss == 1 ? .quiet : .explains(beyond: 0) }
        if near >= 0.05, far < min(0.05, near / 2) { return .quiet }
        let beyond = max(0, 1 - (1 - far) / (1 - near))
        return beyond <= near ? .explains(beyond: beyond) : .aside
    }
}

/// The sentences. What to try follows Apple's own advice for an Apple TV:
/// https://support.apple.com/en-us/126311, https://support.apple.com/en-us/102346
private struct Words {
    let target: PingTarget
    let device: String
    let connection: Answer.Connection
    let provider: String?
    let router: ProbeStats?

    private var local: String {
        switch connection {
        case .wifi: "Your Wi-Fi"
        case .ethernet: "Your Ethernet connection"
        case .other: "Your home network"
        }
    }

    /// "example.com", or the internet when no one site is asked about.
    private var subject: String { target == .cloudflare ? "The internet" : target.name }

    private var routerFine: String {
        guard let router, router.loss < 0.05, let ms = router.rttMs else { return "" }
        return "\(local) is fine: your router answers in \(RTT.display(ms)) ms.\n"
    }

    private func percent(_ loss: Double) -> String { "\(Int((loss * 100).rounded()))%" }

    var offline: Answer {
        Answer(.crit, "This \(device) isn't connected", "It has no Wi-Fi or Ethernet connection.",
               try: "Open Settings, then Network, and join your Wi-Fi. If a cable is plugged in, check both ends.")
    }

    func network(_ f: Finding) -> Answer {
        if f.domain == .vpn {
            return Answer(f.severity, "Your VPN is the problem", "Traffic gets as far as the VPN, and doesn't come through it properly.",
                          try: "Turn the VPN off, or pick another location in its app.")
        }
        switch f.rule {
        case .gatewayUnreachable:
            return Answer(.crit, "\(local) isn't working", "This \(device) can't reach your router, so it can't reach anything else.",
                          try: connection == .ethernet ? "Check both ends of the cable, then restart the router."
                              : "Restart the router. If other devices are fine, restart this \(device).")
        case .lanUnstable:
            let loss = router?.loss ?? 0
            return Answer(loss >= 0.2 ? .crit : .warn, "\(local) is dropping data",
                          loss >= 0.05 ? "\(percent(loss)) of what this \(device) sends to your router gets lost.\nEverything past the router suffers from it."
                              : "It lost data on the way to your router moments ago.",
                          try: connection == .ethernet ? "Try another cable or another port on the router, then restart the router."
                              : "Move the \(device) and the router closer together and away from metal, restart the router, or use an Ethernet cable.")
        case .captivePortal:
            return Answer(.warn, "This network wants you to sign in", "A sign-in page is holding back the internet.",
                          try: "Open Settings, then Network, and choose Continue on iPhone or iPad.")
        case .internetUnreachable:
            return Answer(.crit, "Your internet is down", routerFine.isEmpty ? "Nothing past your router answers." : "\(routerFine)Nothing past it answers.",
                          try: "Restart the modem. If its internet light stays off, check \(provider.map { "the \($0)" } ?? "your provider's") app for an outage.")
        case .ipv4Broken:
            return Answer(.crit, "Your internet is half down", "\(routerFine)Only addresses of the newer kind, IPv6, answer, and many apps need the older kind.",
                          try: "Restart the modem and the router. If that doesn't help, tell \(provider ?? "your provider") that IPv4 is down.")
        case .ispLoss where f.domain == .internet:
            return Answer(f.severity, "Data is getting lost on the way to the internet",
                          "Your router doesn't answer this \(device), so the app can't tell whether the loss is at home or at your provider.",
                          try: "Restart the modem and the router. If that doesn't help, try an Ethernet cable: if the loss stops, it was the Wi-Fi.")
        case .ispLoss:
            return Answer(f.severity, "\(provider ?? "Your internet provider") is losing data", routerFine.isEmpty ? "Data sent past your router gets lost." : "\(routerFine)The loss starts past it.",
                          try: "Restart the modem. If that doesn't help, call \(provider ?? "your provider").")
        case .dns:
            return Answer(f.severity, "Apps can't find their servers", "Your DNS server, which turns names like example.com into addresses, is slow or not answering.",
                          try: "Restart the router. If that doesn't help, set another DNS server, such as 1.1.1.1, in Settings, then Network.")
        default:
            return Answer(f.severity, "One site is having trouble", "Your internet is fine: other sites answer.")
        }
    }

    func target(_ f: Finding) -> Answer {
        if let note = PlainVerdict.oneVersionNote(f, target) { return Answer(f.severity, f.headline, note) }
        if target.isLocal {
            return Answer(f.severity, f.headline, "\(local) is fine, so the problem is at \(target.name).", try: "Restart it, or check its cable.")
        }
        return Answer(f.severity, f.headline, "Your internet is fine, so the problem is at \(target.name).",
                      try: "There's nothing to fix here. Try \(target.name) again later.")
    }

    func waiting(unresolved: Bool) -> Answer {
        let fine = target.isLocal ? "\(local) is fine." : "Your internet is fine."
        return unresolved ? Answer(nil, "No address found for \(target.name)", "\(fine) Check the name.")
            : Answer(nil, "No answer from \(target.name) yet", "\(fine) The app keeps trying.")
    }

    /// Nothing to try: the speed test is a button beside it.
    func fine(_ stats: ProbeStats?) -> Answer {
        Answer(.ok, target.isLocal ? "\(target.name) is working" : "Your internet is working",
               stats?.rttMs.map { "\(subject) answers in \(RTT.display($0)) ms." } ?? "\(subject) answers.")
    }
}
