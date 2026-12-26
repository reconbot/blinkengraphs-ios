import AVFoundation
import BlinkengraphsCore
import Foundation
import UIKit

/// Device tests: a log of what the app meets in real use, copied as one report to paste back
/// into a bug report or a project (spec rules/device-tests.md). Start and copy are one tap each; the log needs no
/// other action. It holds no addresses or names besides Link kinds and the SIM names the user set.
@MainActor
final class FieldTest {
    static let shared = FieldTest()
    static let activeKey = "fieldTest"
    /// How long after each start of measuring every Diagnostics result is logged: the settle curve.
    static let resumeWindow: Double = 15

    private(set) var active = UserDefaults.standard.bool(forKey: activeKey)
    private var lastVerdict = ""
    private var lastPath = ""
    private var resumeAt: Date?
    private var logged: [Probe: Double] = [:]
    private var observers: [NSObjectProtocol] = []

    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("device-tests.log")
    }

    /// The instructions the start sheet shows, and the report repeats.
    static let instructions = """
        1. Use your phone as usual for a day or more. Open the app on Wi-Fi and on cellular, leave it, and come back after a minute, ten minutes and an hour.
        2. Ask Siri "Check the network with blinkengraphs" with the app open and with it closed. Note whether Siri answered or gave up.
        3. Open Settings, tap Copy device test report under Debug, and paste it back with what you noticed.
        While device tests run, measuring resumes with no settle time after each launch, so the first seconds can show a fault that isn't there. That is what the test measures.
        """

    private init() {
        if active { observe() }
    }

    func start() {
        guard !active else { return }
        try? FileManager.default.removeItem(at: Self.file)
        active = true
        UserDefaults.standard.set(true, forKey: Self.activeKey)
        log("start", "device tests started")
        observe()
        snapshotEnvironment()
    }

    func stop() {
        log("stop", "device tests stopped")
        active = false
        UserDefaults.standard.set(false, forKey: Self.activeKey)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    // MARK: Events

    func phase(_ name: String) { log("phase", name) }

    func measuring(started: Bool, settle: Double) {
        if started {
            resumeAt = Date()
            logged = [:]
            log("measure", "start, settle \(settle) s")
        } else {
            resumeAt = nil
            log("measure", "stop")
        }
    }

    func path(_ p: PathState) {
        let s = p.satisfied ? "\(p.link.displayName) up, IPv4 \(p.ipv4 ? "yes" : "no"), IPv6 \(p.ipv6 ? "yes" : "no")\(p.vpn ? ", VPN" : "")"
            : "down"
        guard s != lastPath else { return }
        lastPath = s
        log("path", s)
    }

    /// Once a second while measuring: Verdict changes, and every Diagnostics result in the
    /// first seconds after a start.
    func tick(_ d: Dashboard) {
        guard active else { return }
        let v = d.diagnosticsOff ? "off" : d.findings.map { "\($0.severity.rawValue) \($0.headline)" }.joined(separator: " | ")
        if v != lastVerdict {
            lastVerdict = v
            log("verdict", v.isEmpty ? "none" : v)
        }
        guard let resumeAt else { return }
        let since = Date().timeIntervalSince(resumeAt)
        guard since <= Self.resumeWindow + 2 else { return }
        for entry in d.layout.entries {
            let new = (d.window[entry.probe] ?? []).filter { $0.at > (logged[entry.probe] ?? resumeAt.timeIntervalSince1970 - 1) }
            for r in new {
                logged[entry.probe] = r.at
                let t = r.at - resumeAt.timeIntervalSince1970
                guard t <= Self.resumeWindow else { continue }
                log("settle", "+\(Int(t.rounded())) s \(entry.name) \(entry.kind) \(r.rttMs.map { "\(Int($0.rounded())) ms" } ?? "lost")")
            }
        }
    }


    func siri(seconds: Double, measuringBefore: Bool, phase: String, said: String) {
        log("siri", String(format: "%.1f s, app was %@, %@: %@", seconds, measuringBefore ? "measuring" : "not measuring", phase, said))
    }

    // MARK: Report

    func report() -> String {
        let info = Bundle.main.infoDictionary
        let lines = (try? String(contentsOf: Self.file, encoding: .utf8)) ?? ""
        let header = [
            "blinkengraphs device test report",
            "app \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?")), spec \(SpecResources.specVersion)",
            "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion), \(Self.model)",
            Self.settings,
            "changed while recording: Settle Time \(Monitor.shared.settle) s (normally \(Monitor.normalSettle) s), applied at launch",
            "generated \(ISO8601DateFormatter().string(from: .now)), recording \(active ? "on" : "off")",
            "",
        ]
        return header.joined(separator: "\n") + "\n" + lines
    }

    // MARK: Private

    /// How the checks are set, without the target's name: the report holds no addresses.
    private static var settings: String {
        #if os(iOS)
        let o = TargetStore.shared.options
        return "settings: \(o.via), every \(o.intervalMs) ms, \(o.ipVersion.rawValue), target \(TargetStore.shared.target == .cloudflare ? "Cloudflare" : "other")"
        #else
        return "settings: default"
        #endif
    }

    private static var model: String {
        var u = utsname()
        uname(&u)
        return withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private func snapshotEnvironment() {
        audioRoute()
        log("system", UIApplication.shared.isProtectedDataAvailable ? "data available" : "data locked")
    }

    /// CarPlay shows up as a car audio route, the one sign of it an app without a CarPlay
    /// entitlement can read.
    private func audioRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let car = outputs.contains { $0.portType == .carAudio }
        log("audio", "\(outputs.map(\.portType.rawValue).joined(separator: ", ").nonEmpty ?? "no output")\(car ? " (CarPlay or car audio)" : "")")
    }

    private func observe() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let events: [(Notification.Name, String)] = [
            (UIApplication.protectedDataWillBecomeUnavailableNotification, "protected data locking"),
            (UIApplication.protectedDataDidBecomeAvailableNotification, "protected data available"),
            (UIApplication.didReceiveMemoryWarningNotification, "memory warning"),
            (ProcessInfo.thermalStateDidChangeNotification, "thermal state changed"),
        ]
        for (name, text) in events {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { FieldTest.shared.log("system", text) }
            })
        }
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { FieldTest.shared.audioRoute() }
        })
    }

    private func log(_ kind: String, _ text: String) {
        guard active else { return }
        let stamp = Self.stamp.string(from: .now)
        let line = "\(stamp) \(kind): \(text)\n"
        let url = Self.file
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(line.utf8).write(to: url)
        }
        trim()
    }

    /// Keeps the log to about a week of ordinary use.
    private func trim() {
        guard let size = try? FileManager.default.attributesOfItem(atPath: Self.file.path)[.size] as? Int, size > 2_000_000,
              let text = try? String(contentsOf: Self.file, encoding: .utf8) else { return }
        try? String(text.suffix(1_000_000)).write(to: Self.file, atomically: true, encoding: .utf8)
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS ZZZZZ"
        return f
    }()
}
