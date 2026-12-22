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

    // MARK: Flat cost table
    //
    // The edit-distance DP asks for a substitution cost once per cell, across
    // tens of thousands of candidates per keystroke. A dictionary probe there
    // was most of the time a long word took, so the letters are numbered and
    // the costs sit in one flat table. Allocated once and never freed.

    static let codeStride = 64

    /// UTF-16 unit − 0x400 → letter number (1…); 0 is "not on the layout".
    /// Covers the whole Cyrillic block, ө and ү included.
    nonisolated(unsafe) private static let codes: UnsafePointer<UInt8> = {
        let table = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
        table.initialize(repeating: 0, count: 256)
        var next: UInt8 = 1
        for letter in MongolianLayout.letterRows.joined() + ["ъ", "ь", "е", "э"] {
            guard let unit = letter.utf16.first, (0x400..<0x500).contains(unit) else { continue }
            let slot = Int(unit) - 0x400
            guard table[slot] == 0 else { continue }
            precondition(Int(next) < codeStride)
            table[slot] = next
            next += 1
        }
        return UnsafePointer(table)
    }()

    /// `codeStride`² costs, 1.0 where the letters are unrelated. Equality is
    /// the caller's test: two different unknown units share code 0.
    nonisolated(unsafe) private static let costs: UnsafePointer<Double> = {
        let table = UnsafeMutablePointer<Double>.allocate(capacity: codeStride * codeStride)
        table.initialize(repeating: 1, count: codeStride * codeStride)
        func put(_ a: Character, _ b: Character, _ cost: Double) {
            guard let ua = a.utf16.first, let ub = b.utf16.first else { return }
            let ca = code(ua), cb = code(ub)
            guard ca != 0, cb != 0 else { return }
            table[ca * codeStride + cb] = cost
            table[cb * codeStride + ca] = cost
        }
        for (a, near) in neighbors {
            for b in near { put(a, b, 0.6) }
        }
        // After neighbors: a pair that is both confusion and neighbor costs 0.3.
        for pair in confusions {
            let letters = Array(pair)
            put(letters[0], letters[1], 0.3)
        }
        return UnsafePointer(table)
    }()

    @inline(__always)
    static func code(_ unit: UInt16) -> Int {
        unit >= 0x400 && unit < 0x500 ? Int(codes[Int(unit) - 0x400]) : 0
    }

    /// Costs of replacing `unit` with each letter number.
    static func costRow(for unit: UInt16) -> UnsafePointer<Double> {
        costs + code(unit) * codeStride
    }

    /// Substitution cost between two letters (1.0 = unrelated).
    public static func substitutionCost(_ a: Character, _ b: Character) -> Double {
        guard let ua = a.utf16.first, let ub = b.utf16.first,
              a.utf16.count == 1, b.utf16.count == 1 else {
            return a == b ? 0 : 1.0
        }
        return substitutionCost(ua, ub)
    }

    static func substitutionCost(_ a: UInt16, _ b: UInt16) -> Double {
        a == b ? 0 : costRow(for: a)[code(b)]
    }
}
