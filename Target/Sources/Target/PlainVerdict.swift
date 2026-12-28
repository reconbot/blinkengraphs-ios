import BlinkengraphsCore
import Foundation

/// The network's Findings as the person looking at one target reads them (ADR 0035). The rules
/// are the spec's; only what is worth saying, and the words, are chosen here.
public enum PlainVerdict {
    /// Without one that says only that a reference is losing: the target has its own checks, and
    /// nobody asked about that host.
    public static func relevant(_ findings: [Finding]) -> [Finding] {
        guard findings.contains(where: { $0.rule == .remoteLoss }) else { return findings }
        let rest = findings.filter { $0.rule != .remoteLoss }
        return rest.isEmpty ? [.allClear] : rest
    }

    /// The headline without addresses, URLs or the hosts Diagnostics measures.
    public static func headline(_ f: Finding) -> String {
        let vpn = f.domain == .vpn
        let lost = percent(in: f.headline).map { "\($0) of packets" } ?? "packets"
        switch f.rule {
        case .resuming, .checking: return "Taking measurements"
        case .gatewayUnreachable: return "Your router isn't answering"
        case .lanUnstable: return "Losing \(lost) on the way to your router"
        case .captivePortal: return "This network wants you to sign in"
        case .ipv6Broken: return vpn ? "Your VPN doesn't carry IPv6; IPv4 works" : "IPv6 is broken here; IPv4 works"
        case .ipv4Broken: return vpn ? "Your VPN doesn't carry IPv4; IPv6 works" : "IPv4 is broken here; IPv6 works"
        case .internetUnreachable: return vpn ? "No internet through your VPN" : "No internet from your provider"
        case .icmpFiltered: return vpn ? "Your VPN blocks ping; the web works" : "This network blocks ping; the web works"
        case .ispLoss: return "Your \(vpn ? "VPN" : "provider") is losing \(lost)"
        case .dns: return f.headline.components(separatedBy: ";")[0]
        default: return f.headline
        }
    }

    /// Under the headline of a target losing on one IP version alone: nothing here tells whether the
    /// loss is at the target or on the way, so neither is blamed. Nil for any other Finding.
    public static func oneVersionNote(_ f: Finding, _ target: PingTarget) -> String? {
        let versions = [("IPv6", "IPv4"), ("IPv4", "IPv6")]
        guard f.rule == .remoteLoss, let (bad, good) = versions.first(where: { f.headline.hasSuffix("; \($0.1) is fine") }) else { return nil }
        return "\(good) works, so you may not notice. The loss could be at \(target.name) or in your \(target.isLocal ? "network" : "provider")'s \(bad)."
    }

    private static func percent(in text: String) -> String? {
        text.range(of: #"(?<=losing )\d+%"#, options: .regularExpression).map { String(text[$0]) }
    }
}

/// One line of the Public Address card: this network's public address of one IP version, or why there is none.
public struct AddressField: Equatable, Sendable {
    public var text: String
    /// `text` is an address, to copy.
    public var isAddress = false
    /// What to know about it, where there is something.
    public var note: String?

    /// Why the lookup can't finish now, whatever the network supports.
    public enum Blocked: Sendable { case offline, signIn, pinned }

    /// `supported` is what the OS says of the network; a nil `reading` hasn't come yet.
    public init(_ reading: PublicAddressReading?, supported: Bool, blocked: Blocked? = nil) {
        let address = reading.flatMap { $0.address ?? $0.https }
        switch blocked {
        case .offline: self.init("Offline")
        case .signIn: self.init("Known after you sign in")
        case .pinned: self.init("Not looked up", note: "Only while Connection in Advanced is Automatic.")
        case nil where !supported:
            // An IPv6-only network can still reach IPv4 sites through its provider's translator.
            self.init("Not supported by this network",
                      note: address.flatMap { $0.contains(":") ? nil : "IPv4 sites see \($0), shared by your provider." })
        case nil:
            guard let reading else { self.init("Looking it up…"); return }
            guard let address, reading.state != .nat64 else { self.init("Couldn't get it"); return }
            self.init(address, note: reading.state == .differ ? reading.dns.map { "DNS lookups leave from \($0)." } : nil)
            isAddress = true
        }
    }

    private init(_ text: String, note: String? = nil) { self.text = text; self.note = note }
}

extension Array where Element == HopRow {
    /// The table without the hops between that never answered, for choosing the provider's: a
    /// silent router reads 100% lost, and it isn't where the loss starts. The last row stays, since
    /// the rule leaves it out by place (spec rules/path.md).
    public var answering: [HopRow] { dropLast().filter { $0.addr != nil } + suffix(1) }
}
