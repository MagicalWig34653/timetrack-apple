import UIKit
import XCTest

/// BA2C1345: the title "Eintrag stornieren" of the void sheet was cut to "Eintrag storn…" because the Abbrechen/Stornieren
/// buttons fill the navigation bar. Opens the sheet from both entries (swiping a booking of the current week in "Zeit", and
/// "Löschen" in "Zu prüfen") and checks that the title has room for its whole text, from the default text size up to the largest
/// accessibility size (run on the smallest iPhone, SE 3rd generation). Runs against a THROWAWAY backend seeded by
/// scripts/seed-review.py (env TT_DEV_SERVER, TT_DEV_COOKIE): swipes today's "Planung Sprint", which no other test voids, opens the
/// flagged "Lernfeld 5" from "Zu prüfen", and voids nothing itself.
final class VoidSheetTitleTests: XCTestCase {
    private let title = "Eintrag stornieren"
    private enum Entry { case week, review }

    func testTitleFullyReadableAtDefaultTextSize() throws {
        try assertTitleReadable(textSize: nil, shotName: "default")
    }

    func testTitleFullyReadableAtLargeTextSize() throws {
        try assertTitleReadable(textSize: "UICTContentSizeCategoryAccessibilityL", shotName: "large")
    }

    func testTitleFullyReadableAtLargestTextSize() throws {
        try assertTitleReadable(textSize: "UICTContentSizeCategoryAccessibilityXXXL", shotName: "largest")
    }

    func testTitleFullyReadableFromReviewList() throws {
        try assertTitleReadable(textSize: nil, shotName: "review", entry: .review)
    }

    func testTitleFullyReadableFromReviewListAtLargeTextSize() throws {
        try assertTitleReadable(textSize: "UICTContentSizeCategoryAccessibilityL", shotName: "review-large", entry: .review)
    }

    private func assertTitleReadable(textSize: String?, shotName: String, entry: Entry = .week) throws {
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

        switch entry {
        case .week:
            let row = reveal("Planung Sprint", in: app)
            if !row.waitForExistence(timeout: 10) { shot("\(env["TT_SHOT_PREFIX"] ?? "void-title")-\(shotName)-search") }
            XCTAssertTrue(row.exists, "seeded booking not shown")
            row.swipeLeft()
            let swipeVoid = app.buttons["Stornieren"].firstMatch
            XCTAssertTrue(swipeVoid.waitForExistence(timeout: 5), "swipe on the booking did not reveal the void action")
            swipeVoid.tap()
        case .review:
            let banner = app.descendants(matching: .any)["time.review"].firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 10), "no \"zu prüfen\" banner: seed with scripts/seed-review.py")
            banner.tap()
            let delete = app.descendants(matching: .any)["review.delete"].firstMatch
            XCTAssertTrue(delete.waitForExistence(timeout: 10), "flagged booking missing in \"Zu prüfen\"")
            for _ in 0..<4 where !delete.isHittable { app.descendants(matching: .any)["review.sheet"].firstMatch.swipeUp(velocity: .slow) }
            delete.tap()
        }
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
        XCTAssertTrue(app.textFields["void.reason"].isHittable, "reason field pushed out of the sheet")
        app.navigationBars.buttons["Abbrechen"].tap()
    }

    private func segmentCell(_ note: String, in app: XCUIApplication) -> XCUIElement {
        // Neighbour week pages are alive but off screen and may hold the same note: only a cell of the shown page counts.
        let width = app.windows.firstMatch.frame.width
        let cells = app.cells.containing(NSPredicate(format: "label CONTAINS %@", note))
        return cells.allElementsBoundByIndex.first { $0.frame.minX >= 0 && $0.frame.maxX <= width + 1 } ?? app.cells["no-visible-match"]
    }

    private func reveal(_ note: String, in app: XCUIApplication) -> XCUIElement {
        // Short drags low in the screen: on the SE only a narrow band of the week list shows between the week header and the
        // "Jetzt" bar (at the largest text size about a fifth of the screen), so a swipe flings the row past it; the "zu prüfen"
        // banner above is a collection view of its own. The list may open scrolled past the row: look down first, then up.
        func drag(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        // Selecting a day in the week strip scrolls the list to it; today is selected already, so pick another day first.
        // At the largest text size the days before today are far longer than a few drags.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let todayID = "strip.\(formatter.string(from: .now))"
        let today = app.descendants(matching: .any)[todayID]
        let otherDay = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'strip.' AND identifier != %@", todayID)).firstMatch
        if today.waitForExistence(timeout: 5), otherDay.exists {
            otherDay.tap()
            today.tap()
            _ = segmentCell(note, in: app).waitForExistence(timeout: 3)
        }
        for _ in 0..<30 where !segmentCell(note, in: app).exists { drag(0.72, 0.62) }
        for _ in 0..<30 where !segmentCell(note, in: app).exists { drag(0.64, 0.74) }
        // Then bring the row into that band, so its middle is not under the header or the bar.
        let height = app.windows.firstMatch.frame.height
        var row = segmentCell(note, in: app)
        for _ in 0..<20 where row.exists && !row.isHittable {
            let step = max(-0.12, min(0.12, (row.frame.midY - height * 0.7) / height))
            guard abs(step) > 0.01 else { break }
            drag(0.7, 0.7 - step)
            row = segmentCell(note, in: app)
        }
        return row
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["TT_SHOT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }
}
