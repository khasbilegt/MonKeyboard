import XCTest

/// Backup and restore, and the home screen's view of the keyboard's
/// permission. A plain folder stands in for iCloud: simulator builds are
/// unsigned and have no iCloud container.
final class BackupUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testBackingUpAndRestoring() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-uiTestSeedUserData", "-uiTestBackupFolder", "backup-\(UUID().uuidString)",
                                "-backup.enabled", "NO", "-backup.restoreAnswered", "NO"]
        app.launch()

        app.tabBars.buttons["Тохиргоо"].tap()
        let row = app.buttons["Нөөцлөлт"].firstMatch
        for _ in 0..<5 where !(row.exists && row.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        row.tap()
        let toggle = app.switches["iCloud-д нөөцлөх"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.tap()
        let mine = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Энэ апп'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "switching on should back up at once")
        attach(app, name: "30-backup")

        // Lose a word, then get it back.
        app.tabBars.buttons["Толь бичиг"].tap()
        let word = app.staticTexts["монкейборд"]
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        word.swipeLeft()
        app.buttons.matching(NSPredicate(format: "label IN {'Delete', 'Устгах'}")).firstMatch.tap()
        XCTAssertTrue(word.waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Тохиргоо"].tap()
        mine.tap()
        let confirm = app.alerts["Энэ нөөцийг сэргээх үү?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        attach(app, name: "31-restore-confirm")
        confirm.buttons["Сэргээх"].tap()
        XCTAssertTrue(app.alerts["Сэргээлээ."].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        app.tabBars.buttons["Толь бичиг"].tap()
        XCTAssertTrue(word.waitForExistence(timeout: 5), "the word did not come back")
    }

    /// No iCloud (as in any simulator build): the switch is off limits, and a
    /// button leads to Settings.
    @MainActor
    func testUnavailableICloudLeadsToSettings() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-backup.enabled", "YES"]
        app.launch()
        app.tabBars.buttons["Тохиргоо"].tap()
        let row = app.buttons["Нөөцлөлт"].firstMatch
        for _ in 0..<5 where !(row.exists && row.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        row.tap()
        let open = app.buttons["Тохиргоо нээх"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10), "no way to Settings")
        XCTAssertFalse(app.switches["iCloud-д нөөцлөх"].firstMatch.isEnabled)
        XCTAssertEqual(app.switches["iCloud-д нөөцлөх"].firstMatch.value as? String, "0", "looks switched on")
        attach(app, name: "33-icloud-unavailable")
        open.tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10), "Settings did not open")
    }

    /// Full Access switched on while the app runs: the home screen changes as
    /// soon as the keyboard opens, and back if it opens without.
    @MainActor
    func testHomeFollowsFullAccess() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        let granted = app.staticTexts["Гар идэвхтэй · Бүрэн эрхтэй"]
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(granted.exists)
        keyboardOpens("full-access")
        XCTAssertTrue(granted.waitForExistence(timeout: 5), "still asking for permission")
        attach(app, name: "32-full-access")
        keyboardOpens("limited")
        XCTAssertTrue(granted.waitForNonExistence(timeout: 5), "claims a permission that was taken back")
    }

    /// What the extension posts (KeyboardReports).
    private func keyboardOpens(_ access: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.oneline.mongolian.keyboard.opened.\(access)" as CFString), nil, nil, true)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
