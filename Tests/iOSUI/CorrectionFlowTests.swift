import XCTest

/// 5653D152: correcting an entry runs through the draft shared with the Mac (`SegmentDraft`). Runs against a THROWAWAY backend
/// seeded by scripts/seed-throwaway.py (env TT_DEV_SERVER, TT_DEV_COOKIE). Screenshots go to TT_SHOT_DIR when set.
final class CorrectionFlowTests: XCTestCase {
    private func shot(_ name: String) {
        let environment = ProcessInfo.processInfo.environment
        guard let dir = environment["TT_SHOT_DIR"] else { return }
        let file = "\(name)-\(environment["TT_SHOT_SCHEME"] ?? "system").png"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(file))
    }

    func testCorrectingAnEntrySavesTheChangedNote() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let server = try XCTUnwrap(env["TT_DEV_SERVER"], "no throwaway server configured")
        let cookie = try XCTUnwrap(env["TT_DEV_COOKIE"])
        let app = XCUIApplication()
        app.launchEnvironment["TT_DEV_SERVER"] = server
        app.launchEnvironment["TT_DEV_COOKIE"] = cookie
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-time.zoom", "week"]
        if let scheme = env["TT_SHOT_SCHEME"] { app.launchArguments += ["-appearance.scheme", scheme] }
        app.launch()
        XCTAssertTrue(app.startControl.waitForExistence(timeout: 20))
        let tab = app.tabBars.buttons["Zeit"]
        if tab.exists { tab.tap() } else { app.descendants(matching: .any)["sidebar.time"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["time.new"].waitForExistence(timeout: 10))

        let before = env["TT_NOTE_BEFORE"] ?? "Planung Sprint"
        let after = "\(before) (korrigiert)"
        func cell(_ note: String) -> XCUIElement {
            let cells = app.cells.containing(NSPredicate(format: "label CONTAINS %@", note))
            return cells.allElementsBoundByIndex.first { $0.isHittable } ?? app.cells["no-visible-match"]
        }
        for _ in 0..<4 where !cell(before).waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(cell(before).exists, "seeded booking not shown")
        shot("list-before")
        cell(before).tap()

        let note = app.descendants(matching: .any)["editor.note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10), "editor did not open")
        let save = app.navigationBars.buttons["Sichern"]
        XCTAssertFalse(save.isEnabled, "a correction needs a reason")
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        note.typeText(" (korrigiert)")
        let reason = app.descendants(matching: .any)["editor.reason"].firstMatch
        for _ in 0..<3 where !reason.isHittable { app.swipeUp() }
        reason.tap()
        reason.typeText("Tippfehler")
        XCTAssertTrue(save.isEnabled)
        shot("editor")
        save.tap()

        XCTAssertTrue(app.buttons["time.new"].waitForExistence(timeout: 15), "editor did not close")
        for _ in 0..<4 where !cell(after).waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(cell(after).exists, "corrected note not shown in the list")
        shot("list-after")
    }
}
