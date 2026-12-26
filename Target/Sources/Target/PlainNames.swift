import BlinkengraphsCore
import Foundation

extension ProbeLayout {
    /// `text` with each Probe's address as a name, for the Verdict's sentences:
    /// "https://[2606:4700:4700::1111]/" reads "Cloudflare HTTPS IPv6".
    public func plain(_ text: String) -> String {
        // Longest first: one address can begin another.
        entries.sorted { $0.probe.url.count > $1.probe.url.count }
            .reduce(text) { $0.replacingOccurrences(of: $1.probe.url, with: Self.plainName($1)) }
    }

    private static func plainName(_ entry: Entry) -> String {
        switch entry.role {
        case .gateway: return "Router"
        case .systemDNS: return "Your DNS server"
        default:
            let probe = entry.probe, sends = probe.scheme == .icmp ? "ping" : probe.scheme.rawValue.uppercased()
            let six = probe.family == .ip6 || probe.host.contains(":")
            return "\(PingTarget.name(probe.host)) \(sends)\(six ? " IPv6" : "")"
        }
    }
}
