import BlinkengraphsCore
import BlinkengraphsNet
import Foundation

enum SpecResources {
    static let defaults: Defaults = load("defaults") { shared in
        try Defaults.decode(shared, override: data("defaults.override"))
    }
    /// The blinkengraphs Theme: the spec's tokens and its light file (spec tokens/README.md).
    static let theme: Theme = {
        guard let theme = try? Theme.blinkengraphs(tokens: data("blinkengraphs.tokens"), light: data("blinkengraphs.light.tokens"))
        else { fatalError("blinkengraphs.tokens.json invalid") }
        return theme
    }()
    /// The files of the spec's `tokens/themes/`, bundled as the folder `themes`.
    static let shippedThemes: [Data] = (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "themes") ?? [])
        .compactMap { try? Data(contentsOf: $0) }
    /// The pinned spec's release, from release-please's manifest.
    /// Soft-fails to "unknown": Xcode may skip dot-files when copying resources.
    static let specVersion: String = Bundle.main.url(forResource: ".release-please-manifest", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }?["."] ?? "unknown"

    /// The Probes iOS can run (ADR 0014): no local Probes, a `via` that is one of
    /// `Platform.adapters`, a Hop Trace by ICMP only, and DNS record types this app knows the number of.
    static func supports(_ probe: Probe) -> Bool {
        !probe.scheme.isLocal && takesVia(probe) && probe.traceTCPPort == nil
            && (probe.scheme != .dns || DNSRecord.code(probe.recordType) != nil)
    }

    /// Whether the engine can send `probe` where its `via` says. A Public Address is looked up on
    /// the default route only.
    static func takesVia(_ probe: Probe) -> Bool {
        guard let via = probe.via else { return true }
        return probe.scheme != .public && Platform.adapters.contains { $0.rawValue == via }
    }

    private static func load<T>(_ name: String, _ decode: (Data) throws -> T) -> T {
        guard let value = try? decode(data(name)) else { fatalError("\(name).json missing or invalid") }
        return value
    }

    private static func data(_ name: String) -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url)
        else { fatalError("\(name).json missing from the bundle; run `git submodule update --init`") }
        return data
    }
}

/// The user's Diagnostics and Probe Groups, stored as JSON; empty means the spec's defaults.
enum ProbeConfigSetting {
    static let key = "probeConfig"

    /// Made whole against the defaults (spec rules/probe-group.md): one Diagnostics member per
    /// role, each group listing a URL once. iOS Diagnostics follows the default route (ADR 0014).
    static func decode(_ json: String) -> ProbeConfig {
        let defaults = SpecResources.defaults
        guard !json.isEmpty, var config = try? JSONDecoder().decode(ProbeConfig.self, from: Data(json.utf8))
        else { return defaults.probeConfig }
        config.diagnostics = config.diagnostics.normalized(defaults: defaults.diagnostics)
        config.diagnostics.via = defaults.diagnostics.via
        config.groups = config.groups.isEmpty ? defaults.probeGroups : config.groups.map(\.normalized)
        return config
    }

    /// Where Sign in sends the browser: the Captive-portal member's URL, even with the member
    /// off, which a portal intercepts with its sign-in page (spec rules/verdict.md, Captive
    /// Portal). Nil unless it is plain web.
    static func signInURL(_ json: String) -> URL? {
        guard let probe = decode(json).diagnostics.member(.captivePortal)?.entry.url,
              probe.scheme == .http || probe.scheme == .https else { return nil }
        return URL(string: probe.url)
    }

    static func encode(_ config: ProbeConfig) -> String {
        config == SpecResources.defaults.probeConfig ? ""
            : (try? JSONEncoder().encode(config)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
