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
        suggestionBarHeight + 4 * rowHeight + 3 * rowGap + 10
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
            // iPhone portrait
            return KeyboardMetrics(
                rowHeight: 45, horizontalInset: 3, keyGap: 6, rowGap: 11,
                suggestionBarHeight: 48
            )
        }
    }
}

#endif
