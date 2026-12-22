import Foundation

/// Word-list interface the correction engine runs against.
public protocol Lexicon: Sendable {
    var count: Int { get }
    func contains(_ word: String) -> Bool
    func frequency(of word: String) -> Int?
    /// Words starting with `prefix` (excluding the prefix itself), most
    /// frequent first.
    func completions(of prefix: String, limit: Int) -> [String]
    /// Whether any word starts with `prefix` (the prefix itself counts).
    /// Cheap — a lattice decoder asks this for every partial path.
    func hasWords(withPrefix prefix: String) -> Bool
    /// Enumerate correction candidates for `typed`: length within ±2 and
    /// first letter plausible (same, confusion pair, or adjacent key) —
    /// mirrors how iOS anchors the first letter when correcting.
    ///
    /// Candidates arrive in descending-frequency order *within each
    /// (first letter, length) bucket*; `body` returning false skips the rest
    /// of the current bucket, letting the engine prune once frequencies drop
    /// below what could possibly outrank its current best candidates.
    func enumerateCorrectionCandidates(
        for typed: String,
        _ body: (_ word: String, _ frequency: Int) -> Bool
    )
    /// The same candidates, already scored: `body` gets only the ones within
    /// the scorer's cap. `isWorthScoring` sees each frequency first, and
    /// answering false skips the rest of that bucket. A lexicon that can score
    /// without building a `String` per candidate should.
    func enumerateCorrections(
        for typed: String, scorer: EditDistance.Scorer, cap: Double,
        isWorthScoring: (_ frequency: Int) -> Bool,
        _ body: (_ word: String, _ cost: Double, _ frequency: Int) -> Void
    )
}

extension Lexicon {
    public func enumerateCorrections(
        for typed: String, scorer: EditDistance.Scorer, cap: Double,
        isWorthScoring: (_ frequency: Int) -> Bool,
        _ body: (_ word: String, _ cost: Double, _ frequency: Int) -> Void
    ) {
        enumerateCorrectionCandidates(for: typed) { word, frequency in
            guard isWorthScoring(frequency) else { return false }
            let cost = Array(word.utf16).withUnsafeBufferPointer { scorer.cost(of: $0) }
            if cost <= cap { body(word, cost, frequency) }
            return true
        }
    }
}

/// First letters worth scanning for a typed word: identity ∪ confusion ∪
/// physical neighbors.
func plausibleFirstLetters(for typed: String) -> Set<Character> {
    guard let first = typed.first else { return [] }
    var set: Set<Character> = [first]
    for pair in KeyAdjacency.confusions where pair.contains(first) {
        set.formUnion(pair)
    }
    if let near = KeyAdjacency.neighbors[first] {
        set.formUnion(near)
    }
    return set
}

/// In-memory lexicon: the bundled seed list and unit-test fixtures.
public final class MemoryLexicon: Lexicon {

    /// lowercase word → frequency
    private let frequencies: [String: Int]
    /// words sorted lexicographically for prefix scans
    private let sorted: [String]

    public init(entries: [(word: String, frequency: Int)]) {
        var map: [String: Int] = [:]
        map.reserveCapacity(entries.count)
        for entry in entries {
            map[entry.word.lowercased()] = entry.frequency
        }
        frequencies = map
        sorted = map.keys.sorted()
    }

    /// Parse "word<TAB>frequency" lines.
    public convenience init(tsv: String) {
        let entries: [(String, Int)] = tsv.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard parts.count == 2,
                  let freq = Int(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            let word = parts[0].trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, !word.contains(" ") else { return nil }
            return (word, freq)
        }
        self.init(entries: entries)
    }

    /// The seed dictionary bundled with the package.
    public static func bundledSeed() -> MemoryLexicon {
        guard let url = Bundle.module.url(forResource: "seed-words", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return MemoryLexicon(entries: [])
        }
        return MemoryLexicon(tsv: text)
    }

    public var count: Int { frequencies.count }

    public func contains(_ word: String) -> Bool {
        frequencies[word.lowercased()] != nil
    }

    public func frequency(of word: String) -> Int? {
        frequencies[word.lowercased()]
    }

    public func hasWords(withPrefix prefix: String) -> Bool {
        let p = prefix.lowercased()
        let index = lowerBound(p)
        return index < sorted.count && sorted[index].hasPrefix(p)
    }

    private func lowerBound(_ p: String) -> Int {
        var start = sorted.startIndex
        var end = sorted.endIndex
        while start < end {
            let mid = (start + end) / 2
            if sorted[mid] < p { start = mid + 1 } else { end = mid }
        }
        return start
    }

    public func completions(of prefix: String, limit: Int) -> [String] {
        guard !prefix.isEmpty else { return [] }
        let p = prefix.lowercased()
        let start = lowerBound(p)

        var matches: [String] = []
        var index = start
        while index < sorted.count, sorted[index].hasPrefix(p) {
            if sorted[index] != p { matches.append(sorted[index]) }
            index += 1
        }
        return matches
            .sorted { (frequencies[$0] ?? 0) > (frequencies[$1] ?? 0) }
            .prefix(limit)
            .map { $0 }
    }

    public func enumerateCorrectionCandidates(
        for typed: String,
        _ body: (_ word: String, _ frequency: Int) -> Bool
    ) {
        let length = typed.count
        let firsts = plausibleFirstLetters(for: typed)
        let pool = frequencies
            .filter { word, _ in
                abs(word.count - length) <= 2
                    && word.first.map(firsts.contains) == true
            }
            .sorted { $0.value > $1.value }
        for (word, freq) in pool {
            if !body(word, freq) { break } // single bucket: stop entirely
        }
    }
}
