import Foundation

/// Physical neighborhood on the Mongolian layout, for weighting fat-finger
/// substitutions (х↔р likelier than х↔ю).
public enum KeyAdjacency {

    /// letter → set of physically adjacent letters
    public static let neighbors: [Character: Set<Character>] = {
        var map: [Character: Set<Character>] = [:]
        let rows = MongolianLayout.letterRows.map { $0.map { Character($0) } }
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() {
                var near: Set<Character> = []
                for dr in -1...1 {
                    let nr = r + dr
                    guard rows.indices.contains(nr) else { continue }
                    // Rows are horizontally offset; ±1 column covers diagonals.
                    for dc in -1...1 where !(dr == 0 && dc == 0) {
                        let nc = c + dc
                        guard rows[nr].indices.contains(nc) else { continue }
                        near.insert(rows[nr][nc])
                    }
                }
                map[ch] = near
            }
        }
        return map
    }()

    /// Habit/phonetic confusions Mongolian typists actually make.
    public static let confusions: Set<Set<Character>> = [
        ["ө", "о"], ["ү", "у"], ["й", "и"], ["ь", "ъ"], ["е", "э"],
    ]

    /// Non-1.0 substitution costs keyed by packed UTF-16 unit pair, both
    /// directions. The edit-distance DP hits this once per cell across tens
    /// of thousands of candidates per keystroke — it must stay a flat
    /// dictionary probe with no allocation (all Cyrillic letters are a
    /// single UTF-16 unit).
    private static let pairCosts: [UInt32: Double] = {
        var map: [UInt32: Double] = [:]
        func put(_ a: Character, _ b: Character, _ cost: Double) {
            guard let ua = a.utf16.first, let ub = b.utf16.first else { return }
            map[UInt32(ua) << 16 | UInt32(ub)] = cost
            map[UInt32(ub) << 16 | UInt32(ua)] = cost
        }
        for (a, near) in neighbors {
            for b in near { put(a, b, 0.6) }
        }
        // After neighbors: a pair that is both confusion and neighbor costs 0.3.
        for pair in confusions {
            let letters = Array(pair)
            put(letters[0], letters[1], 0.3)
        }
        return map
    }()

    /// Substitution cost between two letters (1.0 = unrelated).
    public static func substitutionCost(_ a: Character, _ b: Character) -> Double {
        guard let ua = a.utf16.first, let ub = b.utf16.first,
              a.utf16.count == 1, b.utf16.count == 1 else {
            return a == b ? 0 : 1.0
        }
        return substitutionCost(ua, ub)
    }

    /// Hot-path variant over UTF-16 units.
    @inline(__always)
    static func substitutionCost(_ a: UInt16, _ b: UInt16) -> Double {
        if a == b { return 0 }
        return pairCosts[UInt32(a) << 16 | UInt32(b)] ?? 1.0
    }
}
