import Foundation

/// Word list with frequencies. Backed by a simple in-memory store for the
/// seed dictionary; the corpus-scale version swaps this for an mmap'd binary
/// behind the same interface (M2b).
public final class Lexicon: Sendable {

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
    public static func bundledSeed() -> Lexicon {
        guard let url = Bundle.module.url(forResource: "seed-words", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return Lexicon(entries: [])
        }
        return Lexicon(tsv: text)
    }

    public var count: Int { frequencies.count }

    public func contains(_ word: String) -> Bool {
        frequencies[word.lowercased()] != nil
    }

    public func frequency(of word: String) -> Int? {
        frequencies[word.lowercased()]
    }

    /// Words starting with `prefix` (excluding the prefix itself if present),
    /// most frequent first.
    public func completions(of prefix: String, limit: Int) -> [String] {
        guard !prefix.isEmpty else { return [] }
        let p = prefix.lowercased()

        var start = sorted.startIndex
        var end = sorted.endIndex
        // binary search for the first word >= prefix
        while start < end {
            let mid = (start + end) / 2
            if sorted[mid] < p { start = mid + 1 } else { end = mid }
        }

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

    /// Candidate pool for correction: words within ±`lengthSlack` characters
    /// of `length`. Seed-scale brute force; replaced by a delete index later.
    public func candidates(nearLength length: Int, slack: Int) -> [(word: String, frequency: Int)] {
        frequencies.compactMap { word, freq in
            abs(word.count - length) <= slack ? (word, freq) : nil
        }
    }
}
