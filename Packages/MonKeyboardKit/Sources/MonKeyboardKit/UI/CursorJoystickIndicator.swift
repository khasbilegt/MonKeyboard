#if canImport(UIKit)
import UIKit

/// What cursor mode draws on the blanked space bar: a dot where the hold
/// began (the joystick's centre, which glass can't let the finger feel) and
/// a bar from it to the finger that firms up as the speed rises. Blue, so it
/// reads beside the thumb (grey went unnoticed in build 123), and on the
/// space bar's own line (halfway up the keys drew too much attention in 124).
///
/// Never takes touches and sits above the veil, like the swipe trail.
final class CursorJoystickIndicator: UIView {
    private let dot = UIView()
    private let bar = UIView()
    private static let dotSize: CGFloat = 12
    private static let barHeight: CGFloat = 6

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        for view in [bar, dot] {
            view.backgroundColor = .systemBlue
            addSubview(view)
        }
        dot.layer.cornerRadius = Self.dotSize / 2
        bar.layer.cornerRadius = Self.barHeight / 2
        dot.alpha = 0.9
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
        bar.alpha = level > 0 ? 0.45 + 0.5 * level : 0
    }
}
#endif
