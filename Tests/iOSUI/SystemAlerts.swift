import XCTest

/// The system permission prompt belongs to SpringBoard and can take a long while to appear on a loaded CI simulator.
func allowSystemAlert(timeout: TimeInterval = 40) {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label IN {'Erlauben', 'Allow'}")).firstMatch
    if allow.waitForExistence(timeout: timeout) { allow.tap() }
}

extension XCUIElement {
    /// Replaces the content of a text field. The "select all" edit menu can stay away on a slow machine, which appended the
    /// new text to the old one.
    func replaceText(_ text: String) {
        tap()
        coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap() // cursor behind the last character
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (value as? String)?.count ?? 0) + text)
    }
}

extension XCUIApplication {
    /// Pagers keep neighbouring pages in the tree; this is the element on screen.
    func onScreen(_ identifier: String, timeout: TimeInterval = 15) -> XCUIElement {
        let all = descendants(matching: .any).matching(identifier: identifier)
        _ = all.firstMatch.waitForExistence(timeout: timeout)
        return all.allElementsBoundByIndex.first(where: \.isHittable) ?? all.firstMatch
    }

    /// Quick Look is a remote view: its close button can take long to show up, or never reach the accessibility tree.
    func closeQuickLook() {
        let close = buttons.matching(NSPredicate(format: "label IN {'Schließen', 'Close', 'Done'}")).firstMatch
        for _ in 0..<3 { // a tap while the remote view is still loading is swallowed
            if close.waitForExistence(timeout: 10) { close.tap() } else { coordinate(withNormalizedOffset: CGVector(dx: 0.093, dy: 0.096)).tap() }
            if otherElements["QLPreviewControllerView"].waitForNonExistence(timeout: 10) { return }
        }
    }

    /// Closes the day sheet of the "Zeit" screen, if it is open (it has a drag indicator, no button).
    func closeDaySheet(file: StaticString = #filePath, line: UInt = #line) {
        let sheet = descendants(matching: .any)["month.day_sheet"].firstMatch
        for _ in 0..<4 where sheet.exists {
            sheet.swipeDown(velocity: .fast)
            _ = sheet.waitForNonExistence(timeout: 3)
        }
        XCTAssertFalse(sheet.exists, "day sheet closes", file: file, line: line)
    }
}
