#if canImport(Network)
import Foundation
import Lookups
import Network
import Security

/// Tries one port as `Lookups/`'s `ServicePort` says to (ADR 0041): connects, sends the protocol's
/// own opening if it has one, and reads the first thing that comes back.
enum ServiceSockets {
    static func read(_ port: ServicePort, host: String) async -> PortReading {
        // Always first without TLS, so a port that is open but fails at TLS isn't taken for a closed one.
        let plain = port.tls ? ServicePort.Hello.nothing : port.hello
        switch await Exchange(host, port, tls: false, send: plain == .nothing ? nil : port.opening(host: host), wait: plain != .nothing).run() {
        case .refused: return .closed
        case .silent: return .silent
        case .denied: return .denied
        case .noAddress: return .noAddress
        case .heard(let reply):
            if port.tls { return .open(Service(port, reply: await secure(port, host) ?? [])) }
            if port.hello == .web, reply.isEmpty || Service.wantsTLS(reply), let better = await secure(port, host), !better.isEmpty {
                return .open(Service(port.overTLS, reply: better))
            }
            return .open(Service(port, reply: reply))
        }
    }

    private static func secure(_ port: ServicePort, _ host: String) async -> [UInt8]? {
        let port = port.overTLS
        guard case .heard(let reply) = await Exchange(host, port, tls: true, send: port.opening(host: host), wait: true).run() else { return nil }
        return reply
    }
}

/// One connection. Everything runs on its queue.
private final class Exchange: @unchecked Sendable {
    enum Outcome {
        /// Connected; what it sent, which may be nothing.
        case heard([UInt8])
        case refused, silent, denied, noAddress
    }

    /// To connect, and then for the first byte. Mail servers may pause before they greet.
    private static let patience = 4.0
    /// After the last byte, before taking it for all of it.
    private static let quiet = 0.4
    private static let enough = 32_768
    /// For everything it says. One byte at a time would otherwise never be quiet.
    private static let longest = 8.0

    private let queue = DispatchQueue(label: "blinkengraphs.services")
    private let connection: NWConnection
    private let send: [UInt8]?
    private let wait: Bool
    private var continuation: CheckedContinuation<Outcome, Never>?
    private var connected = false
    private var received: [UInt8] = []
    /// Counts reads, so an old deadline can tell it was overtaken.
    private var heard = 0

    private let sent: LookupLog.Sent?

    init(_ host: String, _ port: ServicePort, tls: Bool, send: [UInt8]?, wait: Bool) {
        sent = LookupLog.send("\(tls ? "TLS" : "TCP") \(host):\(port.port)" + (send.map { "\n" + String(decoding: $0, as: UTF8.self) } ?? ""))
        self.send = send
        self.wait = wait
        let parameters: NWParameters
        if tls {
            let options = NWProtocolTLS.Options()
            // Nothing private is sent, and routers and storage boxes sign their own certificates:
            // the question is what listens here, not whether to trust it.
            sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, _, done in done(true) }, queue)
            parameters = NWParameters(tls: options, tcp: NWProtocolTCP.Options())
        } else {
            parameters = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        }
        // A proxy would answer for the host.
        parameters.preferNoProxies = true
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port.port) ?? .any, using: parameters)
    }

    func run() async -> Outcome {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                self.continuation = continuation
                connection.stateUpdateHandler = { [self] in changed($0) }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + Self.patience) { [self] in if !connected { finish(.silent) } }
            }
        }
    }

    private func changed(_ state: NWConnection.State) {
        switch state {
        case .ready:
            connected = true
            guard wait else { return finish(.heard([])) }
            if let send { connection.send(content: Data(send), completion: .contentProcessed { _ in }) }
            receive()
            deadline(Self.patience)
            queue.asyncAfter(deadline: .now() + Self.longest) { [self] in finish(.heard(received)) }
        case .waiting(let error), .failed(let error):
            if connected { return finish(.heard(received)) }
            // https://developer.apple.com/documentation/network/nwpath/unsatisfiedreason/localnetworkdenied
            if connection.currentPath?.unsatisfiedReason == .localNetworkDenied { return finish(.denied) }
            switch error {
            case .posix(.ECONNREFUSED), .posix(.ECONNRESET): finish(.refused)
            case .dns(let code) where [-65538, -65554].contains(code): finish(.noAddress) // kDNSServiceErr_NoSuchName, _NoSuchRecord
            default: finish(.silent)
            }
        default: break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [self] data, _, ended, error in
            guard continuation != nil else { return }
            if let data { received += data }
            if ended || error != nil || received.count >= Self.enough { return finish(.heard(received)) }
            deadline(Self.quiet)
            receive()
        }
    }

    private func deadline(_ seconds: Double) {
        heard += 1
        let now = heard
        queue.asyncAfter(deadline: .now() + seconds) { [self] in if heard == now { finish(.heard(received)) } }
    }

    private func finish(_ outcome: Outcome) {
        guard let continuation else { return }
        self.continuation = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        if case .heard(let bytes) = outcome {
            sent?.reply(bytes.isEmpty ? "Connected" : "Connected, \(bytes.count) bytes\n" + String(decoding: bytes, as: UTF8.self))
        } else {
            sent?.reply("\(outcome)")
        }
        continuation.resume(returning: outcome)
    }
}
#endif
