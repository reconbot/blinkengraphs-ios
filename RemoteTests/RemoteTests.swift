import XCTest

/// Apple TV by its remote. On tvOS focus does the scrolling, which a drawn screenshot can't show:
/// focus decides what the app opens on, and whether the answer can be reached again (ADR 0042).
@MainActor
final class RemoteTests: XCTestCase {
    private let app = XCUIApplication()
    /// The whole Speed card.
    private var speed: XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test speed'")).firstMatch }

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-demo", "isp-loss"]
        app.launch()
        XCTAssertTrue(speed.waitForExistence(timeout: 60))
    }

    func testDetailsAndBack() {
        let answer = labelled("is losing data"), footer = labelled("· spec ")
        settle()
        shoot("opened")
        XCTAssertTrue(speed.hasFocus, "The app opens with focus on Test speed")
        XCTAssertTrue(onScreen(answer), "The app opens on the answer")

        press(.down, times: 8)
        shoot("details")
        XCTAssertTrue(onScreen(footer), "Down reaches the end of the details")

        press(.up, times: 8)
        shoot("back")
        XCTAssertTrue(onScreen(answer), "Up returns to the answer")
    }

    func testPrivacyPolicyScrolls() {
        settle()
        press(.up, times: 1)
        press(.select, times: 1)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Privacy Policy' AND hasFocus == true"))
        for _ in 0..<15 where row.count == 0 { press(.down, times: 1) }
        XCTAssertGreaterThan(row.count, 0, "Down reaches Privacy Policy")
        press(.select, times: 1)
        settle()
        shoot("privacy")
        let before = XCUIScreen.main.screenshot().pngRepresentation
        press(.down, times: 2)
        settle()
        shoot("privacy-down")
        XCTAssertNotEqual(before, XCUIScreen.main.screenshot().pngRepresentation, "Down scrolls the text. Focus: \(focused)")
    }

    /// For a failure's message.
    private var focused: String {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
            .map { "\($0.elementType.rawValue) \($0.label.prefix(60))" }.joined(separator: ", ")
    }

    private func labelled(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func onScreen(_ element: XCUIElement) -> Bool {
        element.exists && app.windows.firstMatch.frame.contains(element.frame)
    }

    private func press(_ button: XCUIRemote.Button, times: Int) {
        for _ in 0..<times {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.6)
        }
    }

    /// Lets focus and scrolling come to rest.
    private func settle() { Thread.sleep(forTimeInterval: 2) }

    /// Into the folder the workflow publishes: `TEST_RUNNER_SHOTS`, which xcodebuild passes on as `SHOTS`.
    private func shoot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("tv-remote-\(name).png"))
    }
}
