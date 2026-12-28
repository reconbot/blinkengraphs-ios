import BlinkengraphsCore

/// The hosts that show whether the internet works, whatever the target (spec rules/target.md, "Reference Hosts").
enum References {
    /// Who stands for each Internet member of `diagnostics` while `target` is measured: never the target.
    static func standing(for diagnostics: Diagnostics, target: PingTarget) -> [Role: [ProbeEntry]] {
        let members = diagnostics.members.filter { $0.role.isInternet }.map {
            ($0.role, ReferenceHost.standing(for: $0.entry, role: $0.role, hosts: diagnostics.referenceHosts, chosen: [target.host]))
        }
        return Dictionary(members) { first, _ in first }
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
