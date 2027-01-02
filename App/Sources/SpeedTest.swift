import BlinkengraphsCore
import Foundation
import Observation
import SwiftUI
import Target

/// A download from Cloudflare and then an upload to it, run only when asked for (ADR 0037). Every platform of the app can
/// show it: `SpeedCard` draws it, and `Speed` in `Target/` says what it means.
@MainActor @Observable
final class SpeedTest {
    static let shared = SpeedTest()

    enum State: Equatable {
        case idle
        /// The rates so far; each nil until there is one.
        case running(Direction, down: Double?, up: Double?)
        case done(Speed)
        case failed(String)
    }

    private(set) var state = State.idle
    var isRunning: Bool { if case .running = state { true } else { false } }

    enum Direction {
        case down, up
        var byteLimit: Int { self == .down ? 200_000_000 : 100_000_000 }
    }

    /// For each direction. Long enough for TCP to reach its speed on weak Wi-Fi; the byte limit ends it sooner on a fast line.
    static let seconds = 8.0
    static let megabytes = (Direction.down.byteLimit + Direction.up.byteLimit) / 1_000_000
    /// A result is part of the answer this long. Its card keeps it until the app closes.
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
        state = .running(.down, down: nil, up: nil)
        task = Task {
            let (down, refusal) = await measure(.down) { self.state = .running(.down, down: $0, up: nil) }
            // Upload's failure doesn't take the download's result with it.
            let up = down == nil || Task.isCancelled ? nil : await measure(.up) { self.state = .running(.up, down: down, up: $0) }.mbps
            held?.until = .now + .seconds(45)
            if Task.isCancelled { state = .idle; return }
            let after = read()
            if after.path.link != began.path.link {
                state = .failed("The network changed during the test")
            } else if let down {
                let router = after.layout.entries.first { $0.role == .gateway }
                state = .done(Speed(mbps: down, upload: up, began: began.now, at: after.now, link: after.path.link,
                                    pings: router.flatMap { after.window[$0.probe] } ?? []))
            } else {
                state = .failed(refusal ?? "Nothing arrived")
            }
        }
    }

    /// One direction's rate, or why there is none.
    private func measure(_ direction: Direction, _ progress: (Double?) -> Void) async -> (mbps: Double?, refusal: String?) {
        let transfer = Transfer(direction)
        transfer.start()
        defer { transfer.stop() }
        let clock = ContinuousClock.now
        var meter = SpeedMeter(), elapsed = 0.0
        while elapsed < Self.seconds, transfer.bytes < direction.byteLimit, transfer.refusal == nil, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            elapsed = (ContinuousClock.now - clock) / .seconds(1)
            meter.add(bytes: transfer.bytes, at: elapsed)
            progress(meter.mbps)
        }
        if let refusal = transfer.refusal { return (nil, refusal) }
        return (meter.mbps, nil)
    }

    /// When the app leaves the screen.
    func cancel() { task?.cancel() }

    /// The last result, however old.
    var result: Speed? { if case .done(let s) = state { s } else { nil } }

    /// The result, while it still speaks for the connection in use.
    private func current(_ d: Dashboard) -> Speed? {
        result.flatMap { $0.link == d.path.link && d.now - $0.at < Self.validFor ? $0 : nil }
    }

    /// The dashboard's answer with the speed in it, and without the faults the test itself caused.
    func answer(_ d: Dashboard) -> Answer? {
        var answer = d.answer
        if let held, d.path.satisfied, d.state == .judged, held.until.map({ .now < $0 }) ?? true { answer = held.answer }
        guard let speed = current(d) else { return answer }
        return answer?.with(speed, device: Platform.deviceName, connection: d.connection)
    }

    #if DEBUG
    /// Screenshots only.
    func preview(_ speed: Speed?) { state = speed.map(State.done) ?? .idle }
    #endif
}

/// Moves data one way with Cloudflare's speed test, one request after another on a few at once, and
/// counts the bytes. The addresses are the ones Cloudflare's own client uses: https://github.com/cloudflare/speedtest
private final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let down = URLRequest(url: URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!)
    private static let up: URLRequest = {
        var request = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up")!)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        return request
    }()

    private let direction: SpeedTest.Direction
    /// All zeros: nothing of the person's is sent.
    private let body: Data
    private let lock = NSLock()
    private var moved = 0
    private var refused: String?
    private var stopped = false
    private var session: URLSession?

    init(_ direction: SpeedTest.Direction) {
        self.direction = direction
        body = Data(count: direction == .up ? 10_000_000 : 0)
    }

    var bytes: Int { lock.withLock { moved } }
    var refusal: String? { lock.withLock { refused } }

    func start() {
        // Ephemeral: no cookies or cache, so the test leaves nothing behind.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = SpeedTest.timeout
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        lock.withLock { self.session = session }
        for _ in 0..<4 { next(session) }
    }

    private func next(_ session: URLSession) {
        (direction == .down ? session.dataTask(with: Self.down) : session.uploadTask(with: Self.up, from: body)).resume()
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
        guard direction == .down else { return }
        lock.withLock { moved += data.count }
    }

    /// Counts what the system has taken to send, which runs ahead of the line by its buffers; the
    /// meter leaves out the start, when they fill.
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) {
        guard direction == .up else { return }
        lock.withLock { moved += Int(bytesSent) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // Under the lock with `stopped`: a task made on an invalidated session throws an exception.
        lock.withLock {
            guard !stopped, refused == nil else { return }
            if error == nil {
                next(session)
            } else if moved == 0 {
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
        let speed = test.result
        Card(title: "Speed", accent: palette.color("color.section.network")) {
            Text(speed.map { age($0) } ?? "with Cloudflare").font(.caption).foregroundStyle(palette.textWeak)
        } content: {
            VStack(alignment: .leading, spacing: 4) {
                switch test.state {
                case .running(let direction, let down, let up):
                    figures(down: down.map(Speed.text) ?? "…", up: up.map(Speed.text) ?? (direction == .up ? "…" : "—"), palette.text)
                    note("\(direction == .down ? "Downloading" : "Uploading"). The test takes up to \(Int(SpeedTest.seconds) * 2) seconds.")
                case .failed(let why):
                    figure("No result", palette.text)
                    note(why)
                case .idle, .done:
                    if let speed {
                        figures(down: speed.text, up: speed.upload.map(Speed.text) ?? "No result", speed.isSlow ? palette.severity(.warn) : palette.text)
                        note(speed.grade)
                        if let r = speed.router {
                            note("Router: \(RTT.display(r.before)) ms before, \(RTT.display(r.during)) ms during the test")
                        }
                    } else {
                        #if os(tvOS)
                        // Drawn as a result is, so nothing moves when one arrives.
                        figures(down: "—", up: "—", palette.textWeak)
                        #endif
                        note("Not tested. It uses up to \(SpeedTest.megabytes) MB.")
                    }
                }
            }
            // Apple TV's card fills its column, so it ends level with the graph whatever it says.
            .frame(maxWidth: .infinity, maxHeight: Platform.isTV ? .infinity : nil, alignment: .topLeading)
            .accessibilityElement(children: .combine)
            #if os(iOS)
            button
            #else
            PressLabel(text: test.isRunning ? "Testing…" : "Test speed")
            #endif
        }
    }

    #if os(tvOS)
    /// Apple TV's card is itself the button; this says what pressing it does.
    private struct PressLabel: View {
        let text: String
        @Environment(\.isFocused) private var focused
        @Environment(\.palette) private var palette

        var body: some View {
            Text(text).font(.callout.weight(.semibold))
                .foregroundStyle(focused ? palette.background : palette.text)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(Capsule().fill(focused ? palette.text : palette.cardEdge))
        }
    }
    #endif

    #if os(iOS)
    @State private var asking = false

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
            Text("This connection is metered. The test can use up to \(SpeedTest.megabytes) MB.")
        }
    }

    private func start() { test.start { Monitor.shared.dashboard } }
    #endif

    private func figures(down: String, up: String, _ color: Color) -> some View {
        Beside(alignment: .top, spacing: 12) {
            half("Download", "arrow.down", down, color)
            half("Upload", "arrow.up", up, test.state == .idle ? color : palette.text)
        }
        .padding(.bottom, 4)
    }

    private func half(_ name: String, _ symbol: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(name, systemImage: symbol).font(.caption).foregroundStyle(palette.textWeak)
            figure(value, color).lineLimit(1).minimumScaleFactor(0.7).glowingToFit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func figure(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(.title2, design: palette.design, weight: .bold)).monospacedDigit().foregroundStyle(color)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).monospacedDigit().foregroundStyle(palette.textWeak)
    }

    private func age(_ s: Speed) -> String {
        let minutes = Int((dashboard.now - s.at) / 60)
        let when = minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : "\(minutes / 60) h ago"
        return s.link == dashboard.path.link ? when : "\(when), on \(s.link.displayName)"
    }
}
