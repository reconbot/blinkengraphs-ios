/// Reads a name's TXT records whole. A resolver on the way may cut a long set to fit one datagram
/// without marking it cut, and the system then hands over the part as if it were everything
/// (ADR 0038). The zone's own name servers, asked over TCP, send all of it.
public struct WholeTexts: Sendable {
    /// One name server's reply to a TXT question; nil when it doesn't answer.
    public typealias Direct = @Sendable (_ server: String, _ name: String) async -> DNSReply?

    static let serversTried = 2

    private let ask: Ask
    private let direct: Direct

    public init(ask: @escaping Ask, direct: @escaping Direct) { self.ask = ask; self.direct = direct }

    /// Everything but a TXT question goes to the system's resolver alone.
    public func answer(_ name: String, _ type: RecordType) async -> DNSAnswer {
        guard type == .txt, !Self.holdsOneRecord(name) else { return await ask(name, type) }
        async let system = ask(name, .txt)
        async let whole = authoritative(name)
        return Self.choose(system: await system, whole: await whole)
    }

    /// These names hold one record each, and most DKIM names tried are guesses.
    static func holdsOneRecord(_ name: String) -> Bool {
        ["_dmarc.", "_mta-sts.", "_smtp._tls."].contains(where: name.hasPrefix) || name.contains("._domainkey.")
    }

    /// The resolver's answer stands where it holds something the name servers don't: a network can
    /// answer for a domain differently inside.
    static func choose(system: DNSAnswer, whole: [Record]?) -> DNSAnswer {
        guard let whole, !whole.isEmpty else { return system }
        return Set(system.texts).isSubset(of: DNSAnswer.records(whole).texts) ? .records(whole) : system
    }

    private func authoritative(_ name: String) async -> [Record]? {
        for server in await servers(for: name).prefix(Self.serversTried) {
            guard let reply = await direct(server, name), reply.authoritative, reply.code == 0, !reply.truncated else { continue }
            return reply.answers.filter { $0.type == .txt }
        }
        return nil
    }

    /// Of the closest zone above the name, or the name's own.
    private func servers(for name: String) async -> [String] {
        let labels = hostName(name).split(separator: ".")
        for i in labels.indices.dropLast() {
            let zone = labels[i...].joined(separator: ".")
            let found = await ask(zone, .ns).records.compactMap { r -> String? in
                if r.name == zone, case .host(let host) = r.value, r.type == .ns { host } else { nil }
            }
            if !found.isEmpty { return found.sorted() }
        }
        return []
    }
}
