import Foundation

/// How far above the keyboard's bottom edge the last row's keycaps are drawn.
///
/// iOS cuts a third-party keyboard off at the bottom of the space bar, and
/// thumbs trained on the system's bar land right on that edge or under it. A
/// bar drawn higher, with a gap below, asks the eye to aim higher. Only the
/// drawing moves: the gap still types a space, the rows change hands where
/// they did, and the letters stay put.
public enum SpaceBarLift: String, CaseIterable, Sendable {
    /// The keycaps stand on the edge, as tall as the letters.
    case none
    case raised
    case high

    /// Space left under the keycaps.
    public var gapBelow: Double {
        switch self {
        case .none: 0
        case .raised: 8
        case .high: 12
        }
    }

    /// How much closer the keycaps' tops come to the row above. What the gap
    /// takes beyond this comes off the keycaps' height.
    public var rise: Double { self == .none ? 0 : 4 }
}
