import CoreGraphics

/// Space-bar cursor mode as a joystick (rate control): where the finger sits
/// relative to the point the hold began sets the caret's *speed*, and which
/// side it is on sets the direction. Moving back toward the anchor only slows
/// the caret — it never reverses until the finger crosses over — so a
/// correcting pull-back can't fling the caret the other way, the conflict the
/// old drag-plus-edge-seek model had.
///
/// Glass has no spring to centre the finger, so the model supplies the
/// missing precision itself:
/// - a dead zone around the anchor where the caret rests,
/// - an immediate first step on leaving it (arrow-key style), so a nudge out
///   and back is exactly ±1,
/// - a quadratic speed curve: stoppable near the anchor, steep toward the
///   edge.
///
/// Full speed is reached at each edge of the keyboard, so each side's ramp
/// spans the room that side actually has.
public struct CursorJoystick {
    /// Half-width of the rest zone around the anchor, in points.
    public var deadZone: CGFloat = 10
    /// Characters per second just outside the dead zone.
    public var minSpeed: CGFloat = 4
    /// Characters per second with the finger at the edge.
    public var maxSpeed: CGFloat = 80
    /// Shape of the ramp between them; 2 puts a third of the reach at ~12/s
    /// and halfway at 23/s. (Build 123's 2→40/s cubic felt far too slow.)
    public var exponent: CGFloat = 2

    public let anchor: CGFloat
    private let width: CGFloat
    private var finger: CGFloat
    /// −1, 0 (resting in the dead zone) or +1.
    public private(set) var direction = 0
    /// Fractional characters owed between ticks.
    private var carry: CGFloat = 0

    public init(anchor: CGFloat, width: CGFloat) {
        self.anchor = anchor
        self.width = width
        self.finger = anchor
    }

    /// Unsigned speed, characters per second, with the finger at `x`.
    public func speed(at x: CGFloat) -> CGFloat {
        let distance = abs(x - anchor)
        guard distance > deadZone else { return 0 }
        let reach = x < anchor ? anchor : width - anchor
        let span = max(reach - deadZone, 1)
        let t = min((distance - deadZone) / span, 1)
        return minSpeed + (maxSpeed - minSpeed) * pow(t, exponent)
    }

    /// Normalised position along this side's ramp, 0 at the dead zone's
    /// edge to 1 at the keyboard's edge — for the on-screen indicator.
    public func level(at x: CGFloat) -> CGFloat {
        let distance = abs(x - anchor)
        guard distance > deadZone else { return 0 }
        let reach = x < anchor ? anchor : width - anchor
        return min((distance - deadZone) / max(reach - deadZone, 1), 1)
    }

    public struct Change: Equatable {
        /// Characters to move right now (the immediate first step).
        public var steps = 0
        /// The finger came back to rest in the dead zone.
        public var stopped = false
    }

    /// The finger moved to `x`.
    public mutating func moveFinger(to x: CGFloat) -> Change {
        finger = x
        let offset = x - anchor
        let side = abs(offset) <= deadZone ? 0 : (offset < 0 ? -1 : 1)
        guard side != direction else { return Change() }
        let wasMoving = direction != 0
        direction = side
        carry = 0
        if side == 0 { return Change(stopped: wasMoving) }
        return Change(steps: side)
    }

    /// Time passed; returns the signed characters to move for it.
    public mutating func advance(by interval: CGFloat) -> Int {
        guard direction != 0, interval > 0 else { return 0 }
        carry += speed(at: finger) * interval
        let whole = carry.rounded(.down)
        carry -= whole
        return direction * Int(whole)
    }
}
