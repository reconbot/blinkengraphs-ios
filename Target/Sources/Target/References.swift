import BlinkengraphsCore

/// The hosts that show whether the internet works, whatever the target (ADR 0039). One answering
/// is enough. The target is never one of them: its own silence can't say whose fault that is.
enum References {
    /// In order of preference. Google gets no pings: it says its services aren't meant for them.
    private static let hosts: [(host: PingTarget, pings: Bool)] = [(.cloudflare, true), (.google, false)]
    /// Two, so one host's outage is not the internet's.
    private static let count = 2

    /// Gives `config`'s Internet members their references, and returns the members `target` displaced.
    /// A role with no reference is switched off, or the engine would ask the target in its place.
    static func stand(in config: inout ProbeConfig, target: PingTarget) -> [ProbeEntry] {
        config.references = standing(for: config.diagnostics, target: target)
        var displaced: [ProbeEntry] = []
        for i in config.diagnostics.members.indices {
            let member = config.diagnostics.members[i]
            guard let hosts = config.references[member.role] else { continue }
            if !hosts.contains(where: { $0.url == member.entry.url }) { displaced.append(member.entry) }
            if hosts.isEmpty { config.diagnostics.members[i].entry.enabled = false }
        }
        return displaced
    }

    /// Who stands for each Internet member of `diagnostics` while `target` is measured. A member
    /// the person pointed at a host of their own keeps it, beside one of ours.
    private static func standing(for diagnostics: Diagnostics, target: PingTarget) -> [Role: [ProbeEntry]] {
        var out: [Role: [ProbeEntry]] = [:]
        for member in diagnostics.members where member.role.isInternet {
            guard let family = member.role.family else { continue }
            let own = target.isHost(member.entry.url.host) ? [] : [member.entry]
            let ours = hosts.filter { !target.isHost($0.host.host) && ($0.pings || !member.role.isICMP) }.compactMap { host, _ -> ProbeEntry? in
                guard let address = host.host(family), own.isEmpty || !host.isHost(member.entry.url.host),
                      let probe = Probe("\(member.entry.url.scheme.rawValue)://\(address.contains(":") ? "[\(address)]" : address)")
                else { return nil }
                return ProbeEntry(url: probe, label: "\(host.name) \(family == .ip4 ? "IPv4" : "IPv6")", graph: [])
            }
            out[member.role] = Array((own + ours).prefix(count))
        }
        return out
    }

    /// What `layout` runs as references, by name.
    static func names(in layout: ProbeLayout) -> [String] {
        layout.entries.filter { $0.role?.isInternet == true }.map { PingTarget.name($0.probe.host) }
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

extension ProbeLayout {
    /// The hosts that show whether the internet works, as a person calls them.
    public var referenceNames: [String] { References.names(in: self) }
}
