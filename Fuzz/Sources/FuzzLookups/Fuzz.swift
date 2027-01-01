import Foundation
@testable import Lookups

/// libFuzzer calls this with each input. The first byte picks the reader and the rest is what a stranger sent it. A trap,
/// a memory error, more text than fits a screen, or an input past the limits in `scripts/fuzz.sh` is a finding.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzz(_ start: UnsafePointer<UInt8>, _ count: Int) -> CInt {
    guard count > 1 else { return 0 }
    let bytes = [UInt8](UnsafeBufferPointer(start: start + 1, count: count - 1))
    let readers = Reader.allCases
    readers[Int(start[0]) % readers.count].read(bytes)
    return 0
}

private enum Reader: CaseIterable {
    case dns, record, certificate, revocation, pem, logo, service, domain, address, registries, smtp, policy, records, page, web, whois

    func read(_ bytes: [UInt8]) {
        let data = Data(bytes)
        switch self {
        case .dns:
            // The two bytes a reply starts with are its id, so any is accepted.
            guard bytes.count > 2, let reply = DNSReply(bytes, id: UInt16(bytes[0]) << 8 | UInt16(bytes[1])) else { return }
            let records = reply.answers + reply.authority
            for r in records { expect(r.name.utf8.count, atMost: 765); expect(r.value.shown.unicodeScalars.count, atMost: 5000) }
            let forward = Forward("example.com", records)
            _ = WebHost(chain: forward.chain, headers: [:], owner: nil)
            _ = NameServerReading.outcome(reply, zone: "example.com", ms: 1)
            _ = Spread.difference("example.com", .txt, servers: reply, resolver: reply)
        case .record:
            guard let type = bytes.first else { return }
            _ = Record(name: "example.com", type: UInt16(type), ttl: 1, data: Array(bytes.dropFirst()))
        case .certificate:
            _ = MarkCertificate(data)
            _ = Hostname.all(under: "example.com", [.siteCertificate: Certificate.names(data)])
        case .revocation: _ = RevocationList(data)
        case .pem: _ = MarkCertificate.pem(String(decoding: bytes, as: UTF8.self)).compactMap(MarkCertificate.init)
        case .logo:
            // Linux's XMLParser traps on names that aren't UTF-8; Apple's is another one.
            guard String(validating: bytes, as: UTF8.self) != nil else { return }
            _ = BrandLogo(data)
        case .service:
            guard let first = bytes.first else { return }
            let port = ServicePort.common[Int(first) % ServicePort.common.count], reply = Array(bytes.dropFirst())
            _ = Service.wantsTLS(reply)
            let service = Service(port, reply: reply)
            for line in [service.name] + service.details { expect(line.unicodeScalars.count, atMost: 400) }
        case .domain: _ = Registration(rdap: data)
        case .address:
            _ = NetworkOwner(rdap: data)
            expect(InternetProvider.name(rdap: data)?.unicodeScalars.count ?? 0, atMost: 101)
        case .registries:
            _ = RDAPServers(data)?.url(for: "www.example.com")
            let networks = RDAPNetworks(data)
            for a in ["192.0.2.1", "2001:db8::1"] { _ = networks?.url(for: a) }
            _ = RDAPNumbers(data)?.url(for: "64500")
        case .smtp: _ = SMTPReply(String(decoding: bytes, as: UTF8.self))?.offersSTARTTLS
        case .policy: _ = MTASTS(String(decoding: bytes, as: UTF8.self), mail: ["mx.example.com"])
        case .page:
            // The first line is a header, a cookie's name and the host at once.
            let line = bytes.prefix { $0 != 10 }, text = String(decoding: line, as: UTF8.self)
            let colon = text.firstIndex(of: ":") ?? text.endIndex
            let built = BuiltWith(html: bytes.dropFirst(line.count), headers: [text[..<colon].lowercased(): String(text[colon...].dropFirst())],
                                  cookies: [text], host: text)
            expect(built.tools.count, atMost: 1500)
            for t in built.tools { expect((t.name + (t.version ?? "")).unicodeScalars.count, atMost: 400) }
        case .web:
            // In pieces of a size the input picks, as a network would.
            guard let size = bytes.first.map({ Int($0) + 1 }) else { return }
            var reply = WebReply(limit: 1000), rest = bytes.dropFirst()
            while !reply.isComplete, !rest.isEmpty, (try? reply.append(rest.prefix(size))) != nil { rest = rest.dropFirst(size) }
            try? reply.close()
            expect(reply.body.count, atMost: 1000)
            expect(reply.headers.values.reduce(0) { $0 + $1.utf8.count }, atMost: 4 * 65536)
        case .whois:
            let text = String(decoding: bytes, as: UTF8.self)
            _ = Whois.server(text)
            guard case .found(let r) = Whois.read(text, for: "example.com") else { return }
            expect(r.nameServers.count, atMost: mostServers)
            for line in r.status + [r.registrar ?? ""] { expect(line.unicodeScalars.count, atMost: 101) }
        case .records: finish { await records(bytes) }
        }
    }

    /// Every TXT reader, with the input's lines as the records. Which one answers a question goes by its name.
    private func records(_ bytes: [UInt8]) async {
        let lines = String(decoding: bytes, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let ask: Ask = { name, type in
            let text = lines[name.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % lines.count]
            return .records([Record(name: name, type: type, ttl: 1, value: type == .txt || type == .spf ? .text(text) : .host(text))])
        }
        _ = await SPF.read("example.com", ask: ask)
        let senders = await SPFSenders.read("example.com", record: lines[0], ask: ask)
        expect(senders.sources.count, atMost: SPFSenders.nameLimit + 2)
        for source in senders.sources { expect(source.lines.count, atMost: 5002) }
        expect(VerifiedServices.read(lines).count, atMost: VerifiedServices.known.count)
        let dmarc = await DMARC.read("mail.example.com", ask: ask)
        _ = BIMI.gap(dmarc)
        _ = await DKIMKey.find("example.com", selectors: ["a", "b"], nonsense: "c", ask: ask)
        _ = await TLSReports.read("example.com", ask: ask)
        _ = await MTASTS.read("example.com", mail: [], ask: ask) { _ in .text(lines[0]) }
        let file = BIMI.Tools.File.data(Data(bytes))
        _ = await BIMI.read("example.com", dmarc: dmarc, now: Date(timeIntervalSince1970: 0), ask: ask, tools: BIMI.Tools(
            fetch: { _ in file }, revocationList: { _ in Data(bytes) }, unzip: { $0 }, holds: { _, _ in true }, signed: { _, _ in true }))
    }
}

/// What is shown has a size, so a stranger can't fill the screen.
private func expect(_ size: Int, atMost limit: Int) {
    precondition(size <= limit, "\(size) is over \(limit)")
}

private func finish(_ work: @escaping @Sendable () async -> Void) {
    let done = DispatchSemaphore(value: 0)
    Task { await work(); done.signal() }
    done.wait()
}
