import BlinkengraphsCore
import Darwin
import Foundation

typealias ProbeOutcome = Measurements.Outcome

/// A send that fails because no route exists for the host's IP version.
func noRoute(_ e: Int32) -> Bool { e == ENETUNREACH || e == EAFNOSUPPORT || e == EADDRNOTAVAIL }

/// Runs blocking socket work off the cooperative pool, which must not block.
func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { cont in
        DispatchQueue.global(qos: .utility).async { cont.resume(returning: work()) }
    }
}

/// One Round of one Probe on one Link, ready to send.
struct ProbeRun: Sendable {
    var probe: Probe
    /// The host as an address: resolved for a name, the Link's for `gateway`. Unused by `dns://system`.
    var address: String
    /// Non-zero pins the Probe to that Link's interface.
    var interface: UInt32
    /// The same pin for Network.framework, which takes an interface type.
    var kind: LinkPath.Kind?
    var timeout: Duration
    /// The Captive-portal member sends a GET (spec rules/probe.md, "HTTP and HTTPS").
    var role: Role?
}

/// Sends each scheme's Probe (spec rules/probe.md, "Schemes"). A Hop Trace and a Public Address
/// are whole lookups of their own, run by the Monitor.
struct ProbeRunners: Sendable {
    let dnsQueryName: String
    let systemDNSDomain: String

    func run(_ r: ProbeRun) async -> ProbeOutcome {
        let probe = r.probe, address = r.address, interface = r.interface, timeout = r.timeout
        // TCP and UDP to the LAN are gated by Local Network Privacy (TN3179), but Apple names no
        // errno for a denied send; EHOSTUNREACH and EPERM are the assumption, and only the
        // Gateway is on the LAN. ICMP isn't gated (docs/research/local-network-privacy.md).
        func failed(_ e: Int32) -> ProbeOutcome {
            if noRoute(e) { return .notSent(.unreachable) }
            return probe.isGateway && probe.scheme != .icmp && (e == EHOSTUNREACH || e == EPERM) ? .notSent(.denied) : .failure
        }
        switch probe.scheme {
        case .icmp:
            switch await offPool({ Sockets.echo(to: address, interface: interface, timeout: timeout) }) {
            case .reply(_, .echoReply, let ms): return .success(ms: ms)
            case .sendFailed(let e): return failed(e)
            case .reply, .timeout: return .failure
            }
        case .tcp:
            guard let port = probe.port.flatMap({ UInt16(exactly: $0) }) else { return .failure }
            switch await offPool({ Sockets.tcpConnect(to: address, port: port, interface: interface, timeout: timeout) }) {
            // A reset is an answer: the port is closed, the host is there.
            case .connected(let ms), .refused(let ms): return .success(ms: ms)
            case .failed(let e): return failed(e)
            case .timeout: return .failure
            }
        case .dns:
            if probe.isSystemDNS {
                return await SystemDNS.run(domain: systemDNSDomain, interface: interface, timeout: timeout)
            }
            guard let type = DNSRecord.code(probe.recordType) else { return .failure }
            let name = probe.queryName ?? dnsQueryName, port = UInt16(exactly: probe.port ?? 53) ?? 53
            switch await offPool({
                Sockets.dnsQuery(name, type: type, server: address, port: port, interface: interface, timeout: timeout)
            }) {
            case .answer(let ms): return .success(ms: ms)
            case .timeout: return .failure
            case .sendFailed(let e): return failed(e)
            }
        case .http, .https:
            return await HTTPProbe.run(probe, address: address, kind: r.kind, get: r.role == .captivePortal, timeout: timeout)
        case .trace, .public, .cpu, .memory, .disk, .net:
            return .failure
        }
    }
}
