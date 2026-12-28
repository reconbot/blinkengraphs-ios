import Compression
import Foundation
import Lookups
import Network
import Security

/// Gets a file or a page from a stranger's web server (ADR 0047). Not with `URLSession`, which puts no limit on a
/// reply's headers.
enum Web {
    enum Fault: Error {
        case badCertificate
        /// No answer in time, or none that is HTTP.
        case unreachable
    }

    struct Page: Sendable {
        let reply: WebReply
        /// Where it was in the end, after any redirect.
        let url: URL
    }

    /// No file read here comes near it.
    static let limit = 1 << 20

    /// The body of anything but a 200 is left unread. `plain`: whether `http` will do. `tries`: how often an address
    /// is asked while it gives no answer, all of it `within` the same time.
    static func get(_ url: URL, head: Bool = false, limit: Int = limit, redirects: Int = 0, plain: Bool = false, within: Duration = .seconds(15), tries: Int = 1) async throws(Fault) -> Page {
        let ends = ContinuousClock.now + within
        var url = url
        for hop in 0...redirects {
            let reply = try await ask(url, head: head, limit: limit, plain: plain, ends: ends, tries: tries)
            guard hop < redirects, [301, 302, 303, 307, 308].contains(reply.status), let next = reply.headers["location"].flatMap({ URL(string: $0, relativeTo: url) })
            else { return Page(reply: reply, url: url) }
            url = next.absoluteURL
        }
        throw .unreachable
    }

    private static func ask(_ url: URL, head: Bool, limit: Int, plain: Bool, ends: ContinuousClock.Instant, tries: Int) async throws(Fault) -> WebReply {
        var tried = 1
        while true {
            // An address that can't be asked throws here, and isn't tried again.
            let exchange = try Exchange(url, head: head, limit: limit, plain: plain)
            let sent = LookupLog.send("\(head ? "HEAD" : "GET") \(url.absoluteString)" + (tries > 1 ? " (try \(tried) of \(tries))" : ""))
            let result = await exchange.run(within: ends - .now)
            switch result {
            case .success(let reply):
                sent?.reply(reply.logged)
                return reply
            case .failure(let failure):
                sent?.reply("Failed: \(failure.why)")
                let pause = Duration.milliseconds(500 * tried)
                guard failure.fault == .unreachable, tried < tries, ends - .now > pause + .seconds(1), !Task.isCancelled else { throw failure.fault }
                try? await Task.sleep(for: pause)
                tried += 1
            }
        }
    }

    /// Up to `limit`, so a small file can't fill the memory.
    @Sendable static func unzip(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        // The header (RFC 1952 section 2.3), then what its flags add.
        guard bytes.count > 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 8 else { return nil }
        var at = 10
        if bytes[3] & 4 != 0 { at += 2 + Int(bytes[10]) + Int(bytes[11]) << 8 }
        for flag: UInt8 in [8, 16] where bytes[3] & flag != 0 {
            guard at < bytes.count, let end = bytes[at...].firstIndex(of: 0) else { return nil }
            at = end + 1
        }
        if bytes[3] & 2 != 0 { at += 2 }
        guard at < bytes.count - 8 else { return nil }
        var out = [UInt8](repeating: 0, count: limit)
        let count = bytes[at...].withUnsafeBufferPointer {
            compression_decode_buffer(&out, out.count, $0.baseAddress!, $0.count - 8, nil, COMPRESSION_ZLIB)
        }
        return count > 0 && count < limit ? Data(out[..<count]) : nil
    }
}

private struct Failure: Error {
    let fault: Web.Fault
    /// For the debug report.
    let why: String
}

/// One connection and one request. Every callback runs on `queue`.
private final class Exchange: @unchecked Sendable {
    private let queue = DispatchQueue(label: "blinkengraphs.web")
    private let connection: NWConnection
    private let request: Data
    private var reply: WebReply
    private var continuation: CheckedContinuation<Result<WebReply, Failure>, Never>?
    private var connected = false

    init(_ url: URL, head: Bool, limit: Int, plain: Bool) throws(Web.Fault) {
        let secure = url.scheme?.lowercased() == "https"
        guard secure || plain && url.scheme?.lowercased() == "http", let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let host = url.host()?.trimmingCharacters(in: ["[", "]"]), !host.isEmpty,
              // It goes into the request, where a line break would start another header.
              host.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
              let number = UInt16(exactly: url.port ?? (secure ? 443 : 80)), number > 0, let port = NWEndpoint.Port(rawValue: number) else { throw .unreachable }
        let tls = secure ? NWProtocolTLS.Options() : nil
        if let tls { sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1") }
        connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()))
        let path = (parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath) + (parts.percentEncodedQuery.map { "?\($0)" } ?? "")
        let name = (host.contains(":") ? "[\(host)]" : host) + (url.port.map { ":\($0)" } ?? "")
        request = Data("""
        \(head ? "HEAD" : "GET") \(path) HTTP/1.1\r
        Host: \(name)\r
        User-Agent: blinkengraphs\r
        Accept: */*\r
        Accept-Language: en\r
        Accept-Encoding: identity\r
        Connection: close\r
        \r

        """.utf8)
        reply = WebReply(limit: limit, bodiless: head)
    }

    func run(within: Duration) async -> Result<WebReply, Failure> {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                self.continuation = continuation
                connection.stateUpdateHandler = { [self] state in
                    switch state {
                    case .ready:
                        connected = true
                        connection.send(content: request, completion: .contentProcessed { _ in })
                        receive()
                    case .waiting(let error), .failed(let error): finish(.failure(Failure(fault: Self.fault(error), why: "\(error), \(progress)")))
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + max(0, within / .seconds(1))) { [self] in late() }
                // A server that is there says something sooner.
                queue.asyncAfter(deadline: .now() + 8) { [self] in if !reply.hasHeaders { late() } }
            }
        }
    }

    private var progress: String {
        !connected ? "while connecting" : !reply.hasHeaders ? "connected, but no HTTP headers yet" : "after HTTP \(reply.status) and \(reply.body.count) bytes"
    }

    private func late() { finish(.failure(Failure(fault: .unreachable, why: "out of time, \(progress)"))) }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [self] data, _, ended, error in
            guard continuation != nil else { return }
            let lost = error.map { "\($0)" }
            do {
                if let data { try reply.append(data) }
                if reply.isComplete || reply.hasHeaders && reply.status != 200 { return finish(.success(reply)) }
                if ended || error != nil {
                    try reply.close()
                    return finish(.success(reply))
                }
            } catch { return finish(.failure(Failure(fault: .unreachable, why: "\(lost ?? "not a whole HTTP reply"), \(progress)"))) }
            receive()
        }
    }

    private func finish(_ result: Result<WebReply, Failure>) {
        guard let continuation else { return }
        self.continuation = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation.resume(returning: result)
    }

    private static func fault(_ error: NWError) -> Web.Fault {
        guard case .tls(let status) = error else { return .unreachable }
        let certificate = [errSSLXCertChainInvalid, errSSLBadCert, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired, errSSLCertNotYetValid, errSSLHostNameMismatch]
        return certificate.contains(status) ? .badCertificate : .unreachable
    }
}
