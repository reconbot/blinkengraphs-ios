import BlinkengraphsCore

/// A way of reaching the target. In the order the app lists them.
public enum Check: String, Codable, CaseIterable, Sendable {
    case ping, web, dns, port

    public func name(_ target: PingTarget) -> String {
        switch self {
        case .ping: "Ping"
        case .web: target.web == .http ? "HTTP" : "HTTPS"
        case .dns: "DNS"
        case .port: "TCP"
        }
    }
}

/// What Advanced sets.
public struct TargetOptions: Codable, Equatable, Sendable {
    public enum IPVersion: String, Codable, CaseIterable, Sendable { case both, ip4, ip6 }

    /// The adapter every check goes out on; `auto` follows the default route.
    public var via = "auto"
    public var intervalMs = 1000
    public var ipVersion = IPVersion.both
    public var off: Set<Check> = []
    /// The port the TCP check knocks on, where the target doesn't name one.
    public var port: Int?

    public init() {}

    public static let intervals = [500, 1000, 5000, 30_000]
}

/// The Probes one target takes, and how the app lists them.
public struct TargetPlan: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public var check: Check
        public var probe: Probe
        /// "Ping IPv4"; the IP version only where the target is checked over both.
        public var label: String
        public var id: Probe { probe }
    }

    public let target: PingTarget
    public let options: TargetOptions
    public let items: [Item]
    /// The target's Hop Traces.
    public let traces: [Probe]
    /// What the engine runs.
    public let config: ProbeConfig

    /// The Verdict still judges the network by hosts known to answer (`References`), never by the
    /// target, whose checks run beside them as a Probe Group.
    public init(_ target: PingTarget, options: TargetOptions = TargetOptions(), defaults: ProbeConfig) {
        self.target = target
        self.options = options
        let families: [Probe.Family] = [.ip4, .ip6].filter {
            target.host($0) != nil && (options.ipVersion == .both || options.ipVersion.rawValue == $0.rawValue)
        }
        func probe(_ scheme: String, _ family: Probe.Family, _ tail: String = "") -> Probe? {
            guard let host = target.host(family) else { return nil }
            let made = Probe("\(scheme)://\(host.contains(":") ? "[\(host)]" : host)\(tail)")
            // Without a family the router's ping is Diagnostics' own Gateway Probe, and runs once.
            return (target == .router ? made : made?.with(family: family))?.with(via: options.via)
        }
        let port = (target.web == nil ? target.port : nil) ?? options.port
        var items: [Item] = []
        for check in Check.allCases where !options.off.contains(check) {
            // Enough to know the service is up: a name's first family only.
            let once = check == .dns || check == .port
            for family in once ? Array(families.prefix(1)) : families {
                let made: Probe? = switch check {
                case .ping: probe("icmp", family)
                case .web: probe((target.web ?? .https).rawValue, family, target.web == nil ? "" : target.port.map { ":\($0)" } ?? "")
                case .dns: probe("dns", family)
                case .port: port.flatMap { probe("tcp", family, ":\($0)") }
                }
                guard let made else { continue }
                let name = check == .port ? "TCP \(port!)" : check.name(target)
                items.append(Item(check: check, probe: made, label: once || families.count == 1 ? name : "\(name) \(family == .ip4 ? "IPv4" : "IPv6")"))
            }
        }
        self.items = items
        // The router is the first hop, so a trace to it says nothing.
        traces = target == .router ? [] : families.compactMap { probe("trace", $0) }

        var config = defaults
        config.diagnostics.via = options.via
        // The Verdict runs once per Diagnostics interval, so that stays a second; each member keeps the chosen one.
        config.diagnostics.intervalMs = min(options.intervalMs, 1000)
        for i in config.diagnostics.members.indices {
            let role = config.diagnostics.members[i].role
            let own = config.diagnostics.members[i].entry.intervalMs
            config.diagnostics.members[i].entry.intervalMs = max(own ?? 0, options.intervalMs)
            // Only the target is traced.
            let other: Probe.Family? = switch options.ipVersion { case .both: nil; case .ip4: .ip6; case .ip6: .ip4 }
            // Both public addresses are shown whichever version is checked.
            let address = role == .publicIP4 || role == .publicIP6
            if role == .traceIP4 || role == .traceIP6 || (other != nil && role.family == other && !address) {
                config.diagnostics.members[i].entry.enabled = false
            }
        }
        config.references = References.standing(for: config.diagnostics, target: target)
        config.groups = [ProbeGroup(name: target.name, intervalMs: options.intervalMs,
                                    probes: items.map { ProbeEntry(url: $0.probe, label: $0.label) }
                                        + traces.map {
                                            ProbeEntry(url: $0, label: families.count == 1 ? target.name
                                                : "\(target.name) \($0.family == .ip4 ? "IPv4" : "IPv6")")
                                        })]
        self.config = config
    }

    /// Apple TV: what the person set up keeps running as it is, with the target's checks beside it (ADR 0036).
    public func config(beside own: ProbeConfig) -> ProbeConfig {
        var both = own
        both.references = References.standing(for: own.diagnostics, target: target)
        // A member the target displaced still runs and is graphed, under its own name.
        let displaced = own.diagnostics.members.filter { m in
            m.role.isInternet && own.diagnostics.enabled && both.references[m.role]?.contains { $0.url == m.entry.url } == false
        }.map(\.entry)
        if !displaced.isEmpty { both.groups.insert(ProbeGroup(name: target.name, intervalMs: own.diagnostics.intervalMs, probes: displaced), at: 0) }
        both.groups += config.groups
        return both
    }

    /// Apple TV's Details: the target's checks are listed apart, so they leave, except those that are
    /// Diagnostics' own; the references come last, so every other Probe keeps its color.
    public func details(_ layout: ProbeLayout, diagnostics: Diagnostics) -> ProbeLayout {
        var layout = layout
        let roles = diagnostics.members.map(\.role), builtIn = diagnostics.members.map(\.entry.url)
        layout.entries.removeAll { e in e.role == nil && !builtIn.contains(e.probe) && items.contains { $0.probe == e.probe } }
        func rank(_ e: ProbeLayout.Entry) -> Int {
            if e.role?.isInternet == true, !e.graphed { return .max }
            return e.role.flatMap(roles.firstIndex) ?? builtIn.firstIndex(of: e.probe) ?? roles.count
        }
        layout.entries = layout.entries.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        for i in layout.entries.indices { layout.entries[i].slot = i }
        return layout
    }

    /// The running Probes as the app shows them: the target's checks take the first colors and are
    /// the only ones graphed, under their own names even where Diagnostics lists them too.
    public func layout(_ schedule: [ScheduledProbe]) -> ProbeLayout {
        var layout = ProbeLayout(schedule)
        for i in layout.entries.indices {
            if let n = items.firstIndex(where: { $0.probe == layout.entries[i].probe }) {
                layout.entries[i].slot = n
                layout.entries[i].graphed = true
                layout.entries[i].label = items[n].label
            } else {
                layout.entries[i].slot += items.count
                layout.entries[i].graphed = false
            }
        }
        return layout
    }
}
