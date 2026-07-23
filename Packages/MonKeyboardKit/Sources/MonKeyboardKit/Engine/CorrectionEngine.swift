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

    private let lexicon: any Lexicon
    /// Personal words (small, in-memory). They are always "known" — never
    /// autocorrected away — and rank high in completions and corrections.
    private let userLexicon: (any Lexicon)?
    /// Cost weight: how many powers of e of frequency one edit is worth.
    private let alpha = 2.4
    /// Corrections above this cost aren't shown at all.
    private let suggestMaxCost = 2.2

    /// Corrections above this cost never autocorrect (only suggest). Long
    /// typed words get the full display range: with 7+ letters an unknown
    /// word is nearly always a typo, while short strings (names, particles,
    /// new words) need a near-exact match before forcing a replacement.
    private func autocorrectMaxCost(forTypedLength length: Int) -> Double {
        length >= 7 ? suggestMaxCost : 1.3
    }

    public init(lexicon: any Lexicon, userLexicon: (any Lexicon)? = nil) {
        self.lexicon = lexicon
        self.userLexicon = userLexicon
    }

    public func contains(_ word: String) -> Bool {
        lexicon.contains(word) || userLexicon?.contains(word) == true
    }

    /// Natural sentence starters, ranked by corpus frequency at query time.
    /// The system bar is never empty; until the v1.1 bigram model lands,
    /// empty input gets these instead of next-word predictions.
    private static let starterCandidates = [
        "би", "та", "энэ", "тэр", "бид", "өнөөдөө", "өнөөдөр", "сайн",
        "манай", "одоо", "юу", "маргааш",
    ]

    public func suggestions(forCurrentWord word: String) -> [Suggestion] {
        guard !word.isEmpty else {
            return Self.starterCandidates
                .compactMap { starter in
                    lexicon.frequency(of: starter).map { (starter, $0) }
                }
                .sorted { $0.1 > $1.1 }
                .prefix(3)
                .map { Suggestion(text: $0.0) }
        }
        let typed = word.lowercased()
        let wordIsKnown = contains(typed)

        struct Scored {
            let word: String
            let score: Double
        }
        var seen = Set<String>()
        var scored: [Scored] = []

        func add(_ candidate: String, cost: Double, frequency: Int) {
            guard candidate != typed, seen.insert(candidate).inserted else { return }
            scored.append(Scored(
                word: candidate,
                score: log(Double(max(frequency, 1))) - alpha * cost
            ))
        }

        /// Score a candidate must beat to enter the two visible slots.
        func secondBestScore() -> Double {
            let top = scored.map(\.score).sorted(by: >)
            return top.count >= 2 ? top[1] : -.infinity
        }

        // Completions are cheap and their cost is capped: a prefix is likely
        // just an unfinished word, however long the remainder (iOS behaves
        // the same — long words complete readily from short prefixes).
        for completion in lexicon.completions(of: typed, limit: 6) {
            let missing = Double(completion.count - typed.count)
            add(completion,
                cost: 0.3 * min(missing, 3),
                frequency: lexicon.frequency(of: completion) ?? 1)
        }
        if let user = userLexicon {
            for completion in user.completions(of: typed, limit: 3) {
                let missing = Double(completion.count - typed.count)
                add(completion,
                    cost: 0.3 * min(missing, 3),
                    frequency: user.frequency(of: completion) ?? 1)
            }
        }

        // Corrections (skip for 1-2 letter words — too ambiguous, like iOS).
        // Candidates arrive frequency-sorted per bucket: once a candidate's
        // best possible score (cost floor 0.3) can't reach the visible slots,
        // the rest of its bucket can't either.
        if typed.count >= 3 {
            let typedUnits = EditDistance.prepare(typed)
            // User words first: the pool is tiny, no pruning needed.
            userLexicon?.enumerateCorrectionCandidates(for: typed) { candidate, frequency in
                let cost = EditDistance.weighted(typedUnits, candidate, cap: suggestMaxCost)
                if cost <= suggestMaxCost {
                    add(candidate, cost: cost, frequency: frequency)
                }
                return true
            }
            var threshold = secondBestScore()
            lexicon.enumerateCorrectionCandidates(for: typed) { candidate, frequency in
                let bestPossible = log(Double(max(frequency, 1))) - alpha * 0.3
                guard bestPossible >= threshold else { return false }
                let cost = EditDistance.weighted(typedUnits, candidate, cap: suggestMaxCost)
                if cost <= suggestMaxCost {
                    add(candidate, cost: cost, frequency: frequency)
                    threshold = secondBestScore()
                }
                return true
            }
        }

        scored.sort { $0.score > $1.score }
        let visible = Array(scored.prefix(2))

        // The bold (autocorrect) candidate: the best of the *visible* slots
        // within the safe replacement cost — not merely whatever ranked
        // first. (1-2 letter inputs are too ambiguous to ever force.)
        // Eligibility is judged by real edit distance even for candidates
        // that arrived as completions: their synthetic ranking cost is capped
        // at 0.9 regardless of how much is missing, which would force a bare
        // word onto its suffixed form (хасбилэгт → хасбилэгтийн) on space.
        // Capitalized unknown words are likely proper nouns (Хасбилэгт is one
        // extra-letter edit from the also-real name Хасбилэг) — only
        // near-certain fixes may arm: confusion/neighbor substitutions,
        // a transposition, or a single dropped vowel (all ≤ 0.7).
        let autoWord: String? = {
            guard !wordIsKnown, typed.count >= 3 else { return nil }
            let units = EditDistance.prepare(typed)
            var cap = autocorrectMaxCost(forTypedLength: typed.count)
            if word.first?.isUppercase == true {
                cap = min(cap, EditDistance.vowelOmissionCost)
            }
            return visible
                .filter { EditDistance.weighted(units, $0.word, cap: suggestMaxCost) <= cap }
                .max { $0.score < $1.score }?.word
        }()

        var result: [Suggestion] = [
            Suggestion(text: word, isAutocorrect: false, isLiteral: true, isQuoted: !wordIsKnown),
        ]
        for entry in visible {
            result.append(Suggestion(
                text: matchCase(of: word, to: entry.word),
                isAutocorrect: entry.word == autoWord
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
