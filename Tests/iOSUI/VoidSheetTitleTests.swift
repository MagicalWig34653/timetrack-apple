import UIKit
import XCTest

/// BA2C1345: the title "Eintrag stornieren" of the void sheet was cut to "Eintrag storn…" because the Abbrechen/Stornieren
/// buttons fill the navigation bar. Opens the sheet by swiping a booking of the current week and checks that the title has
/// room for its whole text, at the default text size and at a large one (run on the smallest iPhone, SE 3rd generation).
/// Runs against a THROWAWAY backend seeded by scripts/seed-throwaway.py (env TT_DEV_SERVER, TT_DEV_COOKIE); uses today's "Planung Sprint",
/// which no other test voids, and voids nothing itself.
final class VoidSheetTitleTests: XCTestCase {
    private let title = "Eintrag stornieren"

    func testTitleFullyReadableAtDefaultTextSize() throws {
        try assertTitleReadable(textSize: nil, shotName: "default")
    }

    func testTitleFullyReadableAtLargeTextSize() throws {
        try assertTitleReadable(textSize: "UICTContentSizeCategoryAccessibilityL", shotName: "large")
    }

    private func assertTitleReadable(textSize: String?, shotName: String) throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchEnvironment["TT_DEV_SERVER"] = try XCTUnwrap(env["TT_DEV_SERVER"], "no throwaway server configured")
        app.launchEnvironment["TT_DEV_COOKIE"] = try XCTUnwrap(env["TT_DEV_COOKIE"])
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-time.zoom", "week"]
        if let scheme = env["TT_SHOT_SCHEME"] { app.launchArguments += ["-appearance.scheme", scheme] }
        if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        app.launch()
        XCTAssertTrue(app.startControl.waitForExistence(timeout: 20))
        let tab = app.tabBars.buttons["Zeit"]
        try XCTSkipUnless(tab.exists, "compact layout only")
        tab.tap()
        XCTAssertTrue(app.buttons["time.new"].waitForExistence(timeout: 10))

        let row = reveal("Planung Sprint", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "seeded booking not shown")
        row.swipeLeft()
        let swipeVoid = app.buttons["Stornieren"].firstMatch
        XCTAssertTrue(swipeVoid.waitForExistence(timeout: 5), "swipe on the booking did not reveal the void action")
        swipeVoid.tap()
        XCTAssertTrue(app.textFields["void.reason"].waitForExistence(timeout: 5))

        let heading = app.staticTexts[title].firstMatch
        _ = heading.waitForExistence(timeout: 5)
        shot("\(env["TT_SHOT_PREFIX"] ?? "void-title")-\(shotName)")
        XCTAssertTrue(heading.exists, "void sheet shows no title")
        // Between Abbrechen and Stornieren the navigation bar has no room for the title at any text size, so it must not live there.
        XCTAssertFalse(app.navigationBars.staticTexts[title].exists, "title squeezed between the bar buttons")
        // The accessibility label always carries the whole text, so compare the drawn frame with the room the text needs in the
        // heading font (title3 semibold at the tested text size). A cut title is one line and narrower; a wrapped one is taller.
        let size = textSize.map { UIContentSizeCategory(rawValue: $0) } ?? .large
        let base = UIFont.preferredFont(forTextStyle: .title3, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
        let font = UIFont.systemFont(ofSize: base.pointSize, weight: .semibold)
        let needed = (title as NSString).size(withAttributes: [.font: font])
        let frame = heading.frame
        // SwiftUI draws SF with its size-specific tracking, which NSString sizing leaves out: a whole title measures ~92 % of
        // `needed` (about 4 % less on each axis), a cut one ("Eintrag st…") about 65 %.
        XCTAssertGreaterThanOrEqual(frame.width * frame.height, needed.width * needed.height * 0.85,
                                    "title cut off: drawn \(frame.size), needs at least \(needed) on one line")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(frame), "title runs off screen: \(frame)")
        XCTAssertTrue(heading.isHittable, "title hidden behind other controls")
        app.navigationBars.buttons["Abbrechen"].tap()
    }

    private func segmentCell(_ note: String, in app: XCUIApplication) -> XCUIElement {
        // Neighbour week pages are alive but off screen and may hold the same note: only the visible one counts.
        let cells = app.cells.containing(NSPredicate(format: "label CONTAINS %@", note))
        return cells.allElementsBoundByIndex.first { $0.isHittable } ?? app.cells["no-visible-match"]
    }

    private func reveal(_ note: String, in app: XCUIApplication) -> XCUIElement {
        for _ in 0..<12 where !segmentCell(note, in: app).exists {
            (app.collectionViews.allElementsBoundByIndex.first { $0.isHittable } ?? app.collectionViews.firstMatch).swipeUp(velocity: .slow)
        }
        return segmentCell(note, in: app)
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["TT_SHOT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}
