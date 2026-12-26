import BlinkengraphsCore
import Foundation
import Observation
import SwiftUI
import Target

/// A download from Cloudflare, run only when asked for (ADR 0037). Every platform of the app can
/// show it: `SpeedCard` draws it, and `Speed` in `Target/` says what it means.
@MainActor @Observable
final class SpeedTest {
    static let shared = SpeedTest()

    enum State: Equatable {
        case idle
        /// The rate so far; nil until there is one.
        case running(Double?)
        case done(Speed)
        case failed(String)
    }

    private(set) var state = State.idle
    var isRunning: Bool { if case .running = state { true } else { false } }

    /// Long enough for TCP to reach its speed on weak Wi-Fi; the byte limit ends it sooner on a fast line.
    static let seconds = 8.0
    static let byteLimit = 200_000_000
    /// A result speaks for the connection this long.
    static let validFor = 900.0

    @ObservationIgnored private var task: Task<Void, Never>?
    /// The answer from before the test, shown until the loss the test itself causes has left the
    /// 30 s window and the Verdict's hold.
    @ObservationIgnored private var held: (answer: Answer, until: ContinuousClock.Instant?)?

    /// `read` gives the live dashboard, for the router's pings before and during the test.
    func start(_ read: @escaping @MainActor () -> Dashboard) {
        guard !isRunning else { return }
        let began = read()
        guard began.path.satisfied else { state = .failed("Not connected"); return }
        held = nil
        if let answer = began.answer, answer.severity == .ok { held = (answer: answer, until: nil) }
        state = .running(nil)
        task = Task {
            let download = Download()
            download.start()
            let clock = ContinuousClock.now
            var meter = SpeedMeter(), elapsed = 0.0
            while elapsed < Self.seconds, download.bytes < Self.byteLimit, download.refusal == nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                elapsed = (ContinuousClock.now - clock) / .seconds(1)
                meter.add(bytes: download.bytes, at: elapsed)
                state = .running(meter.mbps)
            }
            let refusal = download.refusal
            download.stop()
            held?.until = .now + .seconds(45)
            if Task.isCancelled { state = .idle; return }
            let after = read()
            if let refusal {
                state = .failed(refusal)
            } else if after.path.link != began.path.link {
                state = .failed("The network changed during the test")
            } else if let mbps = meter.mbps {
                let router = after.layout.entries.first { $0.role == .gateway }
                state = .done(Speed(mbps: mbps, began: began.now, at: after.now, link: after.path.link,
                                    pings: router.flatMap { after.window[$0.probe] } ?? []))
            } else {
                state = .failed("Nothing arrived")
            }
        }
    }

    /// When the app leaves the screen.
    func cancel() { task?.cancel() }

    /// The result, while it still speaks for the connection in use.
    func result(for d: Dashboard) -> Speed? {
        guard case .done(let s) = state, s.link == d.path.link, d.now - s.at < Self.validFor else { return nil }
        return s
    }

    /// The dashboard's answer with the speed in it, and without the faults the test itself caused.
    func answer(_ d: Dashboard) -> Answer? {
        var answer = d.answer
        if let held, d.path.satisfied, d.state == .judged, held.until.map({ .now < $0 }) ?? true { answer = held.answer }
        guard let speed = result(for: d) else { return answer }
        return answer?.with(speed, device: Platform.deviceName, connection: d.connection)
    }

    /// Screenshots only.
    func preview(_ speed: Speed?) { state = speed.map(State.done) ?? .idle }
}

/// Downloads from Cloudflare's speed test, one request after another on a few at once, and counts
/// the bytes. The address is the one Cloudflare's own client uses: https://github.com/cloudflare/speedtest
private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let url = URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!

    private let lock = NSLock()
    private var received = 0
    private var refused: String?
    private var stopped = false
    private var session: URLSession?

    var bytes: Int { lock.withLock { received } }
    var refusal: String? { lock.withLock { refused } }

    func start() {
        // Ephemeral: no cookies or cache, so the test leaves nothing behind.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = SpeedTest.timeout
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        lock.withLock { self.session = session }
        for _ in 0..<4 { session.dataTask(with: Self.url).resume() }
    }

    func stop() {
        let session = lock.withLock { () -> URLSession? in
            stopped = true
            return self.session
        }
        // Also ends the session's hold on its delegate.
        session?.invalidateAndCancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 200 else { return completionHandler(.allow) }
        lock.withLock { refused = status == 429 ? "Cloudflare asks to wait before another test" : "Cloudflare refused the test (\(status))" }
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { received += data.count }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // Under the lock with `stopped`: a task made on an invalidated session throws an exception.
        lock.withLock {
            guard !stopped, refused == nil else { return }
            if error == nil {
                session.dataTask(with: Self.url).resume()
            } else if received == 0 {
                refused = "speed.cloudflare.com can't be reached"
            }
        }
    }
}

extension SpeedTest {
    nonisolated static let timeout = 8.0
}

struct SpeedCard: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette

    private var test: SpeedTest { .shared }

    var body: some View {
        let speed = test.result(for: dashboard)
        Card(title: "Speed", accent: palette.color("color.section.network")) {
            Text(speed.map { age($0) } ?? "download from Cloudflare").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 4) {
                switch test.state {
                case .running(let mbps):
                    figure(mbps.map(Speed.text) ?? "Testing…", palette.text)
                    note("Testing. This takes up to \(Int(SpeedTest.seconds)) seconds.")
                case .failed(let why):
                    figure("No result", palette.text)
                    note(why)
                case .idle, .done:
                    if let speed {
                        figure(speed.text, speed.isSlow ? palette.severity(.warn) : palette.text)
                        note(speed.grade)
                        if let r = speed.router {
                            note("Router: \(RTT.display(r.before)) ms before, \(RTT.display(r.during)) ms during the test")
                        }
                    } else {
                        note("Not tested. It uses up to \(SpeedTest.byteLimit / 1_000_000) MB.")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            #if os(iOS)
            button
            #endif
        }
    }

    #if os(iOS)
    @State private var asking = false

    /// Apple TV has its own, in the row the remote moves along.
    private var button: some View {
        Button {
            if test.isRunning { test.cancel() } else if dashboard.path.expensive { asking = true } else { start() }
        } label: {
            Text(test.isRunning ? "Stop" : "Test speed").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .disabled(!dashboard.path.satisfied && !test.isRunning)
        .confirmationDialog("Use mobile data?", isPresented: $asking, titleVisibility: .visible) {
            Button("Test speed") { start() }
        } message: {
            Text("This connection is metered. The test can use up to \(SpeedTest.byteLimit / 1_000_000) MB.")
        }
    }

    private func start() { test.start { Monitor.shared.dashboard } }
    #endif

    private func figure(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(.title2, design: palette.design, weight: .bold)).monospacedDigit().foregroundStyle(color)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
    }

    private func age(_ s: Speed) -> String {
        let minutes = Int((dashboard.now - s.at) / 60)
        return minutes < 1 ? "just now" : "\(minutes) min ago"
    }
}
