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
    /// Space under the last row of keys.
    public var bottomInset: CGFloat = 6
    /// Key-press balloons show on iPhone-class widths only, like the system.
    public var showsKeyPopups: Bool { rowHeight < 60 }

    public var keyboardHeight: CGFloat {
        suggestionBarHeight + 2 + 4 * rowHeight + 3 * rowGap + bottomInset
    }

    /// The emoji panel (and emoji search) stand taller than the letters, as
    /// on iOS, whose panel measures 316.7 pt (its letters 256.7). On iPhone
    /// portrait ours is the same 317 (owner-approved 2026-11-03): 74 pt over
    /// our 243 pt keyboard. Landscape has no room for that, so it grows less.
    public var emojiPanelHeight: CGFloat {
        rowHeight < 60 && suggestionBarHeight == 36 ? 317 : keyboardHeight + 30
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
            // iPhone portrait. Keys measured against the system Mongolian
            // keyboard in the same host (owner screenshots, iPhone 15 Pro,
            // 2026-11-03): 43 pt keys, 11 pt between rows, 6 pt between keys,
            // 6.5 pt side margins. The system's last row ends below our
            // window's bottom edge, so ours sits flush on it (no bottom
            // inset) — the closest an extension can get. The 36 pt bar is
            // the system predictive bar's height; the system Mongolian
            // keyboard has none, so the bar is all the height we add.
            return KeyboardMetrics(
                rowHeight: 43, horizontalInset: 6.5, keyGap: 6, rowGap: 11,
                suggestionBarHeight: 36, bottomInset: 0
            )
        }
    }
}

#endif
