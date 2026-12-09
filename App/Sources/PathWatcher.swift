import BlinkengraphsCore
import CoreTelephony
import Foundation
import Network

/// What `NWPathMonitor` says about the current route, reduced to what the app shows and uses.
struct PathState: Equatable, Sendable {
    /// Up until NWPathMonitor says otherwise, so launch doesn't flash Offline.
    var satisfied = true
    var interfaces: [String] = []
    /// BSD name of the preferred interface (en0, pdp_ip0); with the Gateway it names the Link.
    var interfaceName: String?
    /// The Gateway's IPv4 address, when the path has one.
    var gateway: String?
    var expensive = false
    var constrained = false
    var ipv4 = false
    var ipv6 = false
    var dns = false
    /// iOS 26+: Apple's coarse rating of the link layer. Only for display; Apple says not to gate on it.
    var linkQuality: String?
    /// LTE, 5G and so on, when the path uses cellular.
    var radio: String?
    /// The data SIM, when the preferred interface is cellular; it names the Link with the interface.
    var sim: String?
    /// "SIM 2", only when the phone has two lines.
    var simLabel: String?
    /// The preferred interface is a tunnel: a VPN app, iCloud Private Relay or a Tailscale exit node.
    var vpn = false

    init() {}

    var link: Link { Link(interface: Self.linkName(interfaceName ?? "none", sim: sim), gateway: gateway) }

    /// Each data SIM is its own Link (ADR 0014). Both use the same interface and have no Gateway,
    /// so without the SIM in the name two carriers' History and stats merged.
    static func linkName(_ interface: String, sim: String?) -> String {
        sim.map { "\(interface)#\($0)" } ?? interface
    }

    /// One entry per interface kind, in preference order. iOS lists every interface it could use,
    /// several cellular ones among them, and a VPN app's tunnel even when it carries nothing, so
    /// VPN appears only when traffic goes through it. The chips and the report both read this.
    var shownInterfaces: [String] {
        var seen = Set<String>()
        return interfaces.filter { ($0 != "VPN" || vpn) && seen.insert($0).inserted }
            .map { $0 == "Cellular" ? ["Cellular", radio, simLabel].compactMap { $0 }.joined(separator: " ") : $0 }
    }

    /// The connection as labelled facts, for the report; the chips show the same facts.
    var facts: [(label: String, value: String)] {
        var out: [(String, String)] = [
            ("Path", satisfied ? "Up" : "Down"),
            ("Via", satisfied ? shownInterfaces.joined(separator: " · ").nonEmpty ?? "—" : "—"),
            ("Supports", [ipv4 ? "IPv4" : nil, ipv6 ? "IPv6" : nil, dns ? "DNS" : nil].compactMap { $0 }.joined(separator: ", ")),
            ("Gateway", gateway ?? "—"),
        ]
        if let linkQuality { out.append(("Link quality", linkQuality)) }
        if expensive { out.append(("Metered", "yes")) }
        if constrained { out.append(("Low Data", "yes")) }
        return out
    }

    init(_ path: NWPath) {
        satisfied = path.status == .satisfied
        interfaces = path.availableInterfaces.map { i in
            switch i.type {
            case .wifi: "Wi-Fi"
            case .cellular: "Cellular"
            case .wiredEthernet: "Ethernet"
            case .loopback: "Loopback"
            // utun and ipsec are tunnels: a VPN or iCloud Private Relay.
            default: i.name.hasPrefix("utun") || i.name.hasPrefix("ipsec") ? "VPN" : i.name
            }
        }
        interfaceName = path.availableInterfaces.first?.name
        vpn = interfaceName.map { $0.hasPrefix("utun") || $0.hasPrefix("ipsec") } ?? false
        gateway = Self.gateway(of: path)
        expensive = path.isExpensive
        constrained = path.isConstrained
        ipv4 = path.supportsIPv4
        ipv6 = path.supportsIPv6
        dns = path.supportsDNS
        if #available(iOS 26, *) {
            switch path.linkQuality {
            case .good: linkQuality = "Good"
            case .moderate: linkQuality = "Moderate"
            case .minimal: linkQuality = "Minimal"
            default: linkQuality = nil
            }
        }
        if path.usesInterfaceType(.cellular) {
            radio = DataSIM.shared.radio
            simLabel = DataSIM.shared.label
        }
        if path.availableInterfaces.first?.type == .cellular { sim = DataSIM.shared.id }
    }

    /// The path's IPv4 Gateway, when it is a router (not a 464XLAT translator). A cellular Link
    /// has none: the carrier's first hop isn't the user's network and often ignores ping, which
    /// read as "Gateway unreachable: Wi-Fi or LAN problem" with no Wi-Fi in sight (spec rules/probe.md, "Hosts").
    static func gateway(of path: NWPath) -> String? {
        guard path.availableInterfaces.first?.type != .cellular else { return nil }
        return path.gateways.lazy.compactMap { endpoint -> String? in
            guard case .hostPort(.ipv4(let a), _) = endpoint else { return nil }
            let ip = a.rawValue.map(String.init).joined(separator: ".")
            return Gateway.isRouter(ip) ? ip : nil
        }.first
    }
}

/// The line carrying cellular data, from CoreTelephony. With two SIMs iOS uses one for data and
/// can switch between them ("Allow Cellular Data Switching"); the carrier's name has no public
/// API since iOS 16.4, so a SIM is known only by its service identifier.
/// https://developer.apple.com/documentation/coretelephony/cttelephonynetworkinfo/dataserviceidentifier
final class DataSIM: NSObject, CTTelephonyNetworkInfoDelegate, @unchecked Sendable {
    static let shared = DataSIM()

    private let info = CTTelephonyNetworkInfo()
    private let lock = NSLock()
    private var handlers: [@Sendable () -> Void] = []

    override private init() {
        super.init()
        info.delegate = self
    }

    var id: String? { info.dataServiceIdentifier }

    /// "SIM 2": the data SIM's place among the phone's lines, in identifier order. Nil with one line.
    var label: String? {
        guard let id, let ids = info.serviceCurrentRadioAccessTechnology?.keys.sorted(), ids.count > 1,
              let n = ids.firstIndex(of: id) else { return nil }
        return "SIM \(n + 1)"
    }

    /// The data SIM's radio technology. Cell ID and signal strength have no public API.
    var radio: String? {
        guard let techs = info.serviceCurrentRadioAccessTechnology else { return nil }
        let tech = id.flatMap { techs[$0] } ?? techs.values.first
        switch tech {
        case CTRadioAccessTechnologyNR: return "5G"
        case CTRadioAccessTechnologyNRNSA: return "5G NSA"
        case CTRadioAccessTechnologyLTE: return "LTE"
        case CTRadioAccessTechnologyWCDMA, CTRadioAccessTechnologyHSDPA, CTRadioAccessTechnologyHSUPA,
             CTRadioAccessTechnologyCDMAEVDORev0, CTRadioAccessTechnologyCDMAEVDORevA,
             CTRadioAccessTechnologyCDMAEVDORevB, CTRadioAccessTechnologyeHRPD: return "3G"
        case CTRadioAccessTechnologyEdge, CTRadioAccessTechnologyGPRS, CTRadioAccessTechnologyCDMA1x: return "2G"
        default: return nil
        }
    }

    /// The watchers restart on resume; `clear` drops the stopped ones' handlers.
    func onSwitch(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { handlers.append(handler) }
    }

    func clear() { lock.withLock { handlers = [] } }

    func dataServiceIdentifierDidChange(_ identifier: String) {
        lock.withLock { handlers }.forEach { $0() }
    }
}

final class PathWatcher: Sendable {
    private let monitor = NWPathMonitor()

    func start(_ onChange: @escaping @Sendable (PathState) -> Void) {
        monitor.pathUpdateHandler = { onChange(PathState($0)) }
        // iOS can switch the data SIM without the path changing: same interface, new carrier.
        DataSIM.shared.onSwitch { [monitor] in onChange(PathState(monitor.currentPath)) }
        monitor.start(queue: DispatchQueue(label: "blinkengraphs.path"))
    }

    func stop() {
        DataSIM.shared.clear()
        monitor.cancel()
    }
}

/// One active Link besides the default route, as its own typed path monitor sees it.
struct LinkPath: Equatable, Sendable {
    enum Kind: String, Sendable { case wifi = "Wi-Fi", cellular = "Cellular", wired = "Ethernet" }
    var kind: Kind
    var link: Link
    /// For IP_BOUND_IF: Probes on this Link leave through this interface.
    var index: UInt32
    var gateway: String?
    var ipv4: Bool
    var ipv6: Bool
}

/// Watches each interface type on its own (docs/research/multi-link-probing.md, section 3), so
/// cellular is seen while Wi-Fi carries the default route.
final class LinkWatcher: Sendable {
    private let monitors: [(LinkPath.Kind, NWPathMonitor)] = [
        (.wifi, NWPathMonitor(requiredInterfaceType: .wifi)),
        (.cellular, NWPathMonitor(requiredInterfaceType: .cellular)),
        (.wired, NWPathMonitor(requiredInterfaceType: .wiredEthernet)),
    ]

    /// Reports each kind's Link, or nil when that kind has no working path.
    func start(_ onChange: @escaping @Sendable (LinkPath.Kind, LinkPath?) -> Void) {
        for (kind, monitor) in monitors {
            let report: @Sendable (NWPath) -> Void = { path in
                guard path.status == .satisfied, let i = path.availableInterfaces.first else { return onChange(kind, nil) }
                let gateway = PathState.gateway(of: path)
                let name = PathState.linkName(i.name, sim: kind == .cellular ? DataSIM.shared.id : nil)
                onChange(kind, LinkPath(kind: kind, link: Link(interface: name, gateway: gateway), index: UInt32(i.index),
                                        gateway: gateway, ipv4: path.supportsIPv4, ipv6: path.supportsIPv6))
            }
            monitor.pathUpdateHandler = report
            if kind == .cellular { DataSIM.shared.onSwitch { [monitor] in report(monitor.currentPath) } }
            monitor.start(queue: DispatchQueue(label: "blinkengraphs.link.\(kind.rawValue)"))
        }
    }

    func stop() { monitors.forEach { $0.1.cancel() } }
}
