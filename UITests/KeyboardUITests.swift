import XCTest

/// Drives the real keyboard UI (KeyboardView + InputController) hosted in the
/// app's Keyboard Lab screen, and captures screenshots for remote review.
///
/// Note: the iOS 26 simulator does not activate third-party keyboard
/// extensions (Settings won't list them; pluginkit election is reverted), so
/// the extension process itself is validated on a physical device. The Lab
/// exercises identical code minus the extension boundary.
final class KeyboardUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testMongolianTypingBehaviors() throws {
        let app = XCUIApplication()
        app.launch()

        app.buttons["Keyboard Lab"].firstMatch.tap()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "keyboard not rendered")
        attach(app, name: "1-letters-autoshift")

        // Auto-shift at start: "сайн" renders as "Сайн", then space + "уу".
        for letter in ["с", "а", "й", "н"] { key(in: app, letter).tap() }
        key(in: app, "зай").tap()
        for letter in ["у", "у"] { key(in: app, letter).tap() }
        XCTAssertEqual(output.label, "Сайн уу")
        attach(app, name: "2-typed-sain-uu")

        // Number layer has ₮; back to letters.
        key(in: app, "123").tap()
        XCTAssertTrue(key(in: app, "₮").waitForExistence(timeout: 3), "number layer missing ₮")
        attach(app, name: "3-number-layer")
        key(in: app, "АБВ").tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3), "letters layer did not return")

        // Double-space → period, and auto-shift capitalizes the next letter.
        key(in: app, "зай").tap()
        key(in: app, "зай").tap()
        key(in: app, "б").tap()
        XCTAssertEqual(output.label, "Сайн уу. Б")
        attach(app, name: "4-double-space-autoshift")

        // Backspace removes the capitalized letter.
        key(in: app, "delete").tap()
        XCTAssertEqual(output.label, "Сайн уу. ")

        // Shift one-shot: й → Й, second й lowercase.
        key(in: app, "shift").tap()
        key(in: app, "й").tap()
        key(in: app, "й").tap()
        XCTAssertEqual(output.label, "Сайн уу. Йй")
        attach(app, name: "5-shift-one-shot")
    }

    @MainActor
    func testAutocorrectAndSuggestions() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Keyboard Lab"].firstMatch.tap()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))

        // Type "саин" (typo for "сайн") — suggestion bar should offer the fix.
        for letter in ["с", "а", "и", "н"] { key(in: app, letter).tap() }
        attach(app, name: "8-suggestions-for-typo")

        // Space applies the autocorrect: Саин → Сайн.
        key(in: app, "зай").tap()
        XCTAssertEqual(
            output.label.trimmingCharacters(in: .whitespaces), "Сайн",
            "autocorrect did not apply"
        )
        attach(app, name: "9-autocorrected")

        // Tap a completion: type "баярлал", tap the "баярлалаа" candidate
        // (corpus dictionary's unique completion for this prefix).
        for letter in ["б", "а", "я", "р", "л", "а", "л"] { key(in: app, letter).tap() }
        let candidate = app.buttons["баярлалаа"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 3), "completion not offered")
        candidate.tap()
        XCTAssertEqual(
            output.label.trimmingCharacters(in: .whitespaces), "Сайн баярлалаа",
            "suggestion tap did not apply"
        )
        attach(app, name: "10-suggestion-tapped")
    }

    @MainActor
    func testDarkAppearance() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Keyboard Lab"].firstMatch.tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 10))

        app.buttons["Харагдац"].tap()
        XCTAssertTrue(key(in: app, "ө").exists, "keyboard vanished after appearance flip")
        attach(app, name: "6-dark-mode")
        app.buttons["Харагдац"].tap()
    }

    @MainActor
    func testLandscapeLayout() throws {
        let app = XCUIApplication()
        app.launch()

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        // Give the rotation animation a beat before navigating.
        _ = app.buttons["Keyboard Lab"].waitForExistence(timeout: 5)

        let frame = app.windows.firstMatch.frame
        guard frame.width > frame.height else {
            // iOS 26 simulator intermittently ignores programmatic rotation;
            // landscape metrics are covered by width-driven layout + device QA.
            throw XCTSkip("simulator did not rotate — skipping landscape check")
        }
        app.buttons["Keyboard Lab"].firstMatch.tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 10), "keyboard missing in landscape")

        for letter in ["з", "а"] { key(in: app, letter).tap() }
        XCTAssertEqual(app.staticTexts["labOutput"].label, "За")
        attach(app, name: "7-landscape")
    }

    /// KeyViews are UIControls; match by label regardless of element type.
    private func key(in app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", label)
        ).firstMatch
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
