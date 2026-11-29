#if canImport(UIKit)
import Testing
import UIKit
@testable import MonKeyboardKit

/// Every keycap stays inside the side margins, on every layer and width.
/// UIKit, so this suite runs in the iOS simulator only (see
/// EmojiSearchLayoutTests for the command).
@MainActor
@Suite struct KeyboardRowLayoutTests {

    /// Regression, build 174: the punctuation row's widths summed to
    /// 10.000000000000002 units, outranked the 10-key digit rows as the
    /// widest row, and its fewer gaps pushed 1 and 0 (and [ and =) past the
    /// screen edges with no margin.
    @Test(arguments: [Layer.letters, .numbers, .symbols], [CGFloat(375), 393, 402, 430])
    func keycapsStayInsideTheMargins(layer: Layer, width: CGFloat) {
        let keyboard = KeyboardView(frame: CGRect(x: 0, y: 0, width: width, height: 300))
        keyboard.update(layer: layer, shift: .lowercase)
        keyboard.layoutIfNeeded()
        let inset = KeyboardMetrics.forWidth(width).horizontalInset
        let caps = keyboard.subviews.compactMap { $0 as? KeyView }
            .map { $0.frame.inset(by: $0.visualInsets) }
        #expect(!caps.isEmpty)
        let minX = caps.map(\.minX).min()!
        let maxX = caps.map(\.maxX).max()!
        #expect(abs(minX - inset) < 0.5, "\(layer) @\(width): left edge \(minX), margin \(inset)")
        #expect(abs(maxX - (width - inset)) < 0.5, "\(layer) @\(width): right edge \(maxX), margin \(width - inset)")
    }
}
#endif
