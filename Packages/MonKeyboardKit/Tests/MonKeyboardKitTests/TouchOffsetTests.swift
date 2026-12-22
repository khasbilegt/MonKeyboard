import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct TouchOffsetTests {
    private static let keyWidth: CGFloat = 32
    private static let keyHeight: CGFloat = 42
    private static let centers: [Character: CGPoint] = [
        "с": CGPoint(x: 160, y: 105), "а": CGPoint(x: 144, y: 63),
        "й": CGPoint(x: 16, y: 63), "н": CGPoint(x: 176, y: 21),
    ]

    /// A stroke from the first letter's key to the last's, landing `low` key
    /// heights below both.
    private func stroke(_ word: String, low: CGFloat) -> GestureStroke {
        let letters = Array(word)
        let start = Self.centers[letters.first!]!, end = Self.centers[letters.last!]!
        let drop = low * Self.keyHeight
        let points = (0...10).map { i -> CGPoint in
            let t = CGFloat(i) / 10
            return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t + drop)
        }
        return GestureStroke(points: points, keyCenters: Self.centers,
                             keyWidth: Self.keyWidth, keyHeight: Self.keyHeight)
    }

    @Test func correctingMovesPointsNotKeys() {
        let raw = stroke("сн", low: 0.4)
        let offset = TouchOffset(dy: 0.4)
        let corrected = offset.correcting(raw)
        #expect(abs(corrected.points[0].y - Self.centers["с"]!.y) < 0.001)
        #expect(corrected.keyCenters == raw.keyCenters)
        #expect(TouchOffset().correcting(raw).points == raw.points, "zero offset is a no-op")
    }

    @Test func learnsTowardsWhereStrokesLand() {
        var offset = TouchOffset()
        for _ in 0..<60 {
            offset.learn(from: offset.correcting(stroke("сан", low: 0.4)), word: "сан")
        }
        #expect(abs(offset.dy - 0.4) < 0.01, "converges on the habitual miss, got \(offset.dy)")
        #expect(offset.dx == 0, "sideways is never learned")
    }

    @Test func outliersAndShortWordsTeachNothing() {
        var offset = TouchOffset()
        offset.learn(from: stroke("сн", low: 1.5), word: "сн")
        #expect(offset.dy == 0, "a full row off is a different word, not aim")
        offset.learn(from: stroke("с", low: 0.4), word: "с")
        #expect(offset.dy == 0, "one letter has no start and end")
        offset.learn(from: stroke("сн", low: 0.4), word: "цз")
        #expect(offset.dy == 0, "keys the stroke was not drawn over")
    }

    @Test func theOffsetIsBounded() {
        var offset = TouchOffset()
        for _ in 0..<500 { offset.learn(from: stroke("сн", low: 0.95), word: "сн", rate: 0.5) }
        #expect(offset.dy == TouchOffset.maxOffset)
    }

    @Test func persists() throws {
        let defaults = try #require(UserDefaults(suiteName: "touch-offset-\(UUID().uuidString)"))
        #expect(TouchOffset.load(from: defaults) == TouchOffset(), "nothing saved yet")
        TouchOffset(dy: 0.27).save(to: defaults)
        #expect(TouchOffset.load(from: defaults).dy == 0.27)
    }

    @Test func recordedWithTheSample() {
        let sample = SwipeSample(sessionID: nil, label: "сан", source: .prompt, committed: "сан",
                                 stroke: stroke("сан", low: 0.3), candidates: [],
                                 layoutWidth: 393, build: "131", touchOffset: TouchOffset(dy: 0.25))
        #expect(sample.touchOffset == [0, 0.25])
        #expect(sample.stroke.points[0].y > Self.centers["с"]!.y, "points stay as touched")
    }
}
