import CoreGraphics
import Foundation

/// Space-bar cursor mode's pointer acceleration: how many characters a stretch
/// of finger travel is worth, by how fast the finger is moving. A slow drag is
/// 1:1 — one character per `stride` points, so placing the caret between two
/// letters stays exact — and a quick flick is amplified, up to `maxGain`×, so
/// long text is crossed in one stroke. The same distance moved slowly or
/// quickly lands in different places, as on a laptop trackpad.
///
/// Speed is smoothed over the last ~`smoothing` seconds: per-event speeds at
/// 120 Hz are noisy enough that an unsmoothed gain would flicker mid-drag.
public struct CursorAcceleration {
    /// Points of travel per character at 1× gain.
    public var stride: CGFloat = 9
    /// At or below this finger speed (pt/s) the gain is exactly 1.
    public var slowSpeed: CGFloat = 180
    /// At or above this finger speed (pt/s) the gain is `maxGain`.
    public var fastSpeed: CGFloat = 1100
    public var maxGain: CGFloat = 5
    /// Time constant of the speed smoothing, in seconds.
    public var smoothing: TimeInterval = 0.05

    /// Smoothed finger speed, pt/s.
    public private(set) var speed: CGFloat = 0

    public init() {}

    /// Forget the previous drag: every cursor mode starts from rest.
    public mutating func reset() {
        speed = 0
    }

    /// Gain for a finger speed: 1 when slow, `maxGain` when fast, eased in
    /// between so there is no step to feel.
    public func gain(atSpeed speed: CGFloat) -> CGFloat {
        let t = min(max((speed - slowSpeed) / (fastSpeed - slowSpeed), 0), 1)
        let eased = t * t * (3 - 2 * t)
        return 1 + (maxGain - 1) * eased
    }

    /// Characters (fractional, signed) that `travel` points of horizontal
    /// movement, taken over `interval` seconds, are worth.
    public mutating func characters(forTravel travel: CGFloat, over interval: TimeInterval) -> CGFloat {
        let dt = max(interval, 0.001)
        let instant = abs(travel) / CGFloat(dt)
        let alpha = CGFloat(1 - exp(-dt / smoothing))
        speed += (instant - speed) * alpha
        return travel * gain(atSpeed: speed) / stride
    }
}
