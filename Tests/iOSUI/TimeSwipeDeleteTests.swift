import XCTest

/// EA9B6098 (TestFlight feedback AFPK9e4eQ1Tn8GMVopgBtCY): a booking in the current week of "Zeit" must be removable by a swipe.
/// The week pages scroll horizontally, so the row swipe competes with the pager. Runs against a THROWAWAY backend seeded by
/// scripts/seed-throwaway.py (env TT_DEV_SERVER, TT_DEV_COOKIE); skipped otherwise. Voids the seeded "Updates ausgerollt" (Monday
/// of the current week, needs a seed run after Monday) and checks that the other bookings of the week stay.
final class TimeSwipeDeleteTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let server = try XCTUnwrap(env["TT_DEV_SERVER"], "no throwaway server configured")
        let cookie = try XCTUnwrap(env["TT_DEV_COOKIE"])
        app = XCUIApplication()
        app.launchEnvironment["TT_DEV_SERVER"] = server
        app.launchEnvironment["TT_DEV_COOKIE"] = cookie
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-time.zoom", "week"]
        if let scheme = env["TT_SHOT_SCHEME"] { app.launchArguments += ["-appearance.scheme", scheme] }
        app.launch()
        XCTAssertTrue(app.startControl.waitForExistence(timeout: 20))
        let tab = app.tabBars.buttons["Zeit"]
        if tab.exists { tab.tap() } else { app.descendants(matching: .any)["sidebar.time"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["time.new"].waitForExistence(timeout: 10))
    }

    func testSwipeLeftOnBookingVoidsOnlyThatBooking() throws {
        let row = reveal("Updates ausgerollt")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "seeded booking not shown")
        let title = app.descendants(matching: .any)["calendar.title"].firstMatch.label
        shot("before")
        row.swipeLeft()
        shot("swiped")
        let swipeVoid = app.buttons["Stornieren"].firstMatch
        XCTAssertTrue(swipeVoid.waitForExistence(timeout: 5), "swipe on the booking did not reveal the void action")
        XCTAssertEqual(app.descendants(matching: .any)["calendar.title"].firstMatch.label, title, "swipe on the booking paged the week instead")
        swipeVoid.tap()
        let reason = app.textFields["void.reason"]
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        reason.tap()
        reason.typeText("Test")
        shot("confirm")
        let confirm = app.navigationBars.buttons["Stornieren"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !self.segmentCell("Updates ausgerollt").exists }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 15), .completed, "voided booking still visible")
        XCTAssertEqual(app.state, .runningForeground, "app crashed while voiding")
        // No data loss: the other bookings of the week are still listed.
        XCTAssertTrue(reveal("Lernfeld 5").waitForExistence(timeout: 10), "another booking of the week disappeared")
        shot("after")
    }

    private func segmentCell(_ note: String) -> XCUIElement {
        // Neighbour week pages are alive but off screen and may hold the same note: only the visible one counts.
        let cells = app.cells.containing(NSPredicate(format: "label CONTAINS %@", note))
        return cells.allElementsBoundByIndex.first { $0.isHittable } ?? app.cells["no-visible-match"]
    }

    private func reveal(_ note: String) -> XCUIElement {
        for _ in 0..<8 where !segmentCell(note).exists { visibleList().swipeUp(velocity: .slow) }
        return segmentCell(note)
    }

    private func visibleList() -> XCUIElement {
        app.collectionViews.allElementsBoundByIndex.first { $0.isHittable } ?? app.collectionViews.firstMatch
    }

    private func shot(_ name: String) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["TT_SHOT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(env["TT_SHOT_PREFIX"] ?? "swipe")-\(name).png"))
    }
}
