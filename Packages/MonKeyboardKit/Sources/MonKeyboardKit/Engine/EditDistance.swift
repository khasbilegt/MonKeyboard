import Foundation

/// Weighted Damerau-Levenshtein distance with keyboard-aware substitution
/// costs. Transposition 0.7, substitution per `KeyAdjacency.substitutionCost`
/// (0.3 confusion / 0.6 neighbor / 1.0 else). Insert/delete are asymmetric:
/// typists omit letters far more often than they add extras, so a candidate
/// *containing* the typed word's letters plus more (omission, 0.85) beats one
/// requiring typed letters to be discarded (extra letter, 1.15).
///
/// The DP runs over UTF-16 code units (every Mongolian Cyrillic letter is a
/// single unit) with flat table lookups only — no per-cell allocations. It
/// runs against every correction candidate on every keystroke, so callers
/// scoring one typed word against many candidates keep one `Scorer`.
public enum EditDistance {

    static let vowelOmissionCost = 0.7      // Mongolians habitually drop vowels (сайхн)
    static let consonantOmissionCost = 0.95 // skipped consonant — less common
    static let extraLetterCost = 1.2        // user typed a letter the candidate lacks

    static let vowels: Set<Character> = ["а", "э", "и", "о", "у", "ө", "ү", "ы", "е", "ё", "я", "ю"]
    /// By letter number (`KeyAdjacency.code`), so the DP never hashes.
    nonisolated(unsafe) private static let omissionCosts: UnsafePointer<Double> = {
        let table = UnsafeMutablePointer<Double>.allocate(capacity: KeyAdjacency.codeStride)
        table.initialize(repeating: consonantOmissionCost, count: KeyAdjacency.codeStride)
        for vowel in vowels {
            guard let unit = vowel.utf16.first else { continue }
            let code = KeyAdjacency.code(unit)
            assert(code != 0, "every vowel is on the layout")
            if code != 0 { table[code] = vowelOmissionCost }
        }
        return UnsafePointer(table)
    }()

    public static func weighted(_ source: String, _ target: String, cap: Double = 3.0) -> Double {
        Array(target.utf16).withUnsafeBufferPointer { Scorer(source, cap: cap).cost(of: $0) }
    }

    /// Scores one typed word against many candidates, reusing its buffers.
    /// Not thread-safe: make one per query.
    public final class Scorer {
        /// Longer candidates than this are never corrections of anything.
        static let maxLength = 64

        private let source: [UInt16]
        private let costRows: [UnsafePointer<Double>]
        private let cap: Double
        /// How far off the diagonal a path can get before its insertions (or
        /// deletions) alone exceed the cap. Cells beyond are never visited.
        private let maxInsertions: Int
        private let maxDeletions: Int
        /// Three DP rows and the candidate's letter numbers.
        private let rows: UnsafeMutablePointer<Double>
        private let codes: UnsafeMutablePointer<Int>
        private static let rowStride = maxLength + 2

        public init(_ typed: String, cap: Double) {
            source = Array(typed.utf16)
            costRows = source.map { KeyAdjacency.costRow(for: $0) }
            self.cap = cap
            maxInsertions = Int(cap / min(vowelOmissionCost, consonantOmissionCost))
            maxDeletions = Int(cap / extraLetterCost)
            rows = .allocate(capacity: 3 * Self.rowStride)
            rows.initialize(repeating: .infinity, count: 3 * Self.rowStride)
            codes = .allocate(capacity: Self.maxLength)
            codes.initialize(repeating: 0, count: Self.maxLength)
        }

        deinit {
            rows.deallocate()
            codes.deallocate()
        }

        /// Whether a candidate this many letters longer (negative: shorter)
        /// than the typed word can come in under the cap at all.
        func canReach(lengthDifference: Int) -> Bool {
            lengthDifference <= maxInsertions && -lengthDifference <= maxDeletions
        }

        /// The weighted distance, or `cap + 1` when it exceeds the cap.
        public func cost(of target: UnsafeBufferPointer<UInt16>) -> Double {
            let m = source.count, n = target.count
            guard n <= Self.maxLength else { return cap + 1 }
            let omission = EditDistance.omissionCosts
            guard m > 0, n > 0 else {
                return target.reduce(0) { $0 + omission[KeyAdjacency.code($1)] }
                    + Double(m) * extraLetterCost
            }
            guard canReach(lengthDifference: n - m) else { return cap + 1 }

            return source.withUnsafeBufferPointer { s in
                costRows.withUnsafeBufferPointer { costRows in
                    for j in 0..<n { codes[j] = KeyAdjacency.code(target[j]) }
                    var previous = rows
                    var current = rows + Self.rowStride
                    var beforePrevious = rows + 2 * Self.rowStride

                    var previousRowMin = 0.0
                    previous[0] = 0
                    for j in 1...n { previous[j] = previous[j - 1] + omission[codes[j - 1]] }

                    for i in 1...m {
                        let low = max(1, i - maxDeletions), high = min(n, i + maxInsertions)
                        guard low <= high else { return cap + 1 }
                        let typed = s[i - 1], costs = costRows[i - 1]
                        // Edges of the band: the first column where it is
                        // reachable, out of reach otherwise.
                        current[low - 1] = low == 1 ? Double(i) * extraLetterCost : .infinity
                        current[high + 1] = .infinity
                        var rowMin = current[low - 1]
                        for j in low...high {
                            let letter = target[j - 1]
                            // Typists almost never miss the first letter, so a
                            // candidate starting differently is doubly suspect —
                            // without this, corpus giants a neighbor-key away
                            // (сайхн → байна) outbid the intended word (сайхан)
                            // on raw frequency.
                            var substitution = letter == typed ? 0 : costs[codes[j - 1]]
                            if i == 1 && j == 1 { substitution *= 2 }
                            var best = min(previous[j - 1] + substitution,
                                           current[j - 1] + omission[codes[j - 1]],
                                           previous[j] + extraLetterCost)
                            if i > 1, j > 1, typed == target[j - 2], s[i - 2] == letter {
                                best = min(best, beforePrevious[j - 2] + 0.7)
                            }
                            current[j] = best
                            rowMin = min(rowMin, best)
                        }
                        // Early out, no candidate here — unless a swap can
                        // still step over this row from the one before it.
                        if rowMin > cap, previousRowMin + 0.7 > cap { return cap + 1 }
                        previousRowMin = rowMin
                        (beforePrevious, previous, current) = (previous, current, beforePrevious)
                    }
                    return previous[n] <= cap ? previous[n] : cap + 1
                }
            }
        }
    }
}
