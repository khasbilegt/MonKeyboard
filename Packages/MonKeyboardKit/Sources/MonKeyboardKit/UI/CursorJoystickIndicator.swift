#if canImport(UIKit)
import UIKit

/// What cursor mode draws over the blanked keys: a dot where the hold began
/// (the joystick's centre, which glass can't let the finger feel) and a bar
/// from it to the finger that firms up as the speed rises.
///
/// Never takes touches and sits above the veil, like the swipe trail.
final class CursorJoystickIndicator: UIView {
    private let dot = UIView()
    private let bar = UIView()
    private static let dotSize: CGFloat = 8
    private static let barHeight: CGFloat = 4

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        for view in [bar, dot] {
            view.backgroundColor = .label
            addSubview(view)
        }
        dot.layer.cornerRadius = Self.dotSize / 2
        bar.layer.cornerRadius = Self.barHeight / 2
        dot.alpha = 0.45
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Anchor and finger in this view's coordinates; `level` 0…1 along the
    /// ramp (0 = resting in the dead zone).
    func show(anchor: CGPoint, fingerX: CGFloat, level: CGFloat) {
        dot.frame = CGRect(
            x: anchor.x - Self.dotSize / 2, y: anchor.y - Self.dotSize / 2,
            width: Self.dotSize, height: Self.dotSize
        )
        let lo = min(anchor.x, fingerX), hi = max(anchor.x, fingerX)
        bar.frame = CGRect(
            x: lo, y: anchor.y - Self.barHeight / 2,
            width: hi - lo, height: Self.barHeight
        )
        bar.alpha = level > 0 ? 0.2 + 0.4 * level : 0
    }
}
#endif
