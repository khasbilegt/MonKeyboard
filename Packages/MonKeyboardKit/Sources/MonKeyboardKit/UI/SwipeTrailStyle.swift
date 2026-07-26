import CoreGraphics
import Foundation

/// Look of the swipe trail, exposed so it can be tuned on-device from Settings
/// rather than by rebuilding. The defaults here are the shipping values; once a
/// combination is settled, these constants are what to change.
public struct SwipeTrailStyle: Equatable, Sendable {
    /// Stroke width at the finger, in points — about half a key, so the letter
    /// being swiped over stays readable either side of the stroke.
    public var headWidth: CGFloat = 16
    /// Stroke width at the far end of the tail.
    public var tailWidth: CGFloat = 2
    /// Opacity at the finger and at the far end of the tail.
    public var headAlpha: CGFloat = 0.3
    public var tailAlpha: CGFloat = 0.04
    /// How long a point stays part of the trail. Longer leaves a ribbon behind
    /// slow drags; shorter reads as a quick flick. Kept short, system-keyboard
    /// style — a long-lived trail read as a smear rather than a comet tail.
    public var lifetime: CFTimeInterval = 0.35
    /// How long the trail takes to retract into the finger once it lifts.
    public var fadeDuration: CFTimeInterval = 0.18
    /// Shape of that retraction, as an exponent on its progress. 1 closes the
    /// trail at a constant rate; below 1 the tail leaves at once and eases into
    /// the finger, which is what stops the lift reading as a lag before
    /// anything moves. Above 1 hangs first, then snaps.
    public var retractionCurve: CGFloat = 0.6

    public init() {}

    /// Bounds for the tuning sliders, and a reminder of the sane range.
    public enum Limits {
        public static let headWidth: ClosedRange<Double> = 2...70
        public static let tailWidth: ClosedRange<Double> = 0.5...40
        public static let alpha: ClosedRange<Double> = 0.0...1.0
        public static let lifetime: ClosedRange<Double> = 0.1...4.0
        public static let fadeDuration: ClosedRange<Double> = 0.05...2.0
        /// Kept clear of zero — a zero exponent retracts the whole trail in one
        /// frame.
        public static let retractionCurve: ClosedRange<Double> = 0.2...3.0
    }

    public enum Keys {
        public static let headWidth = "settings.swipeTrail.headWidth"
        public static let tailWidth = "settings.swipeTrail.tailWidth"
        public static let headAlpha = "settings.swipeTrail.headAlpha"
        public static let tailAlpha = "settings.swipeTrail.tailAlpha"
        public static let lifetime = "settings.swipeTrail.lifetime"
        public static let fadeDuration = "settings.swipeTrail.fadeDuration"
        public static let retractionCurve = "settings.swipeTrail.retractionCurve"

        static let all = [headWidth, tailWidth, headAlpha, tailAlpha,
                          lifetime, fadeDuration, retractionCurve]
        static let revision = "settings.swipeTrail.revision"
    }

    /// Bumped whenever the defaults above change.
    private static let revision = 2

    /// Drop tuning saved before the current defaults, so a new shipping value
    /// actually reaches a device that has been through the sliders — a stored
    /// value wins over a default forever otherwise. Idempotent; call before
    /// `load(from:)`.
    public static func adoptCurrentDefaults(in defaults: UserDefaults?) {
        guard let defaults, defaults.integer(forKey: Keys.revision) < revision
        else { return }
        for key in Keys.all { defaults.removeObject(forKey: key) }
        defaults.set(revision, forKey: Keys.revision)
    }

    /// Read from shared defaults; a missing key keeps the default above.
    public static func load(from defaults: UserDefaults?) -> SwipeTrailStyle {
        var style = SwipeTrailStyle()
        guard let defaults else { return style }
        func number(_ key: String, _ into: inout CGFloat) {
            if defaults.object(forKey: key) != nil {
                into = CGFloat(defaults.double(forKey: key))
            }
        }
        func interval(_ key: String, _ into: inout CFTimeInterval) {
            if defaults.object(forKey: key) != nil {
                into = defaults.double(forKey: key)
            }
        }
        number(Keys.headWidth, &style.headWidth)
        number(Keys.tailWidth, &style.tailWidth)
        number(Keys.headAlpha, &style.headAlpha)
        number(Keys.tailAlpha, &style.tailAlpha)
        interval(Keys.lifetime, &style.lifetime)
        interval(Keys.fadeDuration, &style.fadeDuration)
        number(Keys.retractionCurve, &style.retractionCurve)
        return style
    }
}
