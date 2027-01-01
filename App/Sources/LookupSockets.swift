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
    static let ask: Ask = WholeTexts(ask: { name, type in await Query.run(name, type) }, exchange: exchange).answer

    /// Of one question. Nobody reads further, and a reply can hold thousands.
    private static let mostRecords = 1000

    private final class Query: @unchecked Sendable {
        /// Every callback, the timeout and the teardown run on it.
        static let queue = DispatchQueue(label: "blinkengraphs.lookups")
        let type: RecordType
        var ref: DNSServiceRef?
        var continuation: CheckedContinuation<DNSAnswer, Never>?
        var records: [Record] = []
        /// Counts callbacks, so the last one can be told.
        var heard = 0

        let sent: LookupLog.Sent?

        init(_ type: RecordType, _ sent: LookupLog.Sent?) { self.type = type; self.sent = sent }

        /// `why`: what the system said of a failure.
        func finish(_ answer: DNSAnswer, _ why: String? = nil) {
            guard let continuation else { return }
            sent?.reply(why ?? answer.logged)
            self.continuation = nil
            if let ref { DNSServiceRefDeallocate(ref) }
            ref = nil
            continuation.resume(returning: answer)
            Unmanaged.passUnretained(self).release()
        }

        static func run(_ name: String, _ type: RecordType) async -> DNSAnswer {
            // Here, since the queue below doesn't inherit the log's scope.
            let sent = LookupLog.send("\("\(type)".uppercased()) \(name), system resolver")
            return await withCheckedContinuation { continuation in
                queue.async {
                    let query = Query(type, sent)
                    query.continuation = continuation
                    let context = Unmanaged.passRetained(query).toOpaque()
                    // ReturnIntermediates: the aliases on the way, and a callback for "there is none".
                    // The root dot keeps the network's search domains out of it.
                    let error = DNSServiceQueryRecord(
                        &query.ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, "\(name).", type.rawValue,
                        UInt16(kDNSServiceClass_IN), { _, flags, _, error, name, type, _, length, data, ttl, context in
                            let query = Unmanaged<Query>.fromOpaque(context!).takeUnretainedValue()
                            if [kDNSServiceErr_NoSuchRecord, kDNSServiceErr_NoSuchName].contains(Int(error)) { return query.finish(.none) }
                            guard Int(error) == kDNSServiceErr_NoError else { return query.finish(.failed, "Failed: dnssd error \(error)") }
                            // Without Add, a cached record is being withdrawn.
                            if flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, let name, let data {
                                let bytes = [UInt8](UnsafeRawBufferPointer(start: data, count: Int(length)))
                                if query.records.count < mostRecords, let r = Record(name: String(cString: name), type: type, ttl: ttl, data: bytes) { query.records.append(r) }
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
                        return query.finish(.failed, "Failed: dnssd error \(error)")
                    }
                    DNSServiceSetDispatchQueue(ref, queue)
                    queue.asyncAfter(deadline: .now() + 5) { query.finish(.failed, "No answer in 5 s, \(query.records.count) records so far") }
                }
            }
        }
    }

    /// The name an address gives itself.
    static func reverse(_ address: String) async -> String? {
        let sent = LookupLog.send("PTR \(address), system resolver")
        let name = await Task.detached { Sockets.reverseDNS(address) }.value
        sent?.reply(name ?? "No name")
        return name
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
            let sent = LookupLog.send("SOA \(zone), asked of \(host) over UDP")
            let bytes = await datagram(query, to: host), reply = bytes.flatMap { DNSReply($0, id: id) }
            sent?.reply(reply?.logged ?? (bytes == nil ? "No answer" : "Not a DNS reply"))
            if let reply {
                return NameServerReading(host: host, outcome: NameServerReading.outcome(reply, zone: zone, ms: ms(since: start)))
            }
        }
        return NameServerReading(host: host, outcome: .silent)
    }

    /// Over TCP, where nothing is cut to fit a datagram.
    static let exchange: Exchange = { host, question in
        let id = UInt16.random(in: .min ... .max)
        guard let query = DNSReply.query(id: id, question) else { return nil }
        let sent = LookupLog.send("\("\(question.type)".uppercased()) \(question.name), asked of \(host) over TCP")
        let bytes = await stream(query, to: host), reply = bytes.flatMap { DNSReply($0, id: id) }
        sent?.reply(reply?.logged ?? (bytes == nil ? "No answer" : "Not a DNS reply"))
        return reply
    }

    /// For many small questions at once: over UDP, twice as one lost datagram isn't silence, and over TCP where the reply was cut.
    /// Not in the log, which hundreds of these would fill.
    static let quick: Exchange = { host, question in
        for _ in 0..<2 {
            let id = UInt16.random(in: .min ... .max)
            guard let query = DNSReply.query(id: id, question) else { return nil }
            guard let reply = await datagram(query, to: host).flatMap({ DNSReply($0, id: id) }) else { continue }
            return reply.truncated ? await exchange(host, question) : reply
        }
        return nil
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

    /// One lost connection must not read as a registry without an answer.
    private static func get(_ url: URL) async -> WebReply? {
        guard let reply = try? await Web.get(url, redirects: 5, tries: tries).reply, !reply.isCut else { return nil }
        return reply
    }

    private static let tries = 3

    @MainActor private static var servers: RDAPServers?
    /// By IANA's file name, `ipv4` or `ipv6`.
    @MainActor private static var networks: [String: RDAPNetworks] = [:]

    /// Who holds a public address.
    @MainActor static func owner(_ address: String) async -> OwnerReading {
        let file = address.contains(":") ? "ipv6" : "ipv4"
        if networks[file] == nil, let list = await get(URL(string: "https://data.iana.org/rdap/\(file).json")!), list.status == 200 {
            networks[file] = RDAPNetworks(Data(list.body))
        }
        guard let list = networks[file] else { return .unanswered }
        guard let url = list.url(for: address) else { return .unlisted }
        guard let reply = await get(url) else { return .unanswered }
        if reply.status == 404 { return .unlisted }
        return reply.status == 200 ? NetworkOwner(rdap: Data(reply.body)).map { .found($0) } ?? .unanswered : .unanswered
    }

    @MainActor private static func rdapServers() async -> RDAPServers? {
        if servers == nil, let list = await get(URL(string: "https://data.iana.org/rdap/dns.json")!), list.status == 200 {
            servers = RDAPServers(Data(list.body))
        }
        return servers
    }

    /// A zone can sit below the name that was registered, so a name the registry doesn't know is
    /// tried without its first label.
    static func registration(_ zone: String) async -> RegistrationReading {
        guard let list = await rdapServers() else { return .unanswered }
        var labels = zone.split(separator: ".")
        while labels.count >= 2 {
            guard let url = list.url(for: labels.joined(separator: ".")) else { return await whois(labels) }
            guard let reply = await get(url) else { return .unanswered }
            if reply.status == 200 { return Registration(rdap: Data(reply.body)).map { .found($0) } ?? .unanswered }
            guard reply.status == 404 else { return .unanswered }
            labels.removeFirst()
        }
        return .missing
    }

    /// The registry's, or where it has none its registrar's; nil when that didn't answer.
    static func contacts(_ registration: Registration) async -> [Contact]? {
        guard registration.contacts.isEmpty, let url = registration.registrarRecord else { return registration.contacts }
        guard let reply = await get(url), reply.status == 200 else { return nil }
        return Registration(rdap: Data(reply.body))?.contacts
    }

    /// By TLD. Which server a registry has rarely changes.
    @MainActor private static var whoisServers: [Substring: Whois.Server] = [:]

    /// The registry's whois server, where it has no RDAP. IANA is asked about the TLD alone, never the domain.
    @MainActor private static func whois(_ labels: [Substring]) async -> RegistrationReading {
        guard let tld = labels.last else { return .missing }
        if whoisServers[tld] == nil, let reply = await patientWhois(String(tld), at: Whois.root) {
            let server = Whois.server(reply)
            if server != .unanswered { whoisServers[tld] = server }
        }
        let server: String
        switch whoisServers[tld] {
        case .at(let host)?: server = host
        case Whois.Server.none?: return .notOffered
        case .unanswered?, nil: return .unanswered
        }
        var labels = labels
        while labels.count >= 2 {
            let name = labels.joined(separator: ".")
            guard let reply = await patientWhois(name, at: server) else { return .unanswered }
            let reading = Whois.read(reply, for: name)
            guard reading == .missing else { return reading }
            labels.removeFirst()
        }
        return .missing
    }

    private static func patientWhois(_ name: String, at server: String) async -> String? {
        if let reply = await whois(name, at: server) { return reply }
        return await whois(name, at: server)
    }

    /// One question over TCP; the server closes the connection after its answer (RFC 3912).
    static func whois(_ name: String, at server: String) async -> String? {
        guard let query = Whois.query(name, at: server), let port = NWEndpoint.Port(rawValue: Whois.port) else { return nil }
        let sent = LookupLog.send("whois \(server): \(String(decoding: query, as: UTF8.self))")
        let connection = NWConnection(host: NWEndpoint.Host(server), port: port, using: .tcp)
        let queue = DispatchQueue(label: "blinkengraphs.whois")
        defer { connection.cancel() }
        let reply: String? = await withCheckedContinuation { continuation in
            let once = Once<String?> { continuation.resume(returning: $0) }
            // Touched on the queue alone.
            nonisolated(unsafe) var received = Data()
            @Sendable func finish() { once.resume(received.isEmpty ? nil : String(decoding: received, as: UTF8.self)) }
            @Sendable func receive() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, ended, error in
                    if let data { received += data.prefix(Whois.mostBytes - received.count) }
                    if ended || error != nil || received.count >= Whois.mostBytes { finish() } else { receive() }
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data(query), completion: .contentProcessed { _ in })
                    receive()
                case .waiting(.posix(.ECONNREFUSED)), .waiting(.dns), .failed, .cancelled: finish()
                default: break
                }
            }
            connection.start(queue: queue)
            // For all of it, since a server may send a byte at a time.
            queue.asyncAfter(deadline: .now() + 8) { finish() }
        }
        sent?.reply(reply ?? "No answer")
        return reply
    }

    // MARK: Web certificate

    /// What a web server shows for itself, read even where a browser would refuse it. The handshake
    /// ends there, so no request is sent.
    static func certificate(_ host: String, port: UInt16) async -> CertificateReading {
        guard port > 0, let port = NWEndpoint.Port(rawValue: port) else { return .none }
        let start = ContinuousClock.now
        let queue = DispatchQueue(label: "blinkengraphs.certificate")
        let tls = NWProtocolTLS.Options()
        let sent = LookupLog.send("TLS certificate of \(host):\(port)")
        let reading: CertificateReading = await withCheckedContinuation { continuation in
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
            let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: NWParameters(tls: tls))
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
        sent?.reply(Outline.text(reading))
        return reading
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
        return Certificate(subject: summary(own) ?? host, issuer: chain.dropFirst().first.flatMap(summary),
                           names: Certificate.names(SecCertificateCopyData(own) as Data), starts: starts, expires: expires,
                           trusted: holds(nil), named: holds(host), now: Date())
    }

    // MARK: Web server

    /// What the server says of itself, its names in lower case; empty when it doesn't answer. A
    /// redirect isn't followed, since it may lead to another company's server.
    static func headers(_ host: String, port: UInt16) async -> [String: String] {
        guard let url = URL(string: "https://\(host):\(port)/") else { return [:] }
        return (try? await Web.get(url, head: true, within: .seconds(5)).reply.headers) ?? [:]
    }

    /// The front page, as a browser would find it: redirects are followed, unlike above. Its scripts
    /// don't run and nothing it refers to is loaded.
    static func page(_ host: String, port: UInt16) async -> PageReading {
        guard let url = URL(string: "https://\(host):\(port)/") else { return .unanswered }
        guard let page = try? await Web.get(url, redirects: 10, tries: tries) else { return .unanswered }
        let reply = page.reply
        guard reply.status == 200 else { return .refused(reply.status) }
        guard reply.headers["content-type"]?.lowercased().contains("html") == true else { return .notHTML }
        // Asked not to, some servers compress it all the same.
        let zipped = reply.headers["content-encoding"]?.lowercased().contains("gzip") == true
        // Past the limit the rest is dropped. Of some 150 front pages, a few had a mark past 512 KB.
        guard let html = zipped ? Web.unzip(Data(reply.body)).map(Array.init) : reply.body else { return .unanswered }
        let last = page.url.host() ?? host
        return .read(BuiltWith(html: html, headers: reply.headers, cookies: reply.cookies, host: last), host: last)
    }

    // MARK: Mail policy

    static func policy(_ url: String) async -> MTASTS.File {
        guard let url = URL(string: url) else { return .failed(.unreachable) }
        do {
            // RFC 8461 section 3.3 suggests this limit, and has senders follow no redirect.
            let reply = try await Web.get(url, limit: 65_536, tries: tries).reply
            guard reply.status == 200 else { return .failed(.status(reply.status)) }
            return reply.isCut ? .failed(.invalid) : .text(String(decoding: reply.body, as: UTF8.self))
        } catch {
            return .failed(error == .badCertificate ? .badCertificate : .unreachable)
        }
    }

    // MARK: Brand logo

    static let bimi = BIMI.Tools(fetch: file, revocationList: revocationList, unzip: Web.unzip, holds: holds, signed: signed)

    @Sendable private static func file(_ url: String) async -> BIMI.Tools.File {
        guard let url = URL(string: url) else { return .failed(.invalid) }
        do {
            let reply = try await Web.get(url, redirects: 5, tries: tries).reply
            guard reply.status == 200 else { return .failed(.status(reply.status)) }
            return reply.isCut ? .failed(.invalid) : .data(Data(reply.body))
        } catch {
            return .failed(error == .badCertificate ? .badCertificate : .unreachable)
        }
    }

    /// Issuers publish these over plain HTTP, since the list is signed.
    @Sendable private static func revocationList(_ address: String) async -> Data? {
        guard let url = URL(string: address), let reply = try? await Web.get(url, plain: true, within: .seconds(5)).reply,
              reply.status == 200, !reply.isCut else { return nil }
        return Data(reply.body)
    }

    @Sendable private static func holds(_ chain: [Data], on date: Date) -> Bool {
        let chain = chain.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        var trust: SecTrust?
        SecTrustCreateWithCertificates(chain as CFArray, SecPolicyCreateBasicX509(), &trust)
        guard let trust, !chain.isEmpty else { return false }
        // Only these roots: a certificate from a web server's issuer says nothing about a logo.
        SecTrustSetAnchorCertificates(trust, MarkCertificate.roots.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) } as CFArray)
        SecTrustSetVerifyDate(trust, date as CFDate)
        SecTrustSetNetworkFetchAllowed(trust, false)
        return SecTrustEvaluateWithError(trust, nil)
    }

    @Sendable private static func signed(_ issuer: Data, _ item: Signed) -> Bool {
        guard let certificate = SecCertificateCreateWithData(nil, issuer as CFData), let key = SecCertificateCopyKey(certificate) else { return false }
        let algorithm: SecKeyAlgorithm = switch item.algorithm {
        case .rsa256: .rsaSignatureMessagePKCS1v15SHA256
        case .rsa384: .rsaSignatureMessagePKCS1v15SHA384
        case .rsa512: .rsaSignatureMessagePKCS1v15SHA512
        case .ecdsa256: .ecdsaSignatureMessageX962SHA256
        case .ecdsa384: .ecdsaSignatureMessageX962SHA384
        case .ecdsa512: .ecdsaSignatureMessageX962SHA512
        }
        return SecKeyVerifySignature(key, algorithm, item.body as CFData, item.signature as CFData, nil)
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

    private static let session = URLSession(configuration: .ephemeral)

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
    private let sent: LookupLog.Sent?
    /// Both sides, for the debug report.
    private var said: [String] = []

    init(_ session: URLSession, host: String, port: Int) {
        sent = LookupLog.send("SMTP \(host):\(port)")
        task = session.streamTask(withHostName: host, port: port)
        task.resume()
    }

    func send(_ line: String) async throws {
        said.append("> \(line)")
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
                said.append(String(decoding: unread, as: UTF8.self))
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
        said.append("(TLS starts)")
        task.startSecureConnection()
    }

    func close() {
        if !unread.isEmpty { said.append(String(decoding: unread, as: UTF8.self)) }
        sent?.reply(said.isEmpty ? "Nothing said" : said.joined(separator: "\n"))
        task.cancel()
    }

    /// One read or write. The task can call its handler twice, which crashes the `async` forms of
    /// these methods (a 5.2.0 crash report), and its own timeout is backed by one here.
    private func step<T: Sendable>(_ start: (TimeInterval, @escaping @Sendable (Result<T, any Error>) -> Void) -> Void) async throws -> T {
        let left = (ends - .now) / .seconds(1)
        let result: Result<T, any Error> = left <= 0 ? .failure(URLError(.timedOut)) : await withCheckedContinuation { continuation in
            let once = Once<Result<T, any Error>> { continuation.resume(returning: $0) }
            start(left) { once.resume($0) }
            DispatchQueue.global().asyncAfter(deadline: .now() + left) { once.resume(.failure(URLError(.timedOut))) }
        }
        if case .failure(let error) = result { said.append("Failed: \(error.localizedDescription) (\((error as NSError).code))") }
        return try result.get()
    }
}
#endif
