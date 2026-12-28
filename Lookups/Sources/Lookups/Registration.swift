import Foundation

/// Where a domain is registered, until when, and by whom as far as that is public.
public struct Registration: Equatable, Sendable {
    public var registrar: String?
    public var registered: Date?
    public var expires: Date?
    public var nameServers: [String] = []
    /// In RDAP's words, such as `client transfer prohibited`.
    public var status: [String] = []
    /// Told by whois, not RDAP.
    public var isWhois = false
    /// Empty when none is public here; the registrar may have them.
    public var contacts: [Contact] = []
    /// The registrar's own record. The registries of .com and .net leave the contacts to it.
    public var registrarRecord: URL?

    /// An RDAP domain object (RFC 9083).
    public init?(rdap data: Data) {
        guard let json = try? JSONDecoder().decode(RDAP.self, from: data), json.objectClassName == "domain" else { return nil }
        registrar = json.entities?.first { $0.roles?.contains("registrar") == true }?.name?.tidy
        func date(_ action: String) -> Date? { json.events?.first { $0.eventAction == action }.flatMap { Self.date($0.eventDate) } }
        registered = date("registration")
        expires = date("expiration")
        nameServers = (json.nameservers ?? []).compactMap(\.ldhName).map(hostName).sorted().prefix(mostServers).map { $0.printable(255) }
        status = (json.status ?? []).prefix(20).map(\.tidy)
        contacts = Contact.read(rdap: data)
        registrarRecord = json.links?.first { $0.rel == "related" && $0.type == "application/rdap+json" && $0.href?.lowercased().hasPrefix("https://") == true }?
            .href.flatMap { URL(string: $0) }
    }

    public init(registrar: String? = nil, registered: Date? = nil, expires: Date? = nil, nameServers: [String] = [], status: [String] = [], isWhois: Bool = false, contacts: [Contact] = []) {
        self.registrar = registrar; self.registered = registered; self.expires = expires
        self.nameServers = nameServers; self.status = status; self.isWhois = isWhois; self.contacts = contacts
    }

    static func date(_ text: String) -> Date? {
        // Only the day is shown, and registries differ in what follows it.
        let day = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard day.count == 3, day[0] > 1900, (1...12).contains(day[1]), (1...31).contains(day[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: day[0], month: day[1], day: day[2]))
    }
}

/// IANA's list of each TLD's RDAP server (RFC 9224).
public struct RDAPServers: Sendable {
    private let servers: [String: URL]

    public init?(_ data: Data) {
        guard let services = Self.services(data) else { return nil }
        var servers: [String: URL] = [:]
        for (names, url) in services { for tld in names { servers[tld.lowercased()] = url } }
        self.servers = servers
    }

    /// What each service covers, and its address (RFC 9224 section 3).
    static func services(_ data: Data) -> [(names: [String], url: URL)]? {
        struct File: Decodable { let services: [[[String]]] }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return file.services.compactMap { service in
            // iOS refuses plain HTTP.
            guard service.count == 2, let url = service[1].first(where: { $0.hasPrefix("https://") }).flatMap({ URL(string: $0) }) else { return nil }
            return (service[0], url)
        }
    }

    /// Nil where the registry has none listed, as .edu, .io and .de don't: those are asked by `Whois`.
    public func url(for domain: String) -> URL? {
        let domain = hostName(domain)
        // The longest suffix wins (RFC 9224 section 4).
        let labels = domain.split(separator: ".")
        for i in labels.indices.dropFirst() {
            if let base = servers[labels[i...].joined(separator: ".")] {
                return base.appendingPathComponent("domain").appendingPathComponent(domain)
            }
        }
        return nil
    }
}

struct RDAP: Decodable {
    struct Event: Decodable { let eventAction: String; let eventDate: String }
    struct Server: Decodable { let ldhName: String? }
    struct Link: Decodable { let rel: String?; let type: String?; let href: String? }
    struct Entity: Decodable {
        let roles: [String]?
        let name: String?
        /// `org`, `individual` or `group` (RFC 6350 section 6.1.4).
        let kind: String?

        enum Keys: String, CodingKey { case roles, vcardArray }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            roles = try? c.decode([String].self, forKey: .roles)
            // jCard (RFC 7095): ["vcard", [["fn", {}, "text", "Name"], …]]
            var found: [String: String] = [:]
            if var card = try? c.nestedUnkeyedContainer(forKey: .vcardArray), (try? card.decode(String.self)) != nil,
               var properties = try? card.nestedUnkeyedContainer() {
                while !properties.isAtEnd, var p = try? properties.nestedUnkeyedContainer() {
                    guard let property = try? p.decode(String.self), property == "fn" || property == "kind",
                          (try? p.nestedContainer(keyedBy: Keys.self)) != nil, (try? p.decode(String.self)) != nil,
                          let value = try? p.decode(String.self), !value.isEmpty, found[property] == nil else { continue }
                    found[property] = value
                }
            }
            name = found["fn"]
            kind = found["kind"]
        }
    }
    let objectClassName: String
    let status: [String]?
    let events: [Event]?
    let entities: [Entity]?
    let nameservers: [Server]?
    let links: [Link]?
    // An address block's own (section 5.4).
    let name: String?
    let country: String?
    let startAddress: String?
    let endAddress: String?
}
