import BlinkengraphsCore
import Foundation
import Lookups
import Observation

/// The internet provider's name (ADR 0043). Cloudflare's answer to the Public Address lookup gives
/// the AS number; the app knows the common ones, and asks the number's registry about any other.
@MainActor @Observable
final class ProviderName {
    static let shared = ProviderName()

    /// From a registry, by AS number.
    private var registered: [String: String] = [:]
    /// When each number was last asked about.
    @ObservationIgnored private var asked: [String: ContinuousClock.Instant] = [:]
    /// Each connection's last known number: the provider's name matters most when it is down and
    /// nothing can be looked up.
    @ObservationIgnored private var numbers: [Link: String] = [:]

    func name(on link: Link, _ readings: [IPFamily: PublicAddressReading]) -> String? {
        // IPv4's first: IPv6 can come through a tunnel broker.
        if let asn = readings[.ipv4]?.asn ?? readings[.ipv6]?.asn { numbers[link] = asn }
        guard let asn = numbers[link] else { return nil }
        if let known = InternetProvider.known(asn) ?? registered[asn] { return known }
        if asked[asn].map({ .now - $0 > .seconds(300) }) ?? true {
            asked[asn] = .now
            Task { if let name = await Self.lookUp(asn) { registered[asn] = name } }
        }
        return nil
    }

    private static func lookUp(_ asn: String) async -> String? {
        guard let list = await get(URL(string: "https://data.iana.org/rdap/asn.json")!).flatMap(RDAPNumbers.init),
              let url = list.url(for: asn) else { return nil }
        return await get(url).flatMap(InternetProvider.name)
    }

    /// Ephemeral: no cookies or cache, so a lookup leaves nothing behind.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration)
    }()

    private static func get(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
