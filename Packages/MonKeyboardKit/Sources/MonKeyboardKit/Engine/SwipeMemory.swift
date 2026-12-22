import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Swipes this person has corrected: the shape their finger drew and the word
/// they meant by it.
///
/// The decoder knows words only as straight lines between keys. A person's own
/// way of drawing a word (a corner always cut, a letter always skipped) can sit
/// closer to another word's lines every single time, and no amount of
/// vocabulary fixes that. So whenever the keyboard is told what a swipe really
/// was, it keeps the drawn path as a lesson, and a later swipe that looks like
/// one brings its word back: offered after one correction, and written
/// outright once corrections have repeated.
public struct SwipeMemory: Equatable, Sendable {

    /// One word drawn one way.
    public struct Lesson: Equatable, Sendable {
        public let id: UUID
        public let word: String
        /// x, y of `pointCount` points spaced evenly along the path, in key
        /// pitches from the first letter key, so a lesson survives rotation
        /// and a new phone.
        public internal(set) var path: [Float]
        /// Corrections that agreed, less those that took it back.
        public internal(set) var count: Int

        public init(id: UUID = UUID(), word: String, path: [Float], count: Int) {
            self.id = id
            self.word = word
            self.path = path
            self.count = count
        }
    }

    /// What `learn` and `unlearn` did, for the store to write down.
    public enum Change: Equatable, Sendable {
        case saved(Lesson)
        case deleted(UUID)
    }

    public private(set) var lessons: [Lesson]

    static let pointCount = 24
    /// Mean distance, in key pitches, within which two paths are the same
    /// drawing. This and `gains` were picked by replaying the owner's
    /// recordings (docs/SWIPE.md): wider reach fixes a few more words but
    /// breaks several that were right.
    static let reach = 0.8
    /// Score a lesson adds when the paths coincide, by how often it was
    /// confirmed. The decoder's best and second words are typically 1–3 apart.
    static let gains = [2.0, 4.0, 6.0]
    static let floorGap = 3.5
    /// Oldest lessons beyond this are not loaded (`UserStore.swipeLessons`).
    public static let limit = 500

    public init(lessons: [Lesson] = []) {
        self.lessons = lessons
    }

    // MARK: Matching

    /// `candidates` with the words of similar past swipes moved up. A word
    /// taught once is always among the first three; it takes the first place
    /// when its lesson outweighs what the decoder preferred.
    public func adjusting(_ candidates: [GestureCandidate], for stroke: GestureStroke) -> [GestureCandidate] {
        guard !lessons.isEmpty, let path = Self.path(of: stroke) else { return candidates }
        var gains: [String: Double] = [:]
        for lesson in lessons {
            guard let distance = Self.distance(path, lesson.path, within: Self.reach) else { continue }
            let strength = Self.gains[min(lesson.count, Self.gains.count) - 1] * (1 - distance / Self.reach)
            gains[lesson.word] = max(gains[lesson.word] ?? 0, strength)
        }
        guard !gains.isEmpty else { return candidates }

        var result = candidates
        // A word the decoder never came up with, or hardly, starts level with
        // its third choice, and never so far behind the first that being
        // corrected twice could not bring it up.
        let floor = max(candidates.prefix(3).last?.score ?? 0,
                        (candidates.first?.score ?? 0) - Self.floorGap)
        for (word, gain) in gains.sorted(by: { $0.key < $1.key }) {
            if let index = result.firstIndex(where: { $0.word == word }) {
                let old = result[index]
                result[index] = GestureCandidate(word: word, score: max(old.score, floor) + gain,
                                                 logFrequency: old.logFrequency)
            } else {
                result.append(GestureCandidate(word: word, score: floor + gain))
            }
        }
        return result.sorted { $0.score > $1.score }
    }

    // MARK: Learning

    /// `stroke` meant `word`. A drawing much like one already kept for the
    /// word strengthens that lesson and pulls it towards the new drawing.
    @discardableResult
    public mutating func learn(_ stroke: GestureStroke, as word: String) -> Change? {
        let word = word.lowercased()
        guard !word.isEmpty, let path = Self.path(of: stroke) else { return nil }
        if let index = nearest(to: path, word: word) {
            let weight = 1 / Float(min(lessons[index].count, 4) + 1)
            for i in path.indices { lessons[index].path[i] += (path[i] - lessons[index].path[i]) * weight }
            lessons[index].count += 1
            return .saved(lessons[index])
        }
        let lesson = Lesson(word: word, path: path, count: 1)
        lessons.append(lesson)
        return .saved(lesson)
    }

    /// `stroke` did not mean `word` after all: weaken the lesson that said so.
    @discardableResult
    public mutating func unlearn(_ stroke: GestureStroke, as word: String) -> Change? {
        guard let path = Self.path(of: stroke),
              let index = nearest(to: path, word: word.lowercased()) else { return nil }
        lessons[index].count -= 1
        guard lessons[index].count > 0 else { return .deleted(lessons.remove(at: index).id) }
        return .saved(lessons[index])
    }

    /// The user removed the word from their dictionary.
    public mutating func forget(_ word: String) {
        lessons.removeAll { $0.word == word.lowercased() }
    }

    // MARK: Paths

    private func nearest(to path: [Float], word: String) -> Int? {
        lessons.indices
            .compactMap { index -> (Int, Double)? in
                guard lessons[index].word == word,
                      let distance = Self.distance(path, lessons[index].path, within: Self.reach) else { return nil }
                return (index, distance)
            }
            .min { $0.1 < $1.1 }?.0
    }

    /// Nil when the stroke has no length or its keys are not the letter grid.
    static func path(of stroke: GestureStroke) -> [Float]? {
        let rows = MongolianLayout.letterRows
        guard stroke.points.count >= 2, stroke.length > 0,
              let first = rows[0].first?.first, let last = rows[0].last?.first, let below = rows[1].first?.first,
              let origin = stroke.keyCenters[first], let end = stroke.keyCenters[last],
              let next = stroke.keyCenters[below] else { return nil }
        let pitchX = (end.x - origin.x) / CGFloat(rows[0].count - 1), pitchY = next.y - origin.y
        guard pitchX > 0, pitchY > 0 else { return nil }
        // Keys are taller than wide; a pitch up counts like a pitch sideways.
        return GestureDecoder.resample(stroke.points, count: pointCount).flatMap {
            [Float(($0.x - origin.x) / pitchX), Float(($0.y - origin.y) / pitchY)]
        }
    }

    /// Mean distance between matching points, or nil beyond `reach`.
    static func distance(_ a: [Float], _ b: [Float], within reach: Double) -> Double? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        let budget = Float(reach) * Float(a.count / 2)
        var sum: Float = 0
        for i in stride(from: 0, to: a.count, by: 2) {
            let dx = a[i] - b[i], dy = a[i + 1] - b[i + 1]
            sum += (dx * dx + dy * dy).squareRoot()
            if sum >= budget { return nil }
        }
        return Double(sum) / Double(a.count / 2)
    }
}
