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
/// scoring one typed word against many candidates should convert the typed
/// word once via `prepare` and use the unit-based overload.
public enum EditDistance {

    static let vowelOmissionCost = 0.7      // Mongolians habitually drop vowels (сайхн)
    static let consonantOmissionCost = 0.95 // skipped consonant — less common
    static let extraLetterCost = 1.2        // user typed a letter the candidate lacks

    static let vowels: Set<Character> = ["а", "э", "и", "о", "у", "ө", "ү", "ы", "е", "ё", "я", "ю"]
    private static let vowelUnits: Set<UInt16> = Set(vowels.compactMap { $0.utf16.first })

    @inline(__always)
    static func omissionCost(of unit: UInt16) -> Double {
        vowelUnits.contains(unit) ? vowelOmissionCost : consonantOmissionCost
    }

    /// Convert the typed word once for scoring against many candidates.
    public static func prepare(_ word: String) -> [UInt16] {
        Array(word.utf16)
    }

    public static func weighted(_ source: String, _ target: String, cap: Double = 3.0) -> Double {
        weighted(prepare(source), target, cap: cap)
    }

    public static func weighted(_ s: [UInt16], _ target: String, cap: Double = 3.0) -> Double {
        let t = prepare(target)
        if s == t { return 0 }
        if abs(s.count - t.count) > Int(cap) { return cap + 1 }
        guard !s.isEmpty, !t.isEmpty else {
            return t.reduce(0) { $0 + omissionCost(of: $1) }
                + Double(s.count) * extraLetterCost
        }

        var previous = [Double](repeating: 0, count: t.count + 1)
        var current = [Double](repeating: 0, count: t.count + 1)
        var beforePrevious = previous

        previous[0] = 0
        for j in 1...t.count { previous[j] = previous[j - 1] + omissionCost(of: t[j - 1]) }

        for i in 1...s.count {
            current[0] = Double(i) * Self.extraLetterCost
            var rowMin = current[0]
            for j in 1...t.count {
                // Typists almost never miss the first letter, so a candidate
                // starting differently is doubly suspect — without this,
                // corpus giants a neighbor-key away (сайхн → байна) outbid
                // the intended word (сайхан) on raw frequency.
                var substitutionCost = KeyAdjacency.substitutionCost(s[i - 1], t[j - 1])
                if i == 1 && j == 1 { substitutionCost *= 2 }
                let substitution = previous[j - 1] + substitutionCost
                let insertion = current[j - 1] + omissionCost(of: t[j - 1])
                let deletion = previous[j] + Self.extraLetterCost
                var best = min(substitution, insertion, deletion)
                if i > 1, j > 1, s[i - 1] == t[j - 2], s[i - 2] == t[j - 1] {
                    best = min(best, beforePrevious[j - 2] + 0.7)
                }
                current[j] = best
                rowMin = min(rowMin, best)
            }
            if rowMin > cap { return cap + 1 } // early out, no candidate here
            (beforePrevious, previous, current) = (previous, current, beforePrevious)
        }
        return previous[t.count]
    }
}
