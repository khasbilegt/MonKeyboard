import Foundation

/// Next-word suggestions for the empty-composition state: top-3 bigram
/// successors of the 30k most frequent words, extracted from the context
/// trigram's own bigram table at build time (`next-words.tsv`, one line:
/// "word\tsucc1 succ2 succ3"). Rare context words simply miss and the bar
/// falls back to the static sentence starters.
public enum NextWords {

    /// previous word → up to three successors, best first. Loaded lazily —
    /// first touched when the bar renders for an empty composition.
    public static let bundled: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "next-words",
                                          withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return [:]
        }
        var map: [String: [String]] = [:]
        map.reserveCapacity(32_768)
        for line in text.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let word = String(line[..<tab])
            map[word] = line[line.index(after: tab)...]
                .split(separator: " ").map(String.init)
        }
        return map
    }()
}
