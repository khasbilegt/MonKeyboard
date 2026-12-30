import XCTest
import notify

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

    /// Full Access switched while the app runs: the card goes as soon as the
    /// keyboard opens with it, and comes back if it opens without.
    @MainActor
    func testHomeFollowsFullAccess() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-setup.fromTheStart", "NO"]
        app.launch(keyboardIsOn: true)
        let card = app.staticTexts["Бүрэн эрх олгоорой"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Full Access's turn did not come")
        XCTAssertTrue(app.buttons["Тохиргоо нээх"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["Алхам 2/2"].exists, "counts steps for one permission")
        attach(app, name: "34-setup-full-access")
        keyboardOpens("full-access")
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "still asking for permission")
        XCTAssertFalse(app.buttons["Тохиргоо нээх"].exists)
        attach(app, name: "32-full-access")
        keyboardOpens("limited")
        XCTAssertTrue(card.waitForExistence(timeout: 5), "did not notice that Full Access was taken back")
    }

    /// Full Access taken back while the app was closed, and the keyboard used
    /// since: the app knows as it starts, without opening the keyboard.
    @MainActor
    func testFullAccessTakenBackWhileClosed() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-setup.fromTheStart", "NO"]
        app.launch(keyboardIsOn: true, lastSeen: .now - 60)
        let card = app.staticTexts["Бүрэн эрх олгоорой"]
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 3), "opens the keyboard on every start")
        app.terminate()

        // What a loaded keyboard leaves behind (KeyboardReports.Answer).
        var token: Int32 = 0
        notify_register_check("com.oneline.mongolian.keyboard.opened.answer", &token)
        defer { notify_cancel(token) }
        notify_set_state(token, 2)
        app.launch(keyboardIsOn: true, lastSeen: .now - 60)
        XCTAssertTrue(card.waitForExistence(timeout: 5), "did not notice that Full Access was taken back")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    /// The keyboard's record outlives it: gone from Settings, it is off.
    @MainActor
    func testARemovedKeyboardIsOff() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch(keyboardIsOn: false, lastSeen: .now - 60)
        XCTAssertTrue(app.staticTexts["Гараа асаагаарай"].waitForExistence(timeout: 5), "takes a removed keyboard for on")
    }

    /// One step at a time, and nothing once the last is done.
    @MainActor
    func testSetupStepsOneByOne() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch(keyboardIsOn: false)
        XCTAssertTrue(app.staticTexts["Гараа асаагаарай"].waitForExistence(timeout: 5), "no setup card")
        XCTAssertTrue(app.buttons["Тохиргоо нээх"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["Алхам 1/2"].exists)
        XCTAssertFalse(app.staticTexts["Бүрэн эрх олгоорой"].exists, "more than one step at a time")
        attach(app, name: "34-setup-keyboard")

        app.terminate()
        app.launch(keyboardIsOn: true)
        XCTAssertTrue(app.staticTexts["Бүрэн эрх олгоорой"].waitForExistence(timeout: 5), "Full Access's turn did not come")
        XCTAssertTrue(app.descendants(matching: .any)["Алхам 2/2"].exists)
        keyboardOpens("full-access")
        XCTAssertTrue(app.buttons["Тохиргоо нээх"].waitForNonExistence(timeout: 5), "still asking")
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
