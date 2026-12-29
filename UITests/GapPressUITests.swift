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

    /// TEMPORARY PROBE, to be removed before merging: reports where the system
    /// keyboard's keys are. It fails on purpose, since failure messages are
    /// what a CI log keeps.
    @MainActor
    func testProbeSystemKeyboardFrames() throws {
        let app = XCUIApplication.monKeyboard()
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "PROBE no text field")
        field.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10), "PROBE no system keyboard")
        Thread.sleep(forTimeInterval: 2)
        var found: [String] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let f = node.frame
            if !node.label.isEmpty || node.elementType == .keyboard {
                found.append("\(node.elementType.rawValue)[\(node.label)]"
                             + String(format: "%.1f,%.1f,%.1fx%.1f", f.minX, f.minY, f.width, f.height))
            }
            for child in node.children { walk(child) }
        }
        walk(try keyboard.snapshot())
        let screen = app.frame
        XCTFail("PROBE screen \(screen.width)x\(screen.height) nodes \(found.count)")
        for start in stride(from: 0, to: found.count, by: 8) {
            XCTFail("PROBE " + found[start..<min(start + 8, found.count)].joined(separator: " ; "))
        }
    }
}
