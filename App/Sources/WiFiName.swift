#if os(iOS)
import CoreLocation
import Lookups
import NetworkExtension
import Observation

/// The Wi-Fi network's name (ADR 0040). iOS gives it only to an app with the Access Wi-Fi
/// Information entitlement and the person's precise location: https://developer.apple.com/forums/thread/679038
/// The app asks when the person taps for the name, and never reads the location itself.
@MainActor @Observable
final class WiFiName: NSObject, CLLocationManagerDelegate {
    static let shared = WiFiName()

    private(set) var name: String?
    /// Not asked yet, so the app can offer to.
    private(set) var canAsk = false
    @ObservationIgnored private let manager = CLLocationManager()

    override private init() {
        super.init()
        // Calls the delegate at once with the state it is in.
        manager.delegate = self
    }

    func ask() { manager.requestWhenInUseAuthorization() }

    /// After a network change, or a change of permission.
    func refresh() {
        canAsk = manager.authorizationStatus == .notDetermined
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus),
              manager.accuracyAuthorization == .fullAccuracy else { return name = nil }
        Task { name = await NEHotspotNetwork.fetchCurrent().flatMap { Self.shown($0.ssid) } }
    }

    /// A network's name is up to 32 bytes of anything, written by whoever set it up; nil when none of it prints.
    nonisolated static func shown(_ ssid: String) -> String? {
        let name = ssid.tidy
        return name.isEmpty ? nil : name
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refresh() }
    }
}
#endif
