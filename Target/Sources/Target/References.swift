import BlinkengraphsCore

/// The hosts that show whether the internet works, whatever the target (ADR 0039). One answering
/// is enough. The target is never one of them: its own silence can't say whose fault that is.
enum References {
    /// In order of preference. Each answers ping, and HTTPS with a certificate for its address.
    private static let hosts: [PingTarget] = [.cloudflare, .quad9, .openDNS]
    /// Two, so one host's outage is not the internet's.
    private static let count = 2

    /// Who stands for each Internet member of `diagnostics` while `target` is measured. A member
    /// the person pointed at a host of their own keeps it, beside one of ours.
    static func standing(for diagnostics: Diagnostics, target: PingTarget) -> [Role: [ProbeEntry]] {
        var out: [Role: [ProbeEntry]] = [:]
        for member in diagnostics.members where member.role.isInternet {
            guard let family = member.role.family else { continue }
            let own = target.isHost(member.entry.url.host) ? [] : [member.entry]
            let ours = hosts.filter { !target.isHost($0.host) }.compactMap { host -> ProbeEntry? in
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
