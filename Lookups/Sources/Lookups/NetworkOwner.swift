import Foundation

/// Who an address was handed to, from the regional registry that did (RFC 9083 section 5.4).
public struct NetworkOwner: Equatable, Sendable {
    /// The organization; nil where the registry names none.
    public let organization: String?
    /// The network's own short name, such as `CLOUDFLARENET`.
    public let network: String?
    /// Two letters.
    public let country: String?
    public let first: String
    public let last: String

    /// What to call it.
    public var name: String { organization ?? network ?? "\(first) to \(last)" }

    public init?(rdap data: Data) {
        guard let json = try? JSONDecoder().decode(RDAP.self, from: data), json.objectClassName == "ip network",
              let first = json.startAddress, let last = json.endAddress else { return nil }
        self.first = first.tidy; self.last = last.tidy
        network = json.name?.tidy
        country = json.country?.tidy
        let owners = json.entities?.filter { $0.roles?.contains("registrant") == true && $0.name != nil } ?? []
        // RIPE lists the record's maintainer as a registrant too. A person isn't named.
        organization = owners.first { $0.kind == "org" }?.name?.tidy
    }
}

public enum OwnerReading: Equatable, Sendable {
    case found(NetworkOwner)
    /// Not an address that a registry hands out, as on a private network.
    case unlisted
    case unanswered
}

/// IANA's list of the registry for each block of addresses (RFC 9224 section 5), for one IP version.
public struct RDAPNetworks: Sendable {
    private let blocks: [(bytes: [UInt8], length: Int, url: URL)]

    public init?(_ data: Data) {
        guard let services = RDAPServers.services(data) else { return nil }
        blocks = services.flatMap { names, url in
            names.compactMap { name in
                let parts = name.split(separator: "/")
                guard parts.count == 2, let bytes = addressBytes(String(parts[0])), let length = Int(parts[1]), (0...bytes.count * 8).contains(length) else { return nil }
                return (bytes, length, url)
            }
        }
    }

    public func url(for address: String) -> URL? {
        guard let bytes = addressBytes(address) else { return nil }
        // The longest prefix wins.
        return blocks.filter { $0.bytes.count == bytes.count && Self.matches($0.bytes, bytes, $0.length) }.max { $0.length < $1.length }?
            .url.appendingPathComponent("ip").appendingPathComponent(address)
    }

    private static func matches(_ a: [UInt8], _ b: [UInt8], _ length: Int) -> Bool {
        let whole = length / 8, rest = length % 8
        guard a.prefix(whole) == b.prefix(whole) else { return false }
        return rest == 0 || (a[whole] ^ b[whole]) >> (8 - rest) == 0
    }
}

/// Four bytes or sixteen; nil for anything but an address.
func addressBytes(_ text: String) -> [UInt8]? {
    var four = in_addr(), six = in6_addr()
    if inet_pton(AF_INET, text, &four) == 1 { return withUnsafeBytes(of: &four) { Array($0) } }
    if inet_pton(AF_INET6, text, &six) == 1 { return withUnsafeBytes(of: &six) { Array($0) } }
    return nil
}
