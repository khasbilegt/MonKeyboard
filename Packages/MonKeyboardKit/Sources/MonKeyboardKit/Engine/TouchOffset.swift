import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where this person's swipes land relative to the keys they mean, learned
/// as they type and taken back out of every stroke before decoding.
///
/// Fingers do not hit key centres evenly, and the miss is systematic: on the
/// owner's recordings (2026-10-04) swipes start and end 0.14 key heights low
/// while watching the keyboard and 0.39 low when not looking, with little
/// sideways drift. A fixed correction helps one habit and hurts the other, so
/// the offset follows the person instead: after every committed swipe it moves
/// a small step towards where that stroke's first and last points landed
/// relative to the first and last keys of the word written. It learns only
/// from words the keyboard wrote, never from what the user meant.
///
/// Vertical only. Learning sideways too ran away: shifting strokes sideways
/// makes the decoder prefer words whose keys sit that way, which then confirm
/// the shift (dx climbed to +0.3–0.5 keys against a measured +0.1, and cost
/// watched accuracy). Vertically the rows are far apart and the feedback stays
/// honest. Replayed over all 80 owner sessions in recording order, with
/// post-correction on: 76.7% → 80.5% top-1; eyes-free alone 64.6% → 77.5%,
/// and no build's sessions got worse.
public struct TouchOffset: Codable, Equatable, Sendable {
    /// Key widths; positive means strokes land to the right of the keys.
    /// Not learned (see above); kept so a later per-axis model reads old data.
    public var dx: Double
    /// Key heights; positive means strokes land below the keys.
    public var dy: Double

    /// Share of each stroke's own offset folded into the estimate.
    public static let learningRate = 0.1
    /// The estimate never moves strokes further than this, in key units.
    public static let maxOffset = 0.5
    /// A stroke whose ends sit at least this far (key units) from the word's
    /// first or last key is a miss or a different word, not evidence of aim.
    static let outlier = 1.0

    public init(dx: Double = 0, dy: Double = 0) {
        self.dx = dx
        self.dy = dy
    }

    /// `stroke` with the learned offset taken out of every point; the keys
    /// stay where they are.
    public func correcting(_ stroke: GestureStroke) -> GestureStroke {
        guard dx != 0 || dy != 0 else { return stroke }
        let shiftX = CGFloat(dx) * stroke.keyWidth
        let shiftY = CGFloat(dy) * stroke.keyHeight
        return GestureStroke(
            points: stroke.points.map { CGPoint(x: $0.x - shiftX, y: $0.y - shiftY) },
            timestamps: stroke.timestamps,
            keyCenters: stroke.keyCenters,
            keyWidth: stroke.keyWidth,
            keyHeight: stroke.keyHeight
        )
    }

    /// Fold in one committed swipe. `corrected` is the stroke as decoded (with
    /// the current offset already taken out), so what remains is the error
    /// still left to learn.
    public mutating func learn(from corrected: GestureStroke, word: String,
                               rate: Double = learningRate) {
        let letters = GestureDecoder.collapse(word.lowercased())
        guard letters.count >= 2, corrected.keyWidth > 0, corrected.keyHeight > 0,
              let start = corrected.points.first, let end = corrected.points.last,
              corrected.points.count >= 2,
              let head = letters.first, let tail = letters.last,
              let headCentre = corrected.keyCenters[head],
              let tailCentre = corrected.keyCenters[tail] else { return }
        let missX = Double((start.x - headCentre.x) + (end.x - tailCentre.x)) / 2 / Double(corrected.keyWidth)
        let missY = Double((start.y - headCentre.y) + (end.y - tailCentre.y)) / 2 / Double(corrected.keyHeight)
        // The sideways miss still gates: ends far off sideways mean a
        // different word, whatever the height says.
        guard abs(missX) < Self.outlier, abs(missY) < Self.outlier else { return }
        dy = Self.clamp(dy + rate * missY)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, -maxOffset), maxOffset)
    }

    // MARK: Persistence

    static let defaultsKey = "swipe.touchOffset"

    public static func load(from defaults: UserDefaults) -> TouchOffset {
        guard let data = defaults.data(forKey: defaultsKey),
              let offset = try? JSONDecoder().decode(TouchOffset.self, from: data) else { return TouchOffset() }
        return offset
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
