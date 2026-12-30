import Foundation
#if os(iOS)
import MetricKit

/// MetricKit's diagnostic reports (hangs, crashes), saved as JSON in Documents/diagnostics so the
/// debug report can carry them. iOS 15+ delivers diagnostics as soon as they're available
/// (https://developer.apple.com/documentation/metrickit/mxmetricmanager). Whether it does for a
/// sideloaded build isn't documented.
final class CrashReports: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = CrashReports()

    static var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("diagnostics", isDirectory: true)
    }

    /// Saved reports, newest first.
    static var saved: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// The running build's version, as MetricKit writes it in each report's `appVersion`.
    static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String

    /// The version and build number, as the report's header has them.
    static let build = "\(appVersion ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))"

    func start() {
        Self.pruneOtherVersions()
        // The log of Device tests, which versions before 5.3 kept.
        try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: "device-tests.log"))
        MXMetricManager.shared.add(self)
        // Reports delivered before this launch subscribed.
        save(MXMetricManager.shared.pastDiagnosticPayloads)
    }

    /// Reports from an older build describe code that has since changed, so an update drops them.
    private static func pruneOtherVersions() {
        for url in saved where version(of: url) != appVersion {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func version(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return version(ofJSON: data)
    }

    /// The first `appVersion` in a payload's diagnostics' metadata.
    private static func version(ofJSON data: Data) -> String? {
        guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for (key, value) in payload where key.hasSuffix("Diagnostics") {
            for diagnostic in value as? [[String: Any]] ?? [] {
                if let meta = diagnostic["diagnosticMetaData"] as? [String: Any], let v = meta["appVersion"] as? String {
                    return v
                }
            }
        }
        return nil
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) { save(payloads) }

    private func save(_ payloads: [MXDiagnosticPayload]) {
        guard !payloads.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter()
        for payload in payloads {
            let kinds = [payload.hangDiagnostics.map { _ in "hang" }, payload.crashDiagnostics.map { _ in "crash" },
                         payload.cpuExceptionDiagnostics.map { _ in "cpu" }, payload.diskWriteExceptionDiagnostics.map { _ in "disk" }]
                .compactMap { $0 }.joined(separator: "-")
            let name = "\(stamp.string(from: payload.timeStampEnd))-\(kinds.isEmpty ? "other" : kinds).json"
            let url = Self.directory.appendingPathComponent(name.replacingOccurrences(of: ":", with: ""))
            // The same payload comes back from pastDiagnosticPayloads on later launches.
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            let json = payload.jsonRepresentation()
            // pastDiagnosticPayloads keeps returning an older build's reports after an update.
            guard Self.version(ofJSON: json) == Self.appVersion else { continue }
            try? json.write(to: url)
        }
        // The report they are shared in stays a size that can be sent.
        for url in Self.saved.dropFirst(5) { try? FileManager.default.removeItem(at: url) }
    }
}
#else
/// tvOS has no MetricKit: nothing is collected, and the Report menu offers none.
final class CrashReports: Sendable {
    static let shared = CrashReports()
    static var saved: [URL] { [] }
    func start() {}
}
#endif
