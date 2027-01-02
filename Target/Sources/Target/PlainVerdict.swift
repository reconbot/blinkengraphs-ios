import BlinkengraphsCore
import Foundation

/// The network's Findings as the person looking at one target reads them (spec rules/target.md).
public enum PlainVerdict {
    /// Without one that says only that a reference is losing: the target has its own checks, and
    /// nobody asked about that host.
    public static func relevant(_ findings: [Finding]) -> [Finding] {
        guard findings.contains(where: { $0.rule == .remoteLoss }) else { return findings }
        let rest = findings.filter { $0.rule != .remoteLoss }
        return rest.isEmpty ? [.allClear] : rest
    }

    /// Under the headline of a target losing on one IP version alone: nothing here tells whether the
    /// loss is at the target or on the way, so neither is blamed. Nil for any other Finding.
    public static func oneVersionNote(_ f: Finding, _ target: PingTarget) -> String? {
        let versions = [("IPv6", "IPv4"), ("IPv4", "IPv6")]
        guard f.rule == .remoteLoss, let (bad, good) = versions.first(where: { f.headline.hasSuffix("; \($0.1) is fine") }) else { return nil }
        return "\(good) works, so you may not notice. The loss could be at \(target.name) or in your \(target.isLocal ? "network" : "provider")'s \(bad)."
    }
}

/// One line of the Public Address card: this network's public address of one IP version, or why there is none.
public struct AddressField: Equatable, Sendable {
    public var text: String
    /// `text` is an address, to copy.
    public var isAddress = false
    /// What to know about it, where there is something.
    public var note: String?
    /// The network should have one, and it couldn't be looked up.
    public var isMissing = false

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
            guard let address, reading.state != .nat64 else {
                self.init("Couldn't get it")
                isMissing = true
                return
            }
            self.init(address, note: reading.state == .differ ? reading.dns.map { "DNS lookups leave from \($0)." } : nil)
            isAddress = true
        }
    }

    private init(_ text: String, note: String? = nil) { self.text = text; self.note = note }
}
