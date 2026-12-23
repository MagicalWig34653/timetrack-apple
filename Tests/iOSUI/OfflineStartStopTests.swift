import XCTest

/// Card 72ADCBE9: stop and start without network show at once, a second press books nothing twice, and the screen stays the
/// same once the presses were sent. Needs a THROWAWAY backend behind `scripts/latency-proxy.py` (TT_DEV_SERVER = the proxy,
/// TT_DEV_COOKIE, TT_OUTAGE_FILE = the proxy's outage file); skipped otherwise.
final class OfflineStartStopTests: XCTestCase {
    private var app: XCUIApplication!
    private var outage = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let server = try XCTUnwrap(env["TT_DEV_SERVER"], "no throwaway server configured")
        let cookie = try XCTUnwrap(env["TT_DEV_COOKIE"])
        outage = try XCTUnwrap(env["TT_OUTAGE_FILE"])
        try? FileManager.default.removeItem(atPath: outage)
        app = XCUIApplication()
        app.launchEnvironment["TT_DEV_SERVER"] = server
        app.launchEnvironment["TT_DEV_COOKIE"] = cookie
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: outage)
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// iPhone: the "Jetzt" bar; iPad (regular width): the button of the clock card.
    private var start: XCUIElement { el("nowbar.start").exists ? el("nowbar.start") : el("today.start") }
    private var stop: XCUIElement { el("nowbar.stop").exists ? el("nowbar.stop") : el("today.stop") }

    private func waitFor(_ condition: @autoclosure () -> Bool, _ message: String, timeout: TimeInterval = 20) {
        let end = Date.now.addingTimeInterval(timeout)
        while !condition(), Date.now < end { usleep(200_000) }
        XCTAssertTrue(condition(), message)
    }

    /// Light or dark comes from the account's appearance setting of the seeded server; `TT_SHOT_SCHEME` only names the files.
    private func shot(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(ProcessInfo.processInfo.environment["TT_SHOT_SCHEME"] ?? "light")"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private var isRunning: Bool { stop.exists && !start.exists }
    private var isStopped: Bool { start.exists && !stop.exists }

    func testStopAndStartWithoutNetworkShowAtOnce() throws {
        waitFor(start.exists || stop.exists, "Heute is loaded", timeout: 40)
        if start.exists { start.tap() }
        waitFor(isRunning, "a timer runs")
        sleep(5)
        shot("1-online-running")

        try "drop".write(toFile: outage, atomically: true, encoding: .utf8)
        stop.tap()
        waitFor(isStopped, "stop without network shows a stopped timer", timeout: 5)
        shot("2-offline-stopped")

        start.tap()
        waitFor(isRunning, "start without network shows a running timer", timeout: 5)
        shot("3-offline-started")

        if el("nowbar.open").exists { // the "Jetzt" sheet exists on compact width only
            el("nowbar.open").tap()
            XCTAssertTrue(el("nowsheet.pending").waitForExistence(timeout: 5), "a waiting entry cannot be corrected yet")
            XCTAssertFalse(el("nowsheet.start_time").exists)
            shot("5-offline-sheet")
            el("nowsheet.done").tap()
        }

        try FileManager.default.removeItem(atPath: outage)
        // The app asks the server regularly while it is open and sends what waits.
        waitFor(!el("sync.status").exists, "everything was sent", timeout: 90)
        sleep(3)
        XCTAssertTrue(isRunning, "the screen stays as it was after sending")
        shot("4-sent")

        stop.tap()
        waitFor(isStopped, "online stop")
    }
}
