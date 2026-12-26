import BlinkengraphsCore
import BlinkengraphsNet
import Foundation
import Observation
import Target
import UIKit

/// Watches the path and runs the kit's ProbeEngine while the app is open. Scheduling and sockets
/// live in the kit (ADR 0022); what the results mean lives in its core (ADR 0009).
@MainActor @Observable
final class Monitor {
    /// One per process: the screen and the Siri action (`NetworkCheck`) read the same measurements.
    #if os(iOS)
    static let shared = Monitor(defaults: SpecResources.defaults, config: TargetStore.shared.plan.config)
    #else
    static let shared = Monitor(defaults: SpecResources.defaults,
                                config: ProbeConfigSetting.decode(UserDefaults.standard.string(forKey: ProbeConfigSetting.key) ?? ""))
    #endif

    private(set) var path = PathState()
    private(set) var layout: ProbeLayout

    var dashboard: Dashboard {
        let snapshot = engine.snapshot
        var dashboard = Dashboard(findings: snapshot.findings, state: snapshot.state, walk: snapshot.walk, stats: snapshot.stats,
                         notSent: snapshot.notSent, path: path, hops: snapshot.hops, hopNames: engine.hopNames,
                         window: snapshot.window, now: engine.now, history: engine.history, schedule: engine.schedule,
                         layout: layout, live: true, captivePortal: snapshot.captivePortal,
                         publicAddress: snapshot.publicAddress, links: snapshot.links,
                         adapters: Dictionary(uniqueKeysWithValues: engine.linkPaths.map { ($0.key.rawValue, $0.value.link) }))
        #if os(iOS)
        let elapsed = ContinuousClock.now - launched
        dashboard.measure(plan, on: engine.route.link, judge: &judge, clock: elapsed / .seconds(1))
        #endif
        return dashboard
    }

    @ObservationIgnored private let engine: ProbeEngine
    @ObservationIgnored private var pathWatcher: PathWatcher?
    @ObservationIgnored private var linkWatcher: LinkWatcher?
    @ObservationIgnored private var startedAt: ContinuousClock.Instant?
    #if os(iOS)
    @ObservationIgnored private var plan = TargetStore.shared.plan
    /// Settles the target's fault, once a second and whenever the screen reads the dashboard.
    @ObservationIgnored private var judge = TargetJudge()
    @ObservationIgnored private var judging: Task<Void, Never>?
    @ObservationIgnored private let launched = ContinuousClock.now
    #endif
    /// After the app returns, the Pause lasts this much longer: Probes sent before the network
    /// is usable again aren't counted (spec rules/history.md, "Pauses"). The spec vectors' 2 s,
    /// until a device test sets it (docs/device-tests.md).
    static let normalSettle = 2.0
    /// Device Tests measure the network waking, so they record from the first Round. Read at
    /// launch: the engine takes it once.
    static var resumeSettle: Double { UserDefaults.standard.bool(forKey: FieldTest.activeKey) ? 0 : normalSettle }
    /// The Settle Time this process measures with.
    let settle: Double

    init(defaults: Defaults, config: ProbeConfig) {
        Self.dropEarlierData()
        settle = Self.resumeSettle
        #if os(iOS)
        // History lives in memory and ends with the app (ADR 0035).
        let store: HistoryStore? = nil
        #else
        let store: HistoryStore? = HistoryStore(directory: HistoryStore.applicationSupport)
        #endif
        engine = ProbeEngine(defaults: defaults, config: config, store: store,
                             resumeSettle: settle, supports: { SpecResources.supports($0) })
        #if os(iOS)
        // One connection at a time: the one your traffic uses, or the one Advanced names.
        engine.measuresLink = { _ in false }
        #endif
        layout = ProbeLayout(engine.schedule)
    }

    /// Spec 10 keys History by Probe URL and migrates nothing, config included (ADR 0019): the
    /// first launch on it drops what earlier versions stored.
    private static func dropEarlierData() {
        let stored = UserDefaults.standard
        #if os(iOS)
        // What the iPhone app kept before ADR 0035, none of which it reads now.
        try? FileManager.default.removeItem(at: HistoryStore.applicationSupport)
        for key in ["probeConfig", "measureCellular", "range", "graphAggregate", "readoutAggregate"] { stored.removeObject(forKey: key) }
        #endif
        guard stored.integer(forKey: "dataEpoch") < 10 else { return }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in ["history", "rollups"] {
            try? FileManager.default.removeItem(at: support.appendingPathComponent(name, isDirectory: true))
        }
        stored.removeObject(forKey: "probeGroup")
        stored.set(10, forKey: "dataEpoch")
    }

    var isRunning: Bool { pathWatcher != nil }

    /// Seconds since measuring last started; zero when stopped.
    var measuredFor: Double {
        startedAt.map { Double((ContinuousClock.now - $0).components.seconds) } ?? 0
    }

    /// Launch, or a return from the background.
    func start() {
        guard pathWatcher == nil else { return }
        startedAt = .now
        FieldTest.shared.measuring(started: true, settle: settle)
        engine.start()
        let watcher = PathWatcher()
        watcher.start { [weak self] state in Task { @MainActor in self?.apply(state) } }
        pathWatcher = watcher
        let links = LinkWatcher.forThisDevice()
        links.start { [weak self] kind, l in
            if let l { InterfaceKinds.record(l) }
            Task { @MainActor in self?.engine.apply(kind, l) }
        }
        linkWatcher = links
        #if os(iOS)
        judging = Task { [weak self] in
            while !Task.isCancelled {
                _ = self?.dashboard
                try? await Task.sleep(for: .seconds(1))
            }
        }
        #endif
    }

    #if os(iOS)
    /// After the person picks a target or changes Advanced.
    func setPlan(_ new: TargetPlan) {
        plan = new
        setConfig(new.config)
    }
    #endif

    /// After the user edits Diagnostics or a group: measure the new schedule from the next Round.
    func setConfig(_ config: ProbeConfig) {
        engine.setConfig(config)
        layout = ProbeLayout(engine.schedule)
    }

    func stop() {
        startedAt = nil
        FieldTest.shared.measuring(started: false, settle: settle)
        #if os(iOS)
        judging?.cancel()
        #endif
        pathWatcher?.stop()
        pathWatcher = nil
        linkWatcher?.stop()
        linkWatcher = nil
        let save = engine.stop()
        let task = BackgroundTask(name: "Save history")
        Task {
            await save.value
            task.end()
        }
    }

    private func apply(_ state: PathState) {
        path = state
        FieldTest.shared.path(state)
        engine.apply(state.route)
    }
}

/// Keeps the app running long enough to finish a write after it leaves the foreground.
/// https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time
@MainActor
private final class BackgroundTask {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
