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
    /// How far below its drawn row a tap still belongs to that row, on phones
    /// where iOS ends our window above the place the system's last row would
    /// reach. Our rows are drawn that much higher than the system's; the
    /// boundaries between them stay where fingers learned them.
    public var rowTouchShift: CGFloat = 0
    /// iOS ends our window inside the system's space bar (iPhones without a
    /// home button, portrait), so drawing ours higher can help (SpaceBarLift).
    public var losesLowSpaceTaps = false
    /// Key-press balloons show on iPhone-class widths only, like the system.
    public var showsKeyPopups: Bool { rowHeight < 60 }

    public var keyboardHeight: CGFloat {
        suggestionBarHeight + 2 + 4 * rowHeight + 3 * rowGap + bottomInset
    }

    /// The emoji panel (and emoji search) stand taller than the letters, as
    /// on iOS, whose panel measures 316.7 pt (its letters 256.7). On iPhone
    /// portrait ours is the same 317 (owner-approved 2026-11-03): 74 pt over
    /// our 243 pt keyboard, and the same step up on the larger phones.
    /// Landscape has no room for that, so it grows less.
    public var emojiPanelHeight: CGFloat {
        keyboardHeight + (rowHeight < 60 && suggestionBarHeight == 36 ? 74 : 30)
    }

    /// The sizes for a keyboard this wide on `screen`.
    @MainActor
    public static func forWidth(_ width: CGFloat, on screen: UIScreen?) -> KeyboardMetrics {
        // The longer side: during a rotation the bounds are still the old ones.
        forWidth(width, screenLength: screen.map { max($0.bounds.width, $0.bounds.height) },
                 nativeScale: screen?.nativeScale ?? 3)
    }

    /// SE, 11 Pro and 13 mini are all 375 pt wide, each with its own keys.
    /// - Parameters:
    ///   - screenLength: the longer side of the screen. Unknown, the phone is
    ///     taken for one with a home button.
    ///   - nativeScale: panel pixels per point; the mini's is under its scale.
    public static func forWidth(
        _ width: CGFloat, screenLength: CGFloat? = nil, nativeScale: CGFloat = 3
    ) -> KeyboardMetrics {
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
            // iPhone portrait, measured against the system Mongolian keyboard
            // in the same host (owner screenshots, iPhone 15 Pro, 2026-11-03;
            // every width in the iOS 27.2 simulator, 2026-12-23): 6 pt
            // between keys, 11 pt between rows, 6.5 pt side margins. The
            // 36 pt bar is the system predictive bar's height; the system
            // Mongolian keyboard has none, so the bar is all the height we add.
            let keys = portraitKeys(width: width, screenLength: screenLength, nativeScale: nativeScale)
            return KeyboardMetrics(
                rowHeight: keys.height, horizontalInset: 6.5, keyGap: 6, rowGap: 11,
                suggestionBarHeight: 36, bottomInset: keys.bottomInset, rowTouchShift: keys.touchShift,
                losesLowSpaceTaps: hasHomeIndicator(screenLength)
            )
        }
    }

    /// iPad windows can be as narrow as a phone; their screens are taller.
    private static func hasHomeIndicator(_ screenLength: CGFloat?) -> Bool {
        screenLength.map { (800..<1000).contains($0) } ?? false
    }

    /// Key height and vertical placement per phone. On phones without a home
    /// button iOS ends our window 75 pt above the bottom of the screen and
    /// takes the touches below it, wherever the system's own keys would be.
    private static func portraitKeys(
        width: CGFloat, screenLength: CGFloat?, nativeScale: CGFloat
    ) -> (height: CGFloat, bottomInset: CGFloat, touchShift: CGFloat) {
        guard hasHomeIndicator(screenLength) else { return (43, 0, 0) }
        switch width {
        case 410...:
            // 11, Air, Plus, Pro Max (414–440): 45 pt keys, the last row 7 pt
            // above our edge. All four rows sit exactly on the system's.
            return (45, 7, 0)
        case 370..<385 where nativeScale < 3:
            // 12 and 13 mini (375): the larger phones' keys. The system's last
            // row ends 4 pt below our edge, so ours sits flush on it, 4 pt high.
            return (45, 0, 4)
        case 370..<410:
            // 11 Pro, 12–17, Pro (375–402): 43 pt keys, 4 pt high as well.
            return (43, 0, 4)
        default:
            return (43, 0, 0)
        }
    }
}

#endif
