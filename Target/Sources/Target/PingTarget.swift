import BlinkengraphsCore
import Foundation

/// The one host the iPhone app measures (ADR 0035): what the person typed, reduced to a host and,
/// where they gave one, a port.
public struct PingTarget: Hashable, Codable, Sendable {
    /// As a Probe's URL holds it: lowercased, an IPv6 literal without brackets, or `gateway`.
    public let host: String
    /// Nil unless typed, or at its scheme's default.
    public let port: Int?
    /// What the person's link used, where it was a web link; nil for a bare host.
    public let web: Web?

    public enum Web: String, Codable, Sendable { case http, https }

    private init(host: String, port: Int? = nil, web: Web? = nil) {
        self.host = host; self.port = port; self.web = web
    }

    // By name, so that every view has something to look up (spec ADR 0024).
    public static let cloudflare = PingTarget(host: "one.one.one.one")
    public static let google = PingTarget(host: "dns.google")
    public static let router = PingTarget(host: Probe.gateway)

    /// The targets the app comes with, offered apart from what the person typed. Their names aren't text to edit.
    public static let presets: [PingTarget] = [cloudflare, google, router]
    public var isPreset: Bool { Self.presets.contains(self) }

    /// What the presets are called, and the addresses that are the same host.
    private static let known: [(target: PingTarget, name: String, addresses: [String])] = [
        (cloudflare, "Cloudflare", ["1.1.1.1", "2606:4700:4700::1111"]),
        (google, "Google", ["8.8.8.8", "2001:4860:4860::8888"]),
        (router, "My router", []),
    ]

    /// Reads a name, an address, `host:port` or any link; nil when no host is in it. A link's
    /// path, query and user are dropped: they may be private, and no check needs them.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let k = Self.known.first(where: { $0.name.caseInsensitiveCompare(text) == .orderedSame }) {
            self = k.target
            return
        }
        // A bare IPv6 address is all colons, so it is read before a port is looked for.
        if let bare = PublicAddress.canonical(text), bare.contains(":") {
            self.init(host: bare)
            return
        }
        var rest = Substring(text), scheme: String?
        if let sep = text.range(of: "://") {
            scheme = text[..<sep.lowerBound].lowercased()
            rest = text[sep.upperBound...]
        }
        rest = rest.prefix { !"/?#".contains($0) }
        if let at = rest.lastIndex(of: "@") { rest = rest[rest.index(after: at)...] }
        // The root dot of a fully qualified name.
        if rest.hasSuffix(".") { rest = rest.dropLast() }
        // `tcp` takes a host of any form and keeps every port, so the kit's rules decide what a host is.
        let hasPort = rest.hasPrefix("[") ? !rest.hasSuffix("]") : rest.contains(":")
        guard let probe = Probe("tcp://\(rest)\(hasPort ? "" : ":1")"), probe.host != Probe.system else { return nil }
        let web = scheme.flatMap(Web.init)
        let port = hasPort ? probe.port : nil
        let odd = port == web?.defaultPort ? nil : port
        // HTTPS at its own port is what a bare host gets too, so the two are one target.
        self.init(host: probe.host, port: odd, web: web == .https && odd == nil ? nil : web)
    }

    /// A hostname a lookup found. A stranger wrote it, so it is a target only where it reads as that same host:
    /// not a wildcard, and not `gateway` or a preset's name, which would lead elsewhere.
    public static func hostname(_ text: String) -> PingTarget? {
        guard text.contains("."), let read = PingTarget(text), read.isName,
              read == PingTarget(host: text.lowercased().trimmingSuffix(".")) else { return nil }
        return read
    }

    /// What the app calls it.
    public var name: String {
        Self.name(host)
    }

    static func name(_ host: String) -> String {
        known.first { $0.target.host == host || $0.addresses.contains(host) }?.name ?? host
    }

    /// What the text box holds: typed again, it gives this target.
    public var text: String {
        if let known = Self.known.first(where: { $0.target == self }) { return known.name }
        let host = host.contains(":") && (port != nil || web != nil) ? "[\(host)]" : host
        return (web == .http ? "http://" : web != nil && port != nil ? "https://" : "") + host + (port.map { ":\($0)" } ?? "")
    }

    /// On the person's own network, so a fault past the router doesn't explain its silence.
    public var isLocal: Bool {
        if host == Probe.gateway || host.hasSuffix(".local") || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") { return true }
        if host.contains(":") {
            // fc00::/7 and fe80::/10.
            let first = UInt16(host.prefix { $0 != ":" }, radix: 16) ?? 0
            return first & 0xFE00 == 0xFC00 || first & 0xFFC0 == 0xFE80
        }
        let o = host.split(separator: ".").compactMap { UInt8($0) }
        guard o.count == 4 else { return !host.contains(".") }
        return o[0] == 10 || (o[0] == 172 && (16...31).contains(o[1])) || (o[0] == 192 && o[1] == 168) || (o[0] == 169 && o[1] == 254)
    }

    /// Its host for one IP version; nil when it has none.
    func host(_ family: Probe.Family) -> String? {
        if host == Probe.gateway { return family == .ip4 ? host : nil }
        guard PublicAddress.canonical(host) != nil else { return host }
        return family == (host.contains(":") ? .ip6 : .ip4) ? host : nil
    }

    /// Every host it goes by, so that it never stands for the internet.
    var hosts: [String] { [host] + (Self.known.first { $0.target.host == host }?.addresses ?? []) }

    var isName: Bool { host != Probe.gateway && PublicAddress.canonical(host) == nil }
}

extension String {
    fileprivate func trimmingSuffix(_ end: String) -> String { hasSuffix(end) ? String(dropLast(end.count)) : self }
}

extension PingTarget.Web {
    var defaultPort: Int { self == .http ? 80 : 443 }
}

/// The targets the person typed, the last used first.
public struct Recents: Codable, Equatable, Sendable {
    public private(set) var used: [PingTarget] = []
    public static let limit = 8

    public init() {}

    /// What was typed, then the presets.
    public var list: [PingTarget] { typed + PingTarget.presets }

    /// Versions before 5.3 kept presets here too.
    public var typed: [PingTarget] { used.filter { !$0.isPreset } }

    /// What was typed before that holds `text`; everything for an empty one.
    public func matching(_ text: String) -> [PingTarget] {
        let text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? typed : typed.filter { $0.text.localizedCaseInsensitiveContains(text) }
    }

    public mutating func use(_ target: PingTarget) {
        guard !target.isPreset else { return }
        used.removeAll { $0 == target || $0.isPreset }
        used.insert(target, at: 0)
        used = Array(used.prefix(Self.limit))
    }

    public mutating func remove(_ target: PingTarget) { used.removeAll { $0 == target } }
}
