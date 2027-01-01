/// A service a domain says it runs, and where (RFC 2782; spec rules/hostnames.md).
public struct ServiceRecord: Equatable, Sendable {
    public struct Server: Equatable, Sendable {
        public let host: String
        public let port: UInt16
        public init(host: String, port: UInt16) { self.host = host; self.port = port }
    }

    /// What people call it.
    public let title: String
    /// As it stands before the domain, such as `_imaps._tcp`.
    public let name: String
    /// Best first. Empty where the domain says that it doesn't offer it.
    public let servers: [Server]

    public init(title: String, name: String, servers: [Server]) { self.title = title; self.name = name; self.servers = servers }

    public struct Reading: Equatable, Sendable {
        public let services: [ServiceRecord]
        /// How many of the questions got no answer.
        public let unanswered: Int
        public init(services: [ServiceRecord], unanswered: Int) { self.services = services; self.unanswered = unanswered }
    }

    /// The spec's lookups/service-records.json. DNS can't list what a domain has, so these are asked for.
    public static let common: [(name: String, title: String)] = [
        ("_sipfederationtls._tcp", "Teams or Skype for Business with other companies"),
        ("_sip._tls", "Skype for Business sign-in"),
        ("_autodiscover._tcp", "Outlook setup"),
        ("_submissions._tcp", "Sending mail from apps, TLS"),
        ("_submission._tcp", "Sending mail from apps"),
        ("_imaps._tcp", "Mail apps, IMAP over TLS"),
        ("_imap._tcp", "Mail apps, IMAP"),
        ("_pop3s._tcp", "Mail apps, POP3 over TLS"),
        ("_jmap._tcp", "Mail apps, JMAP"),
        ("_caldavs._tcp", "Calendars"),
        ("_carddavs._tcp", "Contacts"),
        ("_ldap._tcp.dc._msdcs", "Active Directory domain controllers"),
        ("_gc._tcp", "Active Directory global catalog"),
        ("_ldap._tcp", "Directory, LDAP"),
        ("_kerberos._tcp", "Sign-in, Kerberos"),
        ("_vlmcs._tcp", "Windows activation, KMS"),
        ("_sips._tcp", "Calls, SIP over TLS"),
        ("_sip._tcp", "Calls, SIP over TCP"),
        ("_sip._udp", "Calls, SIP over UDP"),
        ("_h323cs._tcp", "Video calls, H.323"),
        ("_collab-edge._tls", "Cisco Jabber and Webex from outside"),
        ("_stun._udp", "Call setup, STUN"),
        ("_turn._udp", "Call relay, TURN"),
        ("_xmpp-client._tcp", "Chat apps, XMPP"),
        ("_xmpp-server._tcp", "Chat between servers, XMPP"),
        ("_matrix-fed._tcp", "Matrix chat between servers"),
        ("_matrix._tcp", "Matrix chat between servers, older"),
        ("_minecraft._tcp", "Minecraft server"),
    ]

    /// `nonsense`: a random label.
    public static func read(_ zone: String, nonsense: String, ask: @escaping Ask) async -> Reading {
        let names = common.map(\.name) + ["_\(nonsense)._tcp"]
        var answers = await withTaskGroup(of: (Int, DNSAnswer).self) { group in
            for (i, name) in names.enumerated() { group.addTask { (i, await ask("\(name).\(zone)", .srv)) } }
            return await group.reduce(into: [DNSAnswer](repeating: .failed, count: names.count)) { $0[$1.0] = $1.1 }
        }
        // A domain that answers a made-up service answers them all.
        let madeUp = servers(answers.removeLast())
        let services = zip(common, answers).compactMap { service, answer -> ServiceRecord? in
            guard let found = servers(answer), found != madeUp else { return nil }
            return ServiceRecord(title: service.title, name: service.name, servers: found)
        }
        return Reading(services: services, unanswered: answers.count { $0 == .failed })
    }

    /// Nil without a record.
    private static func servers(_ answer: DNSAnswer) -> [Server]? {
        let all = answer.records.compactMap { r -> (UInt16, Server)? in
            if case .service(let priority, let port, let host) = r.value { (priority, Server(host: host, port: port)) } else { nil }
        }
        guard !all.isEmpty else { return nil }
        return Array(all.filter { !$0.1.host.isEmpty }.sorted { ($0.0, $0.1.host, $0.1.port) < ($1.0, $1.1.host, $1.1.port) }.map(\.1).prefix(mostServers))
    }
}
