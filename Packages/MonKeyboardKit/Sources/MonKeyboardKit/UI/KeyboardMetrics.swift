#if canImport(UIKit)
import UIKit

/// Geometry for the keyboard, derived from the container width — never from
/// the device — so Split View, floating keyboards, landscape, and iPad all
/// fall out of the same code path.
public struct KeyboardMetrics {
    public let rowHeight: CGFloat
    public let horizontalInset: CGFloat
    public let keyGap: CGFloat
    public let rowGap: CGFloat
    public let suggestionBarHeight: CGFloat
    /// Key-press balloons show on iPhone-class widths only, like the system.
    public var showsKeyPopups: Bool { rowHeight < 60 }

    public var keyboardHeight: CGFloat {
        suggestionBarHeight + 4 * rowHeight + 3 * rowGap + 8
    }

    public static func forWidth(_ width: CGFloat) -> KeyboardMetrics {
        if width >= 768 {
            // iPad-class width (full refinement lands in v1.1)
            return KeyboardMetrics(
                rowHeight: 62, horizontalInset: 6, keyGap: 8, rowGap: 9,
                suggestionBarHeight: 48
            )
        } else if width >= 568 {
            // iPhone landscape / narrow Split View
            return KeyboardMetrics(
                rowHeight: 40, horizontalInset: 3, keyGap: 5, rowGap: 8,
                suggestionBarHeight: 40
            )
        } else {
            // iPhone portrait. Measured on device: our window is exactly this
            // tall in every host (safe area 0, window == bounds, origin y0) —
            // the Liquid Glass container's padding is drawn by the host around
            // our whole view, invisibly. The bar stays 36pt to hold the total
            // keyboard height at the system's; the pill that used to crop
            // against the top is fixed by centering it in the bar (see
            // SuggestionBarView), not by growing the bar — which would make us
            // taller than the system keyboard.
            return KeyboardMetrics(
                rowHeight: 42, horizontalInset: 7.5, keyGap: 5.5, rowGap: 12,
                suggestionBarHeight: 36
            )
        }
    }
}

#endif
