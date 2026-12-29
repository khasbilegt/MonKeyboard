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

    /// A screenshot of the whole screen and one line of facts about it, both
    /// kept in the result bundle.
    @MainActor
    private func record(_ step: Int, _ note: String, into log: inout [String]) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot(), quality: .original)
        shot.name = String(format: "rec-%02d", step)
        shot.lifetime = .keepAlways
        add(shot)
        log.append(String(format: "%02d", step) + "\t" + note)
    }

    @MainActor
    private func keep(_ log: [String]) {
        let text = XCTAttachment(string: log.joined(separator: "\n"))
        text.name = "rec-log"
        text.lifetime = .keepAlways
        add(text)
    }

    /// A Mongolian sentence on our keyboard, each space tapped low: around
    /// the bottom of the system's space bar, which on this phone ends 4 pt
    /// under our keyboard's edge.
    @MainActor
    func testRecordOurKeyboard() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        app.openKeyboardLab()
        let output = app.staticTexts["labOutput"]
        XCTAssertTrue(output.waitForExistence(timeout: 10))
        func key(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        let space = key("зай")
        XCTAssertTrue(space.waitForExistence(timeout: 5))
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
        record(step, "start", into: &log)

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
                letterKey.tap()
                step += 1
                record(step, "key\t\(at.midX),\(at.midY)\t\(letter)\t\(output.label)", into: &log)
            }
            guard index < offsets.count else { break }
            let x = bar.midX + across[index]
            let y = edge + offsets[index]
            origin.withOffset(CGVector(dx: x, dy: y)).tap()
            step += 1
            record(step, "space\t\(x),\(y)\t\(offsets[index])\t\(output.label)", into: &log)
        }
        // An ordinary space, in the middle of the bar, ends the sentence.
        origin.withOffset(CGVector(dx: bar.midX, dy: bar.midY)).tap()
        step += 1
        record(step, "space\t\(bar.midX),\(bar.midY)\tmiddle\t\(output.label)", into: &log)
        keep(log)
    }

    /// The system keyboard taking the same kind of taps: a ladder of them
    /// from inside its space bar to well under it, to see how far down a tap
    /// still types a space.
    @MainActor
    func testRecordSystemKeyboard() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)

        var log = ["system\tscreen=\(app.frame.width)x\(app.frame.height)"]
        var spaceFrame: CGRect?
        func walk(_ node: any XCUIElementSnapshot) {
            let frame = node.frame
            if !node.label.isEmpty || node.elementType == .keyboard {
                log.append("node\t\(node.elementType.rawValue)\t\(node.label)\t"
                           + "\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
            }
            if node.label.lowercased() == "space" { spaceFrame = frame }
            for child in node.children { walk(child) }
        }
        walk(try keyboard.snapshot())
        var step = 0
        record(step, "start", into: &log)
        guard let bar = spaceFrame else {
            keep(log)
            XCTFail("no space key on the system keyboard")
            return
        }

        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                     "eleven", "twelve", "thirteen", "fourteen"]
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for (index, offset) in stride(from: CGFloat(-12), through: 27, by: 3).enumerated() {
            field.typeText(words[index])
            let before = field.value as? String ?? ""
            let y = bar.maxY + offset
            origin.withOffset(CGVector(dx: bar.midX, dy: y)).tap()
            let after = field.value as? String ?? ""
            let typed = after.count > before.count && after.hasSuffix(" ")
            step += 1
            record(step, "space\t\(bar.midX),\(y)\t\(offset)\t\(typed ? "SPACE" : "nothing")\t\(after)", into: &log)
        }
        keep(log)
    }
}
