import XCTest

/// Regression guard for the mn.* bundle-ID bug: iOS silently hides keyboard
/// extensions whose bundle ID starts with a language-code-like prefix
/// (Apple forums thread 121542 — Mongolian devs hit this with mn.*, which is
/// why this project uses com.oneline.*). This test verifies the extension is
/// actually offered in Settings → Add New Keyboard.
final class ExtensionRegistrationUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testKeyboardListedInSettings() throws {
        // Ensure the containing app is installed and has run once.
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.terminate()

        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()

        func row(_ label: String) -> XCUIElement {
            settings.descendants(matching: .any).matching(
                NSPredicate(format: "label BEGINSWITH %@", label)
            ).firstMatch
        }

        func tapRow(_ label: String) throws {
            let element = row(label)
            var swipes = 0
            while !element.waitForExistence(timeout: swipes == 0 ? 5 : 1), swipes < 6 {
                settings.swipeUp()
                swipes += 1
            }
            XCTAssertTrue(element.exists, "Settings row not found: \(label)")
            element.tap()
        }

        try tapRow("General")
        try tapRow("Keyboard")
        // "Keyboards, <count>" row — comma distinguishes it from the page title.
        try tapRow("Keyboards,")
        try tapRow("Add New Keyboard")

        let entry = row("MonKeyboard")
        let listed = entry.waitForExistence(timeout: 5)
        let shot = XCTAttachment(screenshot: settings.screenshot())
        shot.name = "16-add-new-keyboard-listing"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(listed, "MonKeyboard missing from Add New Keyboard — bundle-ID regression?")
    }
}
