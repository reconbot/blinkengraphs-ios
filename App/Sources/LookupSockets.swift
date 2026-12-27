#if os(iOS)
import BlinkengraphsNet
import dnssd
import Foundation
import Lookups
import Network
import Security

/// Sends what `Lookups/` asks for (ADR 0038): the system's resolver, a domain's own name servers,
/// its registry, and its mail servers. Every call ends by itself within a few seconds.
enum LookupSockets {
    // MARK: System resolver

    /// `Lookups.Ask` through dnssd, the resolver the rest of the phone uses, with TXT sets read whole
    /// from the domain's own name servers.
    static let ask: Ask = WholeTexts(ask: { name, type in await Query.run(name, type) }, direct: texts).answer

    private final class Query: @unchecked Sendable {
        /// Every callback, the timeout and the teardown run on it.
        static let queue = DispatchQueue(label: "blinkengraphs.lookups")
        let type: RecordType
        var ref: DNSServiceRef?
        var continuation: CheckedContinuation<DNSAnswer, Never>?
        var records: [Record] = []
        /// Counts callbacks, so the last one can be told.
        var heard = 0

        init(_ type: RecordType) { self.type = type }

        func finish(_ answer: DNSAnswer) {
            guard let continuation else { return }
            self.continuation = nil
            if let ref { DNSServiceRefDeallocate(ref) }
            ref = nil
            continuation.resume(returning: answer)
            Unmanaged.passUnretained(self).release()
        }

        static func run(_ name: String, _ type: RecordType) async -> DNSAnswer {
            await withCheckedContinuation { continuation in
                queue.async {
                    let query = Query(type)
                    query.continuation = continuation
                    let context = Unmanaged.passRetained(query).toOpaque()
                    // ReturnIntermediates: the aliases on the way, and a callback for "there is none".
                    // The root dot keeps the network's search domains out of it.
                    let error = DNSServiceQueryRecord(
                        &query.ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, "\(name).", type.rawValue,
                        UInt16(kDNSServiceClass_IN), { _, flags, _, error, name, type, _, length, data, ttl, context in
                            let query = Unmanaged<Query>.fromOpaque(context!).takeUnretainedValue()
                            if [kDNSServiceErr_NoSuchRecord, kDNSServiceErr_NoSuchName].contains(Int(error)) { return query.finish(.none) }
                            guard Int(error) == kDNSServiceErr_NoError else { return query.finish(.failed) }
                            // Without Add, a cached record is being withdrawn.
                            if flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, let name, let data {
                                let bytes = [UInt8](UnsafeRawBufferPointer(start: data, count: Int(length)))
                                if let r = Record(name: String(cString: name), type: type, ttl: ttl, data: bytes) { query.records.append(r) }
                            }
                            query.heard += 1
                            // An alias alone isn't the answer: what it leads to is still coming. And without
                            // MoreComing only this batch has ended, not the set (dns_sd.h), so wait for a quiet moment:
                            // stopping there could miss a record and report it as absent.
                            guard flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0, query.records.contains(where: { $0.type == query.type }) else { return }
                            let heard = query.heard
                            Query.queue.asyncAfter(deadline: .now() + .milliseconds(50)) {
                                if query.heard == heard { query.finish(.records(query.records)) }
                            }
                        }, context)
                    guard Int(error) == kDNSServiceErr_NoError, let ref = query.ref else {
                        query.ref = nil
                        return query.finish(.failed)
                    }
                    DNSServiceSetDispatchQueue(ref, queue)
                    queue.asyncAfter(deadline: .now() + 5) { query.finish(.failed) }
                }
            }
        }
    }

    /// The name an address gives itself.
    static func reverse(_ address: String) async -> String? {
        await Task.detached { Sockets.reverseDNS(address) }.value
    }

    // MARK: A domain's own name servers

    static func nameServer(_ host: String, zone: String) async -> NameServerReading {
        async let v4 = ask(host, .a)
        async let v6 = ask(host, .aaaa)
        if await v4 == .none, await v6 == .none { return NameServerReading(host: host, outcome: .noAddress) }
        // Twice: one lost datagram isn't a dead server.
        for _ in 0..<2 {
            let id = UInt16.random(in: .min ... .max)
            guard let query = DNSReply.query(id: id, name: zone, type: .soa) else { break }
            let start = ContinuousClock.now
            if let bytes = await datagram(query, to: host), let reply = DNSReply(bytes, id: id) {
                return NameServerReading(host: host, outcome: NameServerReading.outcome(reply, zone: zone, ms: ms(since: start)))
            }
        }
        return NameServerReading(host: host, outcome: .silent)
    }

    /// Over TCP, where nothing is cut to fit a datagram.
    private static let texts: WholeTexts.Direct = { host, name in
        let id = UInt16.random(in: .min ... .max)
        guard let query = DNSReply.query(id: id, name: name, type: .txt) else { return nil }
        return await stream(query, to: host).flatMap { DNSReply($0, id: id) }
    }

    /// One TCP exchange on port 53, each message led by its length (RFC 1035 section 4.2.2).
    private static func stream(_ query: [UInt8], to host: String) async -> [UInt8]? {
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 53, using: .tcp)
        let queue = DispatchQueue(label: "blinkengraphs.name-server")
        defer { connection.cancel() }
        return await withCheckedContinuation { continuation in
            let once = Once<[UInt8]?> { continuation.resume(returning: $0) }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data([UInt8(query.count >> 8), UInt8(query.count & 0xFF)] + query), completion: .contentProcessed { _ in })
                    connection.receive(minimumIncompleteLength: 2, maximumLength: 2) { head, _, _, _ in
                        guard let head, head.count == 2 else { return once.resume(nil) }
                        let length = head.reduce(0) { $0 << 8 | Int($1) }
                        guard length > 0 else { return once.resume(nil) }
                        connection.receive(minimumIncompleteLength: length, maximumLength: length) { body, _, _, _ in
                            once.resume(body.flatMap { $0.count == length ? [UInt8]($0) : nil })
                        }
                    }
                case .failed, .cancelled: once.resume(nil)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) { once.resume(nil) }
        }
    }

    /// One UDP exchange on port 53. By name, so an IPv6-only network can translate it.
    private static func datagram(_ query: [UInt8], to host: String) async -> [UInt8]? {
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 53, using: .udp)
        let queue = DispatchQueue(label: "blinkengraphs.name-server")
        defer { connection.cancel() }
        return await withCheckedContinuation { continuation in
            let once = Once<[UInt8]?> { continuation.resume(returning: $0) }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data(query), completion: .contentProcessed { _ in })
                    connection.receiveMessage { data, _, _, _ in once.resume(data.map { [UInt8]($0) }) }
                case .failed, .cancelled: once.resume(nil)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) { once.resume(nil) }
        }
    }

    // MARK: Registries

    /// Ephemeral: no cookies or cache, so a lookup leaves nothing behind.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        return URLSession(configuration: configuration)
    }()

    private static func get(_ url: URL) async -> (status: Int, body: Data)? {
        guard let (data, response) = try? await session.data(from: url), let http = response as? HTTPURLResponse else { return nil }
        return (http.statusCode, data)
    }

    @MainActor private static var servers: RDAPServers?
    /// By IANA's file name, `ipv4` or `ipv6`.
    @MainActor private static var networks: [String: RDAPNetworks] = [:]

    /// Who holds a public address.
    @MainActor static func owner(_ address: String) async -> OwnerReading {
        let file = address.contains(":") ? "ipv6" : "ipv4"
        if networks[file] == nil, let list = await get(URL(string: "https://data.iana.org/rdap/\(file).json")!), list.status == 200 {
            networks[file] = RDAPNetworks(list.body)
        }
        guard let list = networks[file] else { return .unanswered }
        guard let url = list.url(for: address) else { return .unlisted }
        guard let reply = await get(url) else { return .unanswered }
        if reply.status == 404 { return .unlisted }
        return reply.status == 200 ? NetworkOwner(rdap: reply.body).map { .found($0) } ?? .unanswered : .unanswered
    }

    @MainActor private static func rdapServers() async -> RDAPServers? {
        if servers == nil, let list = await get(URL(string: "https://data.iana.org/rdap/dns.json")!), list.status == 200 {
            servers = RDAPServers(list.body)
        }
        return servers
    }

    /// A zone can sit below the name that was registered, so a name the registry doesn't know is
    /// tried without its first label.
    static func registration(_ zone: String) async -> RegistrationReading {
        guard let list = await rdapServers() else { return .unanswered }
        var labels = zone.split(separator: ".")
        while labels.count >= 2 {
            guard let url = list.url(for: labels.joined(separator: ".")) else { return .noRDAP }
            guard let reply = await get(url) else { return .unanswered }
            if reply.status == 200 { return Registration(rdap: reply.body).map { .found($0) } ?? .unanswered }
            guard reply.status == 404 else { return .unanswered }
            labels.removeFirst()
        }
        return .missing
    }

    // MARK: Web certificate

    /// What a web server shows for itself, read even where a browser would refuse it. The handshake
    /// ends there, so no request is sent.
    static func certificate(_ host: String, port: UInt16) async -> CertificateReading {
        let start = ContinuousClock.now
        let queue = DispatchQueue(label: "blinkengraphs.certificate")
        let tls = NWProtocolTLS.Options()
        return await withCheckedContinuation { continuation in
            let once = Once<CertificateReading> { continuation.resume(returning: $0) }
            sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { handshake, _, decide in
                // As sent. Asking the trust object for its chain would evaluate it, online and unbounded.
                nonisolated(unsafe) var chain: [SecCertificate] = []
                _ = sec_protocol_metadata_access_peer_certificate_chain(handshake) { chain.append(sec_certificate_copy_ref($0).takeRetainedValue()) }
                let sent = chain
                decide(false)
                let took = ms(since: start)
                @Sendable func answer(fetching: Bool) -> CertificateReading { certificate(sent, host: host, fetching: fetching).map { .found($0, ms: took) } ?? .none }
                let quick = answer(fetching: false)
                guard case .found(let c, _) = quick, c.fault == .untrusted else { return once.resume(quick) }
                // A browser fetches a certificate the server forgot to send. For one nobody vouches for,
                // that search can take longer than anyone waits.
                DispatchQueue.global().async { once.resume(answer(fetching: true)) }
                queue.asyncAfter(deadline: .now() + 3) { once.resume(quick) }
            }, queue)
            let connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: NWParameters(tls: tls))
            connection.stateUpdateHandler = { state in
                switch state {
                // A refused connection waits for a better network, which wouldn't change the answer.
                case .waiting(.posix(.ECONNREFUSED)), .failed(.tls), .failed(.posix(.ECONNRESET)): once.resume(.none)
                case .waiting(.dns), .failed, .cancelled: once.resume(.unanswered)
                default: break
                }
            }
            connection.start(queue: queue)
            // Holds the connection until then, and ends it.
            queue.asyncAfter(deadline: .now() + 6) {
                once.resume(.unanswered)
                connection.cancel()
            }
        }
    }

    /// `fetching`: whether missing certificates may be looked for online.
    private static func certificate(_ chain: [SecCertificate], host: String, fetching: Bool) -> Certificate? {
        guard let own = chain.first, let starts = SecCertificateCopyNotValidBeforeDate(own) as Date?,
              let expires = SecCertificateCopyNotValidAfterDate(own) as Date? else { return nil }
        func holds(_ name: String?) -> Bool {
            var trust: SecTrust?
            SecTrustCreateWithCertificates(chain as CFArray, SecPolicyCreateSSL(true, name as CFString?), &trust)
            guard let trust else { return false }
            SecTrustSetNetworkFetchAllowed(trust, fetching)
            return SecTrustEvaluateWithError(trust, nil)
        }
        func summary(_ c: SecCertificate) -> String? { SecCertificateCopySubjectSummary(c) as String? }
        return Certificate(subject: summary(own) ?? host, issuer: chain.dropFirst().first.flatMap(summary), starts: starts, expires: expires,
                           trusted: holds(nil), named: holds(host), now: Date())
    }

    // MARK: Mail policy

    /// Senders follow no redirect to a policy (RFC 8461 section 3.3).
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest _: URLRequest) async -> URLRequest? { nil }
    }

    static func policy(_ url: String) async -> MTASTS.File {
        do {
            let (data, response) = try await session.data(for: URLRequest(url: URL(string: url)!), delegate: NoRedirects())
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { return .failed(.status(status)) }
            // Section 3.3 suggests this limit.
            return data.count <= 65_536 ? .text(String(decoding: data, as: UTF8.self)) : .failed(.invalid)
        } catch let error as URLError where certificateErrors.contains(error.code) {
            return .failed(.badCertificate)
        } catch {
            return .failed(.unreachable)
        }
    }

    // MARK: Mail servers

    /// A mail server known to be up, asked only when none of a domain's answers on port 25:
    /// Cloudflare's, for its Email Routing. If it is silent too, the network blocks the port.
    static func port25Open() async -> Bool {
        switch await receivingServer("route1.mx.cloudflare.net") {
        case .greeted, .turnedAway: true
        default: false
        }
    }

    static func receivingServer(_ host: String) async -> MailServerReading {
        let start = ContinuousClock.now
        let mail = SMTPConversation(session, host: host, port: 25)
        defer { mail.close() }
        do {
            let greeting = try await mail.reply()
            let took = ms(since: start)
            guard greeting.code == 220 else { return .turnedAway(ms: took) }
            let hello = try await mail.hello()
            try? await mail.send("QUIT")
            return .greeted(ms: took, encrypts: hello.offersSTARTTLS)
        } catch let error as URLError where error.code == .cannotConnectToHost {
            return .refused
        } catch let error as URLError where error.code == .cannotFindHost || error.code == .dnsLookupFailed {
            return .noAddress
        } catch {
            return .silent
        }
    }

    /// Connects as a mail app would, up to the point where it would send a password.
    static func sendingServer(_ server: SendingServer) async -> SendingReading {
        let start = ContinuousClock.now
        let mail = SMTPConversation(session, host: server.host, port: Int(server.port))
        defer { mail.close() }
        var secured = false
        do {
            if server.security == .tls {
                mail.secure()
                secured = true
            }
            guard try await mail.reply().code == 220 else { return .silent(server) }
            if server.security == .startTLS {
                guard try await mail.hello().offersSTARTTLS else { return .noTLS(server) }
                try await mail.send("STARTTLS")
                guard try await mail.reply().code == 220 else { return .noTLS(server) }
                mail.secure()
                secured = true
                guard try await mail.hello().code == 250 else { return .silent(server) }
            }
            try? await mail.send("QUIT")
            return .secure(server, ms: ms(since: start))
        } catch let error as URLError where secured && certificateErrors.contains(error.code) {
            return .badCertificate(server)
        } catch {
            return .silent(server)
        }
    }

    private static let certificateErrors: [URLError.Code] = [
        .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
    ]

    private static func ms(since start: ContinuousClock.Instant) -> Double { (ContinuousClock.now - start).milliseconds }
}

/// Takes the first of several answers: a callback, a second one, or a timeout.
private final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var take: (@Sendable (T) -> Void)?
    init(_ take: @escaping @Sendable (T) -> Void) { self.take = take }
    func resume(_ value: T) {
        let take = lock.withLock {
            defer { self.take = nil }
            return self.take
        }
        take?(value)
    }
}

/// SMTP over a stream task: the one public API that can start TLS on an open connection.
/// Network.framework can't: https://developer.apple.com/forums/thread/109149
private final class SMTPConversation {
    /// For the whole conversation, so a server that says nothing can't hold the screen up.
    private static let limit = Duration.seconds(8)

    private let task: URLSessionStreamTask
    private let ends = ContinuousClock.now + limit
    private var unread = Data()

    init(_ session: URLSession, host: String, port: Int) {
        task = session.streamTask(withHostName: host, port: port)
        task.resume()
    }

    func send(_ line: String) async throws {
        try await step { [task] timeout, done in
            task.write(Data("\(line)\r\n".utf8), timeout: timeout) { done($0.map(Result.failure) ?? .success(())) }
        }
    }

    /// An address literal, since a phone has no host name, and one that tells the server nothing.
    func hello() async throws -> SMTPReply {
        try await send("EHLO [127.0.0.1]")
        return try await reply()
    }

    func reply() async throws -> SMTPReply {
        while unread.count < 16_384 {
            if let reply = SMTPReply(String(decoding: unread, as: UTF8.self)) {
                unread = Data()
                return reply
            }
            let (data, ended) = try await step { [task] timeout, done in
                task.readData(ofMinLength: 1, maxLength: 4096, timeout: timeout) { data, ended, error in
                    done(error.map(Result.failure) ?? .success((data, ended)))
                }
            }
            if let data { unread += data }
            if ended, data?.isEmpty ?? true { break }
        }
        throw URLError(.badServerResponse)
    }

    func secure() {
        // Anything sent before TLS began isn't to be trusted after it (RFC 3207 section 4.2).
        unread = Data()
        task.startSecureConnection()
    }

    func close() { task.cancel() }

    /// One read or write. The task can call its handler twice, which crashes the `async` forms of
    /// these methods (a 5.2.0 crash report), and its own timeout is backed by one here.
    private func step<T: Sendable>(_ start: (TimeInterval, @escaping @Sendable (Result<T, any Error>) -> Void) -> Void) async throws -> T {
        let left = (ends - .now) / .seconds(1)
        guard left > 0 else { throw URLError(.timedOut) }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once<Result<T, any Error>> { continuation.resume(with: $0) }
            start(left) { once.resume($0) }
            DispatchQueue.global().asyncAfter(deadline: .now() + left) { once.resume(.failure(URLError(.timedOut))) }
        }
    }
}
#endif
