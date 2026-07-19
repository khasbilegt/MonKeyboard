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

    /// Substitution cost between two letters (1.0 = unrelated).
    public static func substitutionCost(_ a: Character, _ b: Character) -> Double {
        if a == b { return 0 }
        if confusions.contains([a, b]) { return 0.3 }
        if neighbors[a]?.contains(b) == true { return 0.6 }
        return 1.0
    }
}
