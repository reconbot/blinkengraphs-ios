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

    /// The body of anything but a 200 is left unread. `plain`: whether `http` will do.
    static func get(_ url: URL, head: Bool = false, limit: Int = limit, redirects: Int = 0, plain: Bool = false, within: Duration = .seconds(15)) async throws(Fault) -> Page {
        let ends = ContinuousClock.now + within
        var url = url
        for hop in 0...redirects {
            let reply = try await Exchange(url, head: head, limit: limit, plain: plain).run(within: ends - .now)
            guard hop < redirects, [301, 302, 303, 307, 308].contains(reply.status), let next = reply.headers["location"].flatMap({ URL(string: $0, relativeTo: url) })
            else { return Page(reply: reply, url: url) }
            url = next.absoluteURL
        }
        throw .unreachable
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

/// One connection and one request. Every callback runs on `queue`.
private final class Exchange: @unchecked Sendable {
    private let queue = DispatchQueue(label: "blinkengraphs.web")
    private let connection: NWConnection
    private let request: Data
    private var reply: WebReply
    private var continuation: CheckedContinuation<Result<WebReply, Web.Fault>, Never>?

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

    func run(within: Duration) async throws(Web.Fault) -> WebReply {
        try await withCheckedContinuation { continuation in
            queue.async { [self] in
                self.continuation = continuation
                connection.stateUpdateHandler = { [self] state in
                    switch state {
                    case .ready:
                        connection.send(content: request, completion: .contentProcessed { _ in })
                        receive()
                    case .waiting(let error), .failed(let error): finish(.failure(Self.fault(error)))
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + max(0, within / .seconds(1))) { [self] in finish(.failure(.unreachable)) }
                // A server that is there says something sooner.
                queue.asyncAfter(deadline: .now() + 8) { [self] in if !reply.hasHeaders { finish(.failure(.unreachable)) } }
            }
        }.get()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [self] data, _, ended, error in
            guard continuation != nil else { return }
            do {
                if let data { try reply.append(data) }
                if reply.isComplete || reply.hasHeaders && reply.status != 200 { return finish(.success(reply)) }
                if ended || error != nil {
                    try reply.close()
                    return finish(.success(reply))
                }
            } catch { return finish(.failure(.unreachable)) }
            receive()
        }
    }

    private func finish(_ result: Result<WebReply, Web.Fault>) {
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
