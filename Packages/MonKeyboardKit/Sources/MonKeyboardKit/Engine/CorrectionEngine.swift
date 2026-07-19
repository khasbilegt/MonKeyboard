import Foundation

/// The real suggestion engine: prefix completion + weighted-edit-distance
/// correction over a `Lexicon`, ranked by `log(freq) − α·editCost`.
///
/// Suggestion bar convention (matching iOS):
///   [0] the literal typed string ("keep what I typed")
///   [1] the best candidate — flagged `isAutocorrect` when it should replace
///       the typed word on space
///   [2] runner-up candidate
public struct CorrectionEngine: SuggestionEngine {

    private let lexicon: Lexicon
    /// Cost weight: how many powers of e of frequency one edit is worth.
    private let alpha = 2.4
    /// Corrections above this cost never autocorrect (only suggest).
    private let autocorrectMaxCost = 1.3
    /// Corrections above this cost aren't shown at all.
    private let suggestMaxCost = 2.2

    public init(lexicon: Lexicon) {
        self.lexicon = lexicon
    }

    public func contains(_ word: String) -> Bool {
        lexicon.contains(word)
    }

    public func suggestions(forCurrentWord word: String) -> [Suggestion] {
        guard !word.isEmpty else { return [] }
        let typed = word.lowercased()
        let wordIsKnown = lexicon.contains(typed)

        struct Scored {
            let word: String
            let score: Double
            let cost: Double
        }
        var seen = Set<String>()
        var scored: [Scored] = []

        func add(_ candidate: String, cost: Double) {
            guard candidate != typed, seen.insert(candidate).inserted else { return }
            let freq = Double(lexicon.frequency(of: candidate) ?? 1)
            scored.append(Scored(word: candidate, score: log(freq) - alpha * cost, cost: cost))
        }

        // Completions are cheap and their cost is capped: a prefix is likely
        // just an unfinished word, however long the remainder (iOS behaves
        // the same — long words complete readily from short prefixes).
        for completion in lexicon.completions(of: typed, limit: 6) {
            let missing = Double(completion.count - typed.count)
            add(completion, cost: 0.3 * min(missing, 3))
        }

        // Corrections (skip for 1-2 letter words — too ambiguous, like iOS).
        if typed.count >= 3 {
            for candidate in lexicon.candidates(nearLength: typed.count, slack: 2) {
                let cost = EditDistance.weighted(typed, candidate.word, cap: suggestMaxCost)
                if cost <= suggestMaxCost {
                    add(candidate.word, cost: cost)
                }
            }
        }

        scored.sort { $0.score > $1.score }

        var result: [Suggestion] = [Suggestion(text: word, isAutocorrect: false)]
        for (index, entry) in scored.prefix(2).enumerated() {
            let auto = index == 0
                && !wordIsKnown
                && typed.count >= 3 // 1-2 letters are too ambiguous to force
                && entry.cost <= autocorrectMaxCost
            result.append(Suggestion(
                text: matchCase(of: word, to: entry.word),
                isAutocorrect: auto
            ))
        }
        return result
    }

    /// Restore the typed capitalization onto a lowercase candidate.
    private func matchCase(of typed: String, to candidate: String) -> String {
        guard let first = typed.first, first.isUppercase else { return candidate }
        if typed.count > 1, typed == typed.uppercased() {
            return candidate.uppercased()
        }
        return candidate.prefix(1).uppercased() + candidate.dropFirst()
    }
}
