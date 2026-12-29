import XCTest

/// Regression: presses in the gaps between keys must always resolve to the
/// nearest key (cross-gap between н/г/х/р, row gaps, column gaps).
final class GapPressUITests: XCTestCase {

    @MainActor
    func testGapPressesRegister() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))

        let n = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'н'")).firstMatch
        let g = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'г'")).firstMatch
        let x = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'х'")).firstMatch
        XCTAssertTrue(n.waitForExistence(timeout: 5))

        // Dead center of the cross-gap between н, г (row 1) and х, р (row 2).
        let crossX = (n.frame.maxX + g.frame.minX) / 2
        let crossY = (n.frame.maxY + x.frame.minY) / 2
        let window = app.windows.firstMatch
        func tapAt(_ px: CGFloat, _ py: CGFloat) {
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: px, dy: py))
                .tap()
        }

        // 1) cross-gap between four keys
        tapAt(crossX, crossY)
        // 2) horizontal gap between н and г
        tapAt(crossX, n.frame.midY)
        // 3) vertical gap between н and х
        tapAt(n.frame.midX, crossY)

        let typed = output.label.trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(typed.count, 3, "gap presses lost: got '\(typed)'")
    }

    @MainActor
    func testSpaceBarEdgesTypeSpace() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))

        let space = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'зай'")).firstMatch
        XCTAssertTrue(space.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch

        // A letter first, then presses just inside both space-bar edges.
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'а'")).firstMatch.tap()
        for x in [space.frame.minX + 4, space.frame.maxX - 4] {
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: x, dy: space.frame.midY))
                .tap()
        }
        // Both edge presses registering as SPACE yields "А" + two spaces.
        // (Not a full stop: XCUITest's two taps are slower than the 0.25 s
        // double-tap window, and two slow spaces are two spaces.)
        XCTAssertEqual(output.label, "А  ", "space edges misrouted: '\(output.label)'")
        // And the letters layer must still be up (123 would mean layer switch).
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'ө'")).firstMatch.exists,
            "left space edge switched layers")
    }

    // MARK: - TEMPORARY recording, to be removed before merging

    private func now() -> Double { Date().timeIntervalSince1970 }

    /// One line of facts about a step, with the time it began and ended, and
    /// with `shot` a picture of the whole screen. Both stay in the result.
    @MainActor
    private func record(
        _ step: Int, since began: Double, _ note: String, into log: inout [String], shot: Bool = true
    ) {
        let ended = now()
        if shot {
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
            picture.name = String(format: "rec-%02d", step)
            picture.lifetime = .keepAlways
            add(picture)
        }
        log.append(String(format: "%02d\t%.3f\t%.3f\t", step, began, ended) + note)
    }

    /// The log so far. Kept more than once in a test: the longest is the last.
    @MainActor
    private func keep(_ log: [String]) {
        let text = XCTAttachment(string: log.joined(separator: "\n"))
        text.name = "rec-log"
        text.lifetime = .keepAlways
        add(text)
    }

    /// A Mongolian sentence on our keyboard, each space tapped low: around
    /// our keyboard's edge, where the bottom of the system's space bar is.
    @MainActor
    func testRecordOurKeyboard() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 30))
        func key(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        let space = key("зай")
        XCTAssertTrue(space.waitForExistence(timeout: 10))
        let bar = space.frame
        let edge = bar.maxY
        var log = ["ours\tscreen=\(app.frame.width)x\(app.frame.height)\tedge=\(edge)"]
        for label in ["ү", "й", "я", "м", "123", "зай", "буцах"] {
            let element = key(label)
            guard element.exists else { continue }
            let frame = element.frame
            log.append("key\t\(label)\t\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
        }
        var step = 0
        record(step, since: now(), "start", into: &log)

        let words = ["би", "өнөөдөр", "гэртээ", "ном", "уншиж", "сууж", "байна"]
        // From the keyboard's edge, down the screen: three land on the bar,
        // three under the edge.
        let offsets: [CGFloat] = [-8, 2, -4, 7, -1, 12]
        // And not all in one place along the bar.
        let across: [CGFloat] = [-34, 22, -10, 40, 4, -24]
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for (index, word) in words.enumerated() {
            for letter in word {
                let letterKey = key(String(letter))
                let at = letterKey.frame
                let began = now()
                letterKey.tap()
                step += 1
                record(step, since: began, "key\t\(at.midX),\(at.midY)\t\(letter)\t\(output.label)",
                       into: &log, shot: false)
            }
            guard index < offsets.count else { break }
            let x = bar.midX + across[index]
            let y = edge + offsets[index]
            let began = now()
            origin.withOffset(CGVector(dx: x, dy: y)).tap()
            step += 1
            record(step, since: began, "space\t\(x),\(y)\t\(offsets[index])\t\(output.label)", into: &log)
            keep(log)
        }
        // An ordinary space, in the middle of the bar, ends the sentence.
        let began = now()
        origin.withOffset(CGVector(dx: bar.midX, dy: bar.midY)).tap()
        step += 1
        record(step, since: began, "space\t\(bar.midX),\(bar.midY)\tmiddle\t\(output.label)", into: &log)
        keep(log)
        XCTFail("On purpose: Xcode keeps its screen recording of a test that failed.")
    }

    /// The system keyboard that is up: where its keys are, then a ladder of
    /// taps from inside its space bar to well under it, to see how far down a
    /// tap still types a space.
    @MainActor
    private func probeSystemKeyboard(
        _ name: String, in app: XCUIApplication, typingInto field: XCUIElement, notes: [String] = []
    ) throws {
        var log = ["system\tname=\(name)\tscreen=\(app.frame.width)x\(app.frame.height)"] + notes
        var keys: [(label: String, frame: CGRect)] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let frame = node.frame
            if !node.label.isEmpty || node.elementType == .keyboard {
                log.append("node\t\(node.elementType.rawValue)\t\(node.label)\t"
                           + "\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
            }
            if node.elementType == .key || node.elementType == .button, frame.width > 0 {
                keys.append((node.label, frame))
            }
            for child in node.children { walk(child) }
        }
        walk(try app.keyboards.firstMatch.snapshot())
        var step = 0
        record(step, since: now(), "start", into: &log)
        keep(log)
        // The space bar is the widest key of the lowest row; any key of the
        // top row types a letter.
        let tops = keys.map { $0.frame.minY }
        guard let lowest = tops.max(), let highest = tops.min(),
              let bar = keys.filter({ abs($0.frame.minY - lowest) < 1 })
                  .max(by: { $0.frame.width < $1.frame.width })?.frame,
              let letter = keys.first(where: { abs($0.frame.minY - highest) < 1 && $0.label.count == 1 })?.frame
        else {
            XCTFail("no keys on the system keyboard")
            return
        }
        log.append("bar\t\(bar.minX),\(bar.minY),\(bar.width),\(bar.height)")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for y in stride(from: bar.maxY - 30, through: bar.maxY + 30, by: 4) {
            origin.withOffset(CGVector(dx: letter.midX, dy: letter.midY)).tap()
            let before = field.value as? String ?? ""
            let began = now()
            origin.withOffset(CGVector(dx: bar.midX, dy: y)).tap()
            let after = field.value as? String ?? ""
            let typed = after.count > before.count && after.hasSuffix(" ")
            step += 1
            record(step, since: began, "space\t\(bar.midX),\(y)\t\(typed ? "SPACE" : "nothing")\t\(after)",
                   into: &log, shot: step % 5 == 0)
        }
        keep(log)
    }

    @MainActor
    func testRecordSystem1US() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        try probeSystemKeyboard("US", in: app, typingInto: field)
    }

    /// The system's own Mongolian keyboard, added in Settings first.
    @MainActor
    func testRecordSystem2Mongolian() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.terminate()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        func tapRow(_ label: String, swipes limit: Int) -> Bool {
            let element = settings.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
            var swipes = 0
            while !element.waitForExistence(timeout: swipes == 0 ? 5 : 1), swipes < limit {
                settings.swipeUp()
                swipes += 1
            }
            guard element.exists else { return false }
            element.tap()
            return true
        }
        var notes: [String] = []
        let rows = [("General", 6), ("Keyboard", 6), ("Keyboards,", 6), ("Add New Keyboard", 6), ("Mongolian", 40)]
        for (label, limit) in rows {
            let found = tapRow(label, swipes: limit)
            notes.append("row\t\(label)\t\(found)")
            guard found else {
                record(90, since: now(), "settings", into: &notes)
                keep(notes)
                XCTFail("Settings row not found: \(label)")
                return
            }
        }
        Thread.sleep(forTimeInterval: 2)
        record(90, since: now(), "settings", into: &notes)

        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        let cyrillic = app.keyboards.keys.matching(NSPredicate(format: "label ==[c] %@", "ф")).firstMatch
        let globe = app.buttons["Next keyboard"]
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var switches = 0
        while !cyrillic.exists, switches < 4 {
            if globe.exists {
                globe.tap()
            } else {
                // Where the dock's left button is on a phone without a home button.
                origin.withOffset(CGVector(dx: 42, dy: app.frame.height - 41)).tap()
            }
            switches += 1
            Thread.sleep(forTimeInterval: 1.5)
        }
        notes.append("switches\t\(switches)\tglobe=\(globe.exists)\tcyrillic=\(cyrillic.exists)")
        guard cyrillic.exists else {
            record(91, since: now(), "no Mongolian keyboard", into: &notes)
            keep(notes)
            XCTFail("the system's Mongolian keyboard did not come up")
            return
        }
        try probeSystemKeyboard("Mongolian", in: app, typingInto: field, notes: notes)
    }
}
