import XCTest

/// Regression: presses in the gaps between keys must always resolve to the
/// nearest key (cross-gap between н/г/х/р, row gaps, column gaps).
final class GapPressUITests: XCTestCase {

    @MainActor
    func testGapPressesRegister() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Keyboard Lab"].firstMatch.tap()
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
}
