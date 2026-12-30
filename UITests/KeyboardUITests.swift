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
        // A failed landscape test cannot rotate back; don't let it leak. Going
        // via landscape forces a real rotation even if portrait is "current".
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testMongolianTypingBehaviors() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()

        app.openKeyboardLab()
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

        // Number layer: ₮ visible, $ behind long-press.
        key(in: app, "123").tap()
        let tugrik = key(in: app, "₮")
        XCTAssertTrue(tugrik.waitForExistence(timeout: 3), "number layer missing ₮")
        attach(app, name: "3-number-layer")
        // Held and let go, a key types its own character; sliding along the
        // strip picks another.
        tugrik.press(forDuration: 0.7)
        XCTAssertEqual(output.label, "Сайн уу₮", "holding ₮ should start on ₮")
        key(in: app, "delete").tap()
        holdAndSlide(tugrik, options: 1)
        XCTAssertEqual(output.label, "Сайн уу$", "one step right of ₮ should be $")
        key(in: app, "delete").tap()
        key(in: app, "АБВ").tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3), "letters layer did not return")
        holdAndSlide(key(in: app, "ш"), options: 1)
        holdAndSlide(key(in: app, "ь"), options: -1)
        XCTAssertEqual(output.label, "Сайн уущъ")
        key(in: app, "delete").tap()
        key(in: app, "delete").tap()

        // Double-space → period, and auto-shift capitalizes the next letter.
        // A real double tap: two separate taps arrive slower than the 0.25 s
        // window and would (correctly) be two spaces.
        key(in: app, "зай").doubleTap()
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
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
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
    func testUserWordsAndShortcutsEndToEnd() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-uiTestSeedUserData"] // word "монкейборд", shortcut бб→Баярлалаа
        app.launch()

        // Seeded data visible on the dictionary tab.
        app.tabBars.buttons["Толь бичиг"].tap()
        XCTAssertTrue(app.staticTexts["монкейборд"].waitForExistence(timeout: 5), "seeded word missing")
        attach(app, name: "11-my-words")

        app.buttons["Товчлол"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["бб"].waitForExistence(timeout: 5), "seeded shortcut missing")
        attach(app, name: "12-shortcuts")

        // The keyboard picks both up: user word completes, shortcut expands.
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))

        // Auto-shift capitalizes the first letter, so the candidate shows
        // case-matched as "Монкейборд".
        for letter in ["м", "о", "н", "к", "е", "й"] { key(in: app, letter).tap() }
        let completion = app.buttons["Монкейборд"]
        XCTAssertTrue(completion.waitForExistence(timeout: 3), "user word not suggested")
        attach(app, name: "13-user-word-suggested")
        completion.tap()
        XCTAssertEqual(output.label.trimmingCharacters(in: .whitespaces), "Монкейборд")

        for letter in ["б", "б"] { key(in: app, letter).tap() }
        key(in: app, "зай").tap()
        XCTAssertEqual(
            output.label.trimmingCharacters(in: .whitespaces), "Монкейборд Баярлалаа",
            "shortcut did not expand"
        )
        attach(app, name: "14-shortcut-expanded")
    }

    /// Swipe, press the button beside the suggestions, type what was meant:
    /// the next swipe like it offers that word, and once picked, writes it.
    @MainActor
    func testCorrectingASwipeTeachesTheKeyboard() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-uiTestForgetLearned"]
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 10))
        func swipe() {
            let from = key(in: app, "ө").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let to = key(in: app, "л").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        let words = { output.label.lowercased().split(separator: " ").map(String.init) }

        swipe()
        let button = app.buttons["correctSwipe"]
        XCTAssertTrue(button.waitForExistence(timeout: 3), "no button after a swipe")
        let first = try XCTUnwrap(words().first)
        attach(app, name: "20-swipe-can-be-corrected")
        button.tap()
        XCTAssertTrue(app.staticTexts["Зөв үгээ бичээрэй"].waitForExistence(timeout: 2))
        XCTAssertFalse(output.label.lowercased().contains(first), "the wrong word stayed")
        attach(app, name: "21-correcting-a-swipe")
        for letter in "өвөл" { key(in: app, String(letter)).tap() }
        key(in: app, "зай").tap()
        XCTAssertEqual(words(), ["өвөл"])
        attach(app, name: "22-swipe-learned")

        swipe()
        if words().last != "өвөл" {
            let offered = app.buttons["өвөл"].firstMatch
            XCTAssertTrue(offered.waitForExistence(timeout: 3), "taught word not offered")
            attach(app, name: "23-taught-word-offered")
            offered.tap()
        }
        XCTAssertEqual(words(), ["өвөл", "өвөл"])
        swipe()
        XCTAssertEqual(words(), ["өвөл", "өвөл", "өвөл"])

        // Pressed by mistake: the same button puts the word back.
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        button.tap()
        button.tap()
        XCTAssertEqual(words(), ["өвөл", "өвөл", "өвөл"])
    }

    /// Hold 123, slide onto a digit, lift there: the digit is typed as a one-off
    /// and the letters come straight back, without the layer ever being latched.
    /// The same press released in place must still latch, which is all tapping
    /// the switcher ever did.
    @MainActor
    func testHoldingTheLayerSwitcherTypesOneDigitAndSpringsBack() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "keyboard not rendered")

        // Tapping still latches — and while it is up, learn where "5" sits, so
        // the drag below has somewhere to aim before the layer exists.
        key(in: app, "123").tap()
        let five = key(in: app, "5")
        XCTAssertTrue(five.waitForExistence(timeout: 3), "number layer missing 5")
        let fiveCentre = five.frame
        key(in: app, "АБВ").tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3), "letters did not return")

        // Type a letter first: an empty Lab shows a placeholder rather than "".
        key(in: app, "б").tap()
        let before = output.label
        key(in: app, "123").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.15, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: fiveCentre.midX, dy: fiveCentre.midY)))

        XCTAssertEqual(output.label, before + "5", "the digit under the finger was not typed")
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3),
                      "letters should spring back after a one-off digit")
        attach(app, name: "15-momentary-layer-digit")
    }

    /// A mark dragged from 123 leaves no space behind it; the word swiped next
    /// writes that space, and still starts its sentence with a capital.
    @MainActor
    func testSwipeAfterADraggedMarkStartsWithACapital() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 10), "keyboard not rendered")
        let marks = [".", "?", "!"]
        key(in: app, "123").tap()
        XCTAssertTrue(key(in: app, "?").waitForExistence(timeout: 3), "number layer missing ?")
        let centres = marks.map { key(in: app, $0).frame }
        key(in: app, "АБВ").tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3), "letters did not return")

        func swipe() {
            let to = key(in: app, "л").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            key(in: app, "ө").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: to)
        }
        swipe()
        for (mark, centre) in zip(marks, centres) {
            let before = output.label
            key(in: app, "123").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.15, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: centre.midX, dy: centre.midY)))
            XCTAssertEqual(output.label, before + mark)
            XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3), "letters did not spring back")
            swipe()
            let added = output.label.dropFirst(before.count + mark.count)
            XCTAssertEqual(added.first, " ", "no space in \(output.label)")
            XCTAssertEqual(added.dropFirst().first?.isUppercase, true, "no capital in \(output.label)")
        }
        // Mid-sentence, the next swipe is lowercase again.
        let before = output.label
        swipe()
        XCTAssertEqual(output.label.dropFirst(before.count + 1).first?.isLowercase, true, output.label)
        attach(app, name: "24-capital-after-a-dragged-mark")
    }

    /// Holding 123 still, past the long-press delay, opens the number pad. It
    /// latches: digits type one after another, and АБВ returns to letters.
    @MainActor
    func testHoldingNumbersKeyOpensNumpad() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "keyboard not rendered")

        key(in: app, "б").tap()
        let before = output.label
        // A word suggestion for the letter, to watch the bar go and come back.
        let suggestion = app.buttons["Байна"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 3), "no suggestion for б")
        key(in: app, "123").press(forDuration: 0.9)

        XCTAssertTrue(key(in: app, "5").waitForExistence(timeout: 3), "number pad missing 5")
        // The number layer has a 5 too, and is what shows until the hold counts.
        XCTAssertTrue(key(in: app, "₮").waitForNonExistence(timeout: 5),
                      "holding 123 opened the number layer, not the pad")
        XCTAssertFalse(key(in: app, "зай").exists, "the pad has no space bar")
        XCTAssertEqual(output.label, before, "the hold itself must type nothing")
        XCTAssertTrue(suggestion.waitForNonExistence(timeout: 5), "the suggestion bar should hide on the pad")
        attach(app, name: "16-numpad")

        for digit in ["1", "2", "0", "9"] { key(in: app, digit).tap() }
        key(in: app, "delete").tap()
        XCTAssertEqual(output.label, before + "120")
        // A plain text field gets the general set in the bar's place.
        for symbol in [".", ",", "+", "-"] {
            XCTAssertTrue(key(in: app, symbol).exists, "text field pad missing \(symbol)")
        }
        key(in: app, ",").tap()
        key(in: app, "5").tap()
        XCTAssertEqual(output.label, before + "120,5")

        key(in: app, "АБВ").tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 3), "letters did not return")
    }

    /// The pad's strip follows the field type: nothing for a digits-only
    /// field, comma and period for a decimal, phone characters for a phone
    /// number. The Lab's field menu stands in for the host's declaration, and
    /// switching it while the pad is up redraws the strip in place.
    @MainActor
    func testNumpadCharactersFollowFieldType() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "keyboard not rendered")
        key(in: app, "123").press(forDuration: 0.9)
        XCTAssertTrue(key(in: app, "5").waitForExistence(timeout: 3), "number pad missing")

        func choose(_ title: String) {
            app.buttons["Талбар"].tap()
            let option = app.buttons[title]
            XCTAssertTrue(option.waitForExistence(timeout: 3), "field menu missing \(title)")
            option.tap()
        }

        choose("Зөвхөн тоо")
        XCTAssertTrue(key(in: app, "5").waitForExistence(timeout: 3), "pad lost on field change")
        for symbol in [".", ",", "+", "-"] {
            XCTAssertTrue(key(in: app, symbol).waitForNonExistence(timeout: 5), "digits-only field shows \(symbol)")
        }
        attach(app, name: "17-numpad-digits")

        choose("Бутархай тоо")
        XCTAssertTrue(key(in: app, ",").waitForExistence(timeout: 3), "decimal field missing ,")
        XCTAssertTrue(key(in: app, ".").exists, "decimal field missing .")
        XCTAssertTrue(key(in: app, "+").waitForNonExistence(timeout: 5), "decimal field shows +")
        attach(app, name: "18-numpad-decimal")

        choose("Утасны дугаар")
        for symbol in ["+", "-", "(", ")"] {
            XCTAssertTrue(key(in: app, symbol).waitForExistence(timeout: 3), "phone field missing \(symbol)")
        }
        XCTAssertTrue(key(in: app, ",").waitForNonExistence(timeout: 5), "phone field shows ,")
        attach(app, name: "19-numpad-phone")
    }

    /// Same gesture on shift: hold it, slide onto a letter, lift there for one
    /// capital. The letter after it must be lowercase again — shift is a
    /// one-shot, and holding it must not leave it stuck on.
    @MainActor
    func testHoldingShiftTypesOneCapitalAndReverts() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "keyboard not rendered")

        // Two letters first: auto-shift capitalises the first, so this also
        // gets shift back to lowercase before the gesture under test.
        for letter in ["а", "б"] { key(in: app, letter).tap() }
        let before = output.label
        XCTAssertEqual(before, "Аб", "auto-shift should have released")

        let target = key(in: app, "в").frame
        key(in: app, "shift").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.15, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: target.midX, dy: target.midY)))

        // The shift key's frame starts at x=0, so a drag off it begins inside
        // the screen-edge back gesture, which claims the touch and pops the Lab
        // out from under the keyboard. That is a harness artifact — the
        // extension is not inside a navigation stack and has nothing to pop —
        // so the gesture verifies on device instead. If the Lab ever stops
        // being poppable this starts asserting for real.
        guard output.exists else {
            throw XCTSkip("screen-edge back gesture swallowed the drag off the shift key")
        }
        XCTAssertEqual(output.label, before + "В", "the letter under the finger was not capitalised")

        key(in: app, "г").tap()
        XCTAssertEqual(output.label, before + "Вг", "shift should have reverted after one letter")
        attach(app, name: "16-momentary-shift-capital")
    }

    /// The three tabs and the add-shortcut sheet, reachable and populated.
    @MainActor
    func testAppTabs() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-uiTestSeedUserData"]
        app.launch()

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "try-it card missing")
        attach(app, name: "20-home")

        // Type in place; the checkmark ends editing, the clear button empties
        // it and only exists while there is something to clear.
        XCTAssertFalse(app.buttons["Арилгах"].exists, "clear shown with nothing to clear")
        let title = app.staticTexts["Туршиж үзэх"]
        let gapBefore = field.frame.minY - title.frame.maxY
        field.tap()
        field.typeText("sain")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Болсон"].waitForExistence(timeout: 3))
        // The checkmark is taller than the title; it must not push the field down.
        XCTAssertEqual(field.frame.minY - title.frame.maxY, gapBefore, accuracy: 0.5,
                       "card header changed height when the checkmark appeared")
        attach(app, name: "20-home-typing")
        // Side by side, or a tap on one lands on the other.
        let clear = app.buttons["Арилгах"], done = app.buttons["Болсон"]
        XCTAssertLessThanOrEqual(clear.frame.maxX, done.frame.minX + 0.5,
                                 "clear \(clear.frame) and done \(done.frame) overlap")
        done.tap()
        XCTAssertEqual(field.value as? String, "sain", "done cleared the text")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "keyboard stayed up")
        attach(app, name: "20-home-typed")
        XCTAssertEqual(field.value as? String, "sain")
        app.buttons["Арилгах"].tap()
        XCTAssertNotEqual(field.value as? String, "sain", "clear did nothing")
        XCTAssertTrue(app.buttons["Арилгах"].waitForNonExistence(timeout: 3), "clear stayed after clearing")

        app.tabBars.buttons["Толь бичиг"].tap()
        XCTAssertTrue(app.staticTexts["монкейборд"].waitForExistence(timeout: 5))
        app.buttons["Товчлол"].firstMatch.tap()
        app.navigationBars.buttons["Нэмэх"].tap()
        XCTAssertTrue(app.navigationBars["Шинэ товчлол"].waitForExistence(timeout: 5), "add sheet missing")
        attach(app, name: "21-add-shortcut")
        app.navigationBars["Шинэ товчлол"].buttons["Цуцлах"].tap()

        app.tabBars.buttons["Тохиргоо"].tap()
        XCTAssertTrue(app.staticTexts["Автозасвар"].waitForExistence(timeout: 5))
        attach(app, name: "22-settings")

        // The welcome screen, again, from Тохиргоо — as a sheet.
        let features = app.buttons["Танилцуулга"].firstMatch
        for _ in 0..<5 where !(features.exists && features.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        attach(app, name: "22-settings-bottom")
        features.tap()
        XCTAssertTrue(app.staticTexts["Бич. Дар. Чир."].waitForExistence(timeout: 5), "features sheet missing")
        attach(app, name: "23-features-sheet")
        app.buttons["Хаах"].tap()
        XCTAssertTrue(app.staticTexts["Бич. Дар. Чир."].waitForNonExistence(timeout: 5), "sheet did not close")
    }

    /// Санал хүсэлт hands over to the mail app; where there is none (as in the
    /// simulator) it shows the address. The policy reads in both languages.
    @MainActor
    func testFeedbackAndPrivacyPolicy() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.tabBars.buttons["Тохиргоо"].tap()
        let feedback = app.buttons["Санал хүсэлт"].firstMatch
        for _ in 0..<5 where !(feedback.exists && feedback.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        feedback.tap()
        XCTAssertTrue(app.buttons["GitHub дээр бичих"].waitForExistence(timeout: 5))
        attach(app, name: "24-feedback")
        app.buttons["И-мэйл бичих"].tap()
        let alert = app.alerts["И-мэйл апп нээгдсэнгүй"]
        if alert.waitForExistence(timeout: 5) {
            XCTAssertTrue(alert.staticTexts["khasbilegt.ts@gmail.com хаяг руу бичээрэй."].exists)
            alert.buttons["Болих"].tap()
        } else {
            app.activate()
        }
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Тухай ба нууцлал"].firstMatch.tap()
        app.buttons["Нууцлалын бодлого"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Бүрэн эрх (Full Access)"].waitForExistence(timeout: 5), "policy did not load")
        XCTAssertTrue(app.staticTexts["Микрофон"].exists, "the policy says nothing about the microphone")
        attach(app, name: "25-policy")
        app.buttons["English"].tap()
        XCTAssertTrue(app.staticTexts["What stays on your phone"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Microphone"].exists)
        attach(app, name: "25-policy-english")
        app.navigationBars.buttons.firstMatch.tap()

        let credit = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Silero VAD, ©'")).firstMatch
        for _ in 0..<5 where !(credit.exists && credit.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(credit.exists, "no credit for the speech model")
        app.collectionViews.firstMatch.swipeUp()
        attach(app, name: "26-credits")
        XCTAssertTrue(app.buttons["KenLM: LGPL, BSD, MIT лиценз"].exists)
        // The last two come with the model; a build without it has neither.
        for (link, text) in [("KenLM: LGPL, BSD, MIT лиценз", "Lesser General Public License"),
                             ("tinyasr: Apache 2.0 лиценз", "Apache License"),
                             ("Silero VAD: MIT лиценз", "Silero Team")] where app.buttons[link].exists {
            app.buttons[link].firstMatch.tap()
            let licence = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            XCTAssertTrue(licence.waitForExistence(timeout: 5), "\(link): no text")
            attach(app, name: "26-\(text)")
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// Every list has the same two header buttons, and a word can be removed by
    /// typing it. Removing an added word takes it off that list; every launch
    /// with the seed adds it again, so other tests still find it.
    @MainActor
    func testDictionaryHeaderButtons() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-uiTestSeedUserData"]
        app.launch()
        app.tabBars.buttons["Толь бичиг"].tap()
        let word = app.staticTexts["монкейборд"]
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        let bar = app.navigationBars["Толь бичиг"]
        let (share, add) = (bar.buttons["Хуваалцах"], bar.buttons["Нэмэх"])
        let frames = [share.frame, add.frame]
        for (index, section) in ["Үгс", "Товчлол", "Хассан"].enumerated() {
            app.segmentedControls.buttons[section].tap()
            XCTAssertTrue(share.waitForExistence(timeout: 3) && add.exists, "header buttons missing on \(section)")
            // Nothing has been removed yet, and each list shares only itself.
            XCTAssertEqual(share.isEnabled, section != "Хассан", "share on \(section)")
            XCTAssertEqual([share.frame, add.frame], frames, "buttons moved on \(section)")
            attach(app, name: "24-dictionary-\(index)")
        }

        add.tap()
        XCTAssertTrue(app.navigationBars["Үг хасах"].waitForExistence(timeout: 5), "remove sheet missing")
        let confirm = app.navigationBars["Үг хасах"].buttons["Хасах"]
        let field = app.textFields["Хасах үг"]
        field.typeText("two words")
        XCTAssertFalse(confirm.isEnabled, "two words accepted as one")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9) + "монкейборд")
        attach(app, name: "25-remove-word")
        confirm.tap()
        XCTAssertTrue(word.waitForExistence(timeout: 5), "word not on the removed list")
        XCTAssertTrue(share.isEnabled, "a removed word can't be shared")
        app.segmentedControls.buttons["Үгс"].tap()
        XCTAssertTrue(word.waitForNonExistence(timeout: 3), "removed word still among the added")

        app.segmentedControls.buttons["Хассан"].tap()
        word.swipeLeft()
        app.buttons["Сэргээх"].firstMatch.tap()
        XCTAssertTrue(word.waitForNonExistence(timeout: 3), "word not restored")

        app.segmentedControls.buttons["Товчлол"].tap()
        share.tap()
        let sheet = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Товчлолууд' OR label CONTAINS 'MonKeyboard-shortcuts'")).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "share sheet did not open")
        attach(app, name: "26-share-shortcuts")
    }

    /// Emoji key → panel → pick an emoji → swipe between sections → scrub
    /// the category bar → back to letters. Screenshots for review.
    @MainActor
    func testEmojiPanel() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        attach(app, name: "emoji-0-key")

        key(in: app, "emoji").tap()
        let grid = app.collectionViews["emoji-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "emoji panel did not open")
        attach(app, name: "emoji-1-panel")

        // Cells are keyboard keys to accessibility, like the system's.
        let first = grid.keys.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let picked = first.label
        first.tap()
        XCTAssertTrue(output.label.contains(picked), "emoji not typed: \(output.label)")

        grid.swipeLeft()
        attach(app, name: "emoji-2-swiped")

        // Drag along the category bar: the grid follows the finger.
        let people = key(in: app, "people")
        let flags = key(in: app, "flags")
        XCTAssertTrue(people.exists && flags.exists, "category bar icons missing")
        people.press(forDuration: 0.05, thenDragTo: flags)
        attach(app, name: "emoji-3-scrubbed-to-flags")

        key(in: app, "delete").tap()
        XCTAssertFalse(output.label.contains(picked), "delete left the emoji: \(output.label)")

        key(in: app, "АБВ").tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "letters did not come back")
        attach(app, name: "emoji-4-back")
    }

    /// Search field → our keys type the query → results → pick one; a query
    /// matching nothing shows the recents; ✓ returns to the panel.
    @MainActor
    func testEmojiSearch() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        key(in: app, "emoji").tap()
        XCTAssertTrue(app.collectionViews["emoji-grid"].waitForExistence(timeout: 5))

        key(in: app, "Эможи хайх").tap()
        for letter in ["г", "а", "л"] { key(in: app, letter).tap() }
        let fire = app.scrollViews["emoji-results"].keys["🔥"]
        XCTAssertTrue(fire.waitForExistence(timeout: 5), "🔥 not among the results for гал")
        attach(app, name: "emoji-search-1-gal")
        XCTAssertEqual(output.label, "…", "search typed into the text")
        fire.tap()
        XCTAssertTrue(output.label.contains("🔥"), "result not typed: \(output.label)")

        key(in: app, "clear search").tap()
        for letter in ["ш", "ж", "ф", "к"] { key(in: app, letter).tap() }
        XCTAssertTrue(app.scrollViews["emoji-results"].keys["🔥"].waitForExistence(timeout: 5),
                      "no-match search should show recents, which now hold 🔥")
        attach(app, name: "emoji-search-2-no-match")

        // Many results scroll sideways, even when the drag starts on one.
        key(in: app, "clear search").tap()
        key(in: app, "з").tap()
        let strip = app.scrollViews["emoji-results"]
        let firstResult = strip.keys.firstMatch
        XCTAssertTrue(firstResult.waitForExistence(timeout: 5))
        let before = firstResult.frame.minX
        strip.swipeLeft()
        XCTAssertLessThan(strip.keys.firstMatch.frame.minX, before - 50, "results strip did not scroll")

        key(in: app, "буцах").tap() // the blue ✓
        XCTAssertTrue(app.collectionViews["emoji-grid"].waitForExistence(timeout: 5), "✓ did not return to the panel")
        attach(app, name: "emoji-search-3-back")

        // The keyboard button after the field: out of search and the panel,
        // to the letters.
        key(in: app, "Эможи хайх").tap()
        let back = key(in: app, "keyboard")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no keyboard button in search")
        back.tap()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "back did not return to the letters")
        XCTAssertTrue(app.collectionViews["emoji-grid"].waitForNonExistence(timeout: 5), "emoji panel still up after back")
        XCTAssertTrue(key(in: app, "буцах").exists, "the letters' return key should be back")
    }

    /// Settings → Эможи түлхүүр үг: a keyword added there leads the
    /// keyboard's emoji search (CLDR has no «баярлалаа» for 🙏).
    @MainActor
    func testEmojiUserKeywords() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.tabBars.buttons["Тохиргоо"].tap()
        let link = app.buttons["Эможи түлхүүр үг"].firstMatch
        for _ in 0..<6 where !(link.exists && link.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        link.tap()

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "keyword screen has no search")
        search.tap()
        search.typeText("хавсарсан")
        let row = app.descendants(matching: .any)["emoji-keywords-🙏"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "🙏 not found by its Unicode name")
        let field = row.textFields.firstMatch
        // A row back at its defaults (swipe → Анхны) shows the Unicode
        // keywords. Earlier runs may have changed it.
        if ((field.value as? String) ?? "") != "хавсарсан гарын алга, алга, гар, хавсрах" {
            row.swipeLeft()
            app.buttons["Анхны"].tap()
        }
        let value = field.value as? String ?? ""
        XCTAssertTrue(value.hasPrefix("хавсарсан гарын алга"), "defaults not shown: \(value)")
        // At the end of the field, after the defaults.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.85)).tap()
        field.typeText(", баярлалаа")
        let edited = field.value as? String ?? ""
        XCTAssertTrue(edited.hasPrefix("хавсарсан гарын алга") && edited.hasSuffix(", баярлалаа"),
                      "keyword not appended to the defaults: \(edited)")
        attach(app, name: "emoji-keywords-1-added")
        // Return puts the keyboard away.
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "return did not put the keyboard away")
        let after = field.value as? String ?? ""
        XCTAssertFalse(after.contains("\n"), "return left a new line: \(after.debugDescription)")
        XCTAssertTrue(after.hasPrefix("хавсарсан гарын алга") && after.contains("баярлалаа"),
                      "return changed the keywords: \(after.debugDescription)")

        // Fresh launch: the Lab reads the saved keywords.
        app.terminate()
        app.launch()
        app.openKeyboardLab()
        XCTAssertTrue(app.staticTexts["labOutput"].waitForExistence(timeout: 10))
        key(in: app, "emoji").tap()
        key(in: app, "Эможи хайх").tap()
        for letter in ["б", "а", "я", "р", "л", "а", "л", "а", "а"] { key(in: app, letter).tap() }
        let first = app.scrollViews["emoji-results"].keys.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(first.label, "🙏", "the user's keyword should lead the search")
        attach(app, name: "emoji-keywords-2-search")
    }

    /// The introduction scrolls when its features don't fit: here with the
    /// largest text size, its last item is reached by swiping.
    @MainActor
    func testIntroductionScrolls() throws {
        let app = XCUIApplication.monKeyboard()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        app.launch()
        app.tabBars.buttons["Тохиргоо"].tap()
        let intro = app.buttons["Танилцуулга"].firstMatch
        for _ in 0..<8 where !(intro.exists && intro.isHittable) { app.collectionViews.firstMatch.swipeUp() }
        intro.tap()
        let last = app.staticTexts["Нууцлалтай"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertFalse(last.isHittable, "expected the last feature below the fold at this text size")
        for _ in 0..<4 where !last.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(last.isHittable, "the introduction did not scroll to its last feature")
        attach(app, name: "intro-scrolled")
    }

    /// The microphone key: right of the space bar, lit while it listens, and
    /// typing again after. Uses this Mac's microphone; what it hears is not
    /// checked. Needs the model (tools/voice/fetch.sh).
    @MainActor
    func testMicrophoneKey() throws {
        let app = XCUIApplication.monKeyboard()
        // Someone who has the keyboard and has not been asked yet.
        app.resetAuthorizationStatus(for: .microphone)
        app.launch(keyboardIsOn: true, lastSeen: .now - 60)
        let allowMicrophone = app.buttons["Үргэлжлүүлэх"]
        try XCTSkipUnless(allowMicrophone.waitForExistence(timeout: 10), "the model is not in this build")
        app.openKeyboardLab()
        XCTAssertTrue(key(in: app, "зай").waitForExistence(timeout: 10), "keyboard not rendered")
        let microphone = key(in: app, "яриа таних")
        XCTAssertFalse(microphone.exists, "a microphone key that cannot listen")
        attach(app, name: "voice-0-not-allowed")

        app.terminate()
        app.launch(keyboardIsOn: true, lastSeen: .now - 60)
        XCTAssertTrue(allowMicrophone.waitForExistence(timeout: 10))
        allowMicrophone.tap()
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 10), "iOS did not ask")
        question.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(allowMicrophone.waitForNonExistence(timeout: 10), "the card stayed")
        app.openKeyboardLab()
        XCTAssertTrue(microphone.waitForExistence(timeout: 10), "no key though the microphone is allowed")
        XCTAssertEqual(microphone.frame.minX, key(in: app, "зай").frame.maxX, accuracy: 1)
        XCTAssertEqual(microphone.frame.maxX, key(in: app, "буцах").frame.minX, accuracy: 1)
        attach(app, name: "voice-1-key")

        microphone.tap()
        let stop = key(in: app, "яриа таних зогсоох")
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the key did not light up")
        XCTAssertTrue(app.staticTexts["Сонсож байна…"].waitForExistence(timeout: 30), "never started listening")
        attach(app, name: "voice-2-listening")
        stop.tap()
        XCTAssertTrue(microphone.waitForExistence(timeout: 10), "the key stayed lit")

        // Whatever was heard, the keys type again.
        let output = app.staticTexts["labOutput"], before = output.label
        key(in: app, "ө").tap()
        XCTAssertNotEqual(output.label, before)
        attach(app, name: "voice-3-stopped")
    }

    @MainActor
    func testDarkAppearance() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 10))

        app.buttons["Харагдац"].tap()
        XCTAssertTrue(key(in: app, "ө").exists, "keyboard vanished after appearance flip")
        attach(app, name: "6-dark-mode")
        app.buttons["Харагдац"].tap()
    }

    @MainActor
    func testLandscapeLayout() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        // Navigate first: scrolling to the Lab's row is unreliable in landscape.
        app.openKeyboardLab()

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        // Give the rotation animation a beat.
        _ = key(in: app, "ө").waitForExistence(timeout: 5)

        let frame = app.windows.firstMatch.frame
        guard frame.width > frame.height else {
            // iOS 26 simulator intermittently ignores programmatic rotation;
            // landscape metrics are covered by width-driven layout + device QA.
            throw XCTSkip("simulator did not rotate — skipping landscape check")
        }
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 10), "keyboard missing in landscape")

        for letter in ["з", "а"] { key(in: app, letter).tap() }
        XCTAssertEqual(app.staticTexts["labOutput"].label, "За")
        attach(app, name: "7-landscape")
    }

    /// Space-bar cursor mode: holding the finger in an edge seek zone keeps
    /// the caret stepping that way until the finger pulls back or lifts.
    @MainActor
    func testSpaceBarEdgeSeekRunsTheCaretToEitherEnd() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10), "Lab screen missing")
        XCTAssertTrue(key(in: app, "ө").waitForExistence(timeout: 5), "keyboard not rendered")

        for letter in ["с", "а", "й", "н"] { key(in: app, letter).tap() }
        key(in: app, "зай").tap()
        for letter in ["у", "у"] { key(in: app, letter).tap() }
        XCTAssertEqual(output.label, "Сайн уу")

        let space = key(in: app, "зай")
        let y = space.frame.midY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let width = app.frame.width

        // Hold, slide to the left edge, and stay there: the caret runs home.
        space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7,
                   thenDragTo: origin.withOffset(CGVector(dx: 2, dy: y)),
                   withVelocity: .fast,
                   thenHoldForDuration: 1.0)
        key(in: app, "б").tap()
        XCTAssertEqual(output.label.lowercased(), "бсайн уу", "caret did not reach the start")
        // And to the right edge: the caret runs to the end.
        space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7,
                   thenDragTo: origin.withOffset(CGVector(dx: width - 2, dy: y)),
                   withVelocity: .fast,
                   thenHoldForDuration: 1.0)
        key(in: app, "ы").tap()
        XCTAssertEqual(output.label.lowercased(), "бсайн ууы", "caret did not reach the end")
        attach(app, name: "17-cursor-edge-seek")
    }

    /// Hold a key until its strip opens, then slide this many options along it.
    private func holdAndSlide(_ key: XCUIElement, options: Int) {
        let middle = key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let step = key.frame.width - 2
        middle.press(forDuration: 0.7,
                     thenDragTo: middle.withOffset(CGVector(dx: CGFloat(options) * step, dy: 0)),
                     withVelocity: .slow, thenHoldForDuration: 0.1)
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

extension XCUIApplication {
    /// The app, launched past the first-run welcome screen.
    static func monKeyboard() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]
        return app
    }

    /// Launch as if the keyboard were in Settings' list, or not, and had last
    /// opened with Full Access at `lastSeen`.
    func launch(keyboardIsOn: Bool, lastSeen: Date? = nil) {
        let own = launchArguments
        launchArguments += ["-AppleKeyboards", keyboardIsOn ? "(\"com.oneline.mongolian.keyboard\")" : "(\"en_US\")",
                            "-status.keyboardLastSeen", "\(Int(lastSeen?.timeIntervalSince1970 ?? 0))"]
        launch()
        launchArguments = own
    }

    /// The in-app keyboard (the simulator cannot run the real extension).
    func openKeyboardLab() {
        openDeveloperSettings()
        buttons["Keyboard Lab"].firstMatch.tap()
    }

    func openDeveloperSettings() {
        tabBars.buttons["Тохиргоо"].tap()
        // Last row of the list, below the fold on smaller screens.
        let developer = buttons["Хөгжүүлэгч"].firstMatch
        for _ in 0..<5 where !(developer.exists && developer.isHittable) {
            collectionViews.firstMatch.swipeUp()
        }
        developer.tap()
    }
}
