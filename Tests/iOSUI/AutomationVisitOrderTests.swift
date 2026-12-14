import XCTest

/// 5D392604 (TestFlight feedback AAR2jbmkh2BBjIlZrK5s3lU): a visit with a launch reconcile must reach the server as arrival,
/// confirmation, departure and book the visit. Needs the throwaway server from `scripts/seed-cx1.py <binary> <dir> <port> direct --no-today`
/// (TT_DEV_SERVER, TT_DEV_COOKIE, TT_PLACE_ID) and the simulator location set to the place (51.48, 11.97).
/// The region events are injected by the DEBUG script `TT_SIM_REGION` (the simulator delivers none). Screenshots go to TT_SHOT_DIR.
final class AutomationVisitOrderTests: XCTestCase {
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func testVisitWithLaunchReconcileIsSentInOrderAndBooked() throws {
        let env = ProcessInfo.processInfo.environment
        let server = try XCTUnwrap(env["TT_DEV_SERVER"], "no throwaway server configured")
        let cookie = try XCTUnwrap(env["TT_DEV_COOKIE"])
        let place = try XCTUnwrap(env["TT_PLACE_ID"])
        let prefix = env["TT_SHOT_PREFIX"] ?? "visit"
        let app = XCUIApplication()
        app.launchEnvironment["TT_DEV_SERVER"] = server
        app.launchEnvironment["TT_DEV_COOKIE"] = cookie
        app.launchEnvironment["TT_DEV_CX1_LOCATION"] = "1"
        // Entered 15 minutes ago (the place's confirmation time is 0 s), then the launch reconcile reports "not inside".
        app.launchEnvironment["TT_SIM_REGION"] = "enter:\(place)@4~900,inside:none@6"
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        XCTAssertTrue(app.startControl.waitForExistence(timeout: 20))
        sleep(16) // script fires after 4 and 6 s; sending and the server's answer follow
        app.openSettings()
        el(app, "settings.automation").tap()
        let logLink = el(app, "automation.log.link")
        var tries = 0
        while !logLink.isHittable && tries < 8 { app.swipeUp(); tries += 1 }
        logLink.tap()
        XCTAssertTrue(app.navigationBars["Protokoll"].waitForExistence(timeout: 5))
        sleep(1)
        shot(prefix + "-log")
        // Order on screen (newest first): the departure must be above the confirmation, which is above the arrival.
        let labels = app.staticTexts.allElementsBoundByIndex.map { $0.label }
        let arrival = labels.firstIndex { $0.contains("Ankunft –") }
        let presence = labels.firstIndex { $0.contains("Aufenthalt –") }
        let departure = labels.firstIndex { $0.contains("Abfahrt –") }
        XCTAssertNotNil(arrival); XCTAssertNotNil(presence); XCTAssertNotNil(departure)
        if let arrival, let presence, let departure { XCTAssertTrue(departure < presence && presence < arrival, "sent order wrong: \(labels)") }
        XCTAssertTrue(labels.contains { $0.contains("Aufenthalt – gebucht") }, "the visit was not booked: \(labels)")
        XCTAssertTrue(labels.contains { $0.contains("Abfahrt – gebucht") }, "the departure did not end the booking: \(labels)")
    }

    private func shot(_ name: String) {
        let dir = ProcessInfo.processInfo.environment["TT_SHOT_DIR"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}
