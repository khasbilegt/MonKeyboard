import Foundation

/// How one suggestion turns into the next, letter by letter, the way the
/// system bar does it: the longest run of letters the two words share stays
/// on screen and slides to its new place, and the letters around it are
/// swapped. The same rule then applies to what is left on either side, so
/// "help" → "hello" keeps "hel" and swaps "p" for "lo", and "sandwich" →
/// "band" keeps "and", swaps "s" for "b" and drops "wich".
///
/// Indices are Character (grapheme) offsets. Pure; `MorphingLabel` draws it.
struct WordMorph: Equatable {
    enum Piece: Equatable {
        /// Letters shared by both words: `old` range in the old word, `new`
        /// range in the new one.
        case keep(old: Range<Int>, new: Range<Int>)
        /// Old letters that go (range in the old word).
        case remove(Range<Int>)
        /// New letters that arrive (range in the new word).
        case insert(Range<Int>)
    }

    /// In reading order. A remove and an insert covering the same spot sit
    /// next to each other, remove first.
    let pieces: [Piece]

    init(from old: String, to new: String) {
        let a = Array(old), b = Array(new)
        var pieces: [Piece] = []
        Self.match(a, 0..<a.count, b, 0..<b.count, into: &pieces)
        self.pieces = pieces
    }

    private static func match(
        _ a: [Character], _ ra: Range<Int>,
        _ b: [Character], _ rb: Range<Int>,
        into pieces: inout [Piece]
    ) {
        guard let run = longestSharedRun(a, ra, b, rb), keeps(run, ra, rb) else {
            if !ra.isEmpty { pieces.append(.remove(ra)) }
            if !rb.isEmpty { pieces.append(.insert(rb)) }
            return
        }
        match(a, ra.lowerBound..<run.a, b, rb.lowerBound..<run.b, into: &pieces)
        pieces.append(.keep(old: run.a..<(run.a + run.length), new: run.b..<(run.b + run.length)))
        match(a, (run.a + run.length)..<ra.upperBound, b, (run.b + run.length)..<rb.upperBound,
              into: &pieces)
    }

    /// A lone shared letter only stays when it holds the same end of both
    /// words (the "h" of "h" → "hello"); anywhere else, sliding one letter
    /// across the pill reads as noise rather than continuity.
    private static func keeps(_ run: Run, _ ra: Range<Int>, _ rb: Range<Int>) -> Bool {
        if run.length >= 2 { return true }
        let atStart = run.a == ra.lowerBound && run.b == rb.lowerBound
        let atEnd = run.a + 1 == ra.upperBound && run.b + 1 == rb.upperBound
        return atStart || atEnd
    }

    private struct Run { var a: Int, b: Int, length: Int }

    /// Longest common substring of `a[ra]` and `b[rb]`. Among equally long
    /// runs, the one whose position moves least wins, then the earliest.
    private static func longestSharedRun(
        _ a: [Character], _ ra: Range<Int>, _ b: [Character], _ rb: Range<Int>
    ) -> Run? {
        guard !ra.isEmpty, !rb.isEmpty else { return nil }
        var best: Run?
        // lengths[j] = length of the common run ending at a[i-1], b[j-1].
        var previous = [Int](repeating: 0, count: rb.count + 1)
        for i in ra {
            var current = [Int](repeating: 0, count: rb.count + 1)
            for (offset, j) in rb.enumerated() where a[i] == b[j] {
                let length = previous[offset] + 1
                current[offset + 1] = length
                let run = Run(a: i - length + 1, b: j - length + 1, length: length)
                if let best0 = best {
                    let drift = abs((run.a - ra.lowerBound) - (run.b - rb.lowerBound))
                    let bestDrift = abs((best0.a - ra.lowerBound) - (best0.b - rb.lowerBound))
                    if length > best0.length || (length == best0.length && drift < bestDrift) {
                        best = run
                    }
                } else {
                    best = run
                }
            }
            previous = current
        }
        return best
    }
}
