import Foundation

/// Context-aware reranking of swipe candidates.
///
/// The decoder's score carries a unigram prior (`frequency · ln f`). With the
/// previous words known, that prior is swapped for the trigram's conditional
/// probability on the same scale — exactly what `CorrectionEngine` does for
/// typed words — and the shortlist is re-sorted. Measured on the owner's 384
/// recorded strokes (2026-09-27): 70.8% → 79.9% top-1 at weight 0.5, 38
/// misses fixed, 3 broken; the bench's `--context` reproduces it.
public enum GestureContext {

    /// The engine's corpus size, so ln P + ln N is comparable to ln f.
    static let lnCorpusTokens = log(806_832_999.0)

    /// Strength of the swap; 0 leaves the decoder's ranking untouched.
    public static let defaultWeight = 0.5
    /// Candidates worth asking the decoder for, so the rerank has room to
    /// promote a word from below the bar's three slots.
    public static let depth = 8

    /// Re-sort `candidates` for `context` (the preceding words, oldest
    /// first, as `InputController.precedingWords` produces them). Candidates
    /// the model does not know keep their unigram prior, so the two coexist
    /// in one ranking. Empty context or a nil model returns the input.
    public static func rerank(_ candidates: [GestureCandidate],
                              context: [String],
                              model: ContextModel?,
                              decoder: GestureDecoder,
                              weight: Double = defaultWeight) -> [GestureCandidate] {
        // Even a single candidate is rescored: the order cannot change, but
        // `revise` compares scores across contexts.
        guard weight > 0, !context.isEmpty, let model, !candidates.isEmpty else { return candidates }
        let rescored = candidates.map { candidate -> GestureCandidate in
            guard let lnFrequency = decoder.logFrequency(of: candidate.word),
                  let logProbability = model.score(word: candidate.word, context: context)
            else { return candidate }
            let swapped = (logProbability * log(10.0) + lnCorpusTokens) - lnFrequency
            return GestureCandidate(word: candidate.word, score: candidate.score + weight * swapped)
        }
        return rescored.sorted { $0.score > $1.score }
    }

    // MARK: - Post-correction

    /// Words of the previous swipe's shortlist considered for revision.
    public static let revisionBreadth = 4
    /// How much better (in score units) the best pair must be than the pair
    /// that keeps the previous word, before the previous word is rewritten.
    /// Rewriting a word the user has already seen is costly when wrong, so
    /// the bar is above zero.
    public static let revisionMargin = 0.5

    /// Reconsider the previous swipe now that the next one is known.
    ///
    /// The previous swipe was ranked with only the words before it. The word
    /// after it is strong evidence too — Gboard measured this one step as its
    /// largest single accuracy win — so each of its top `breadth` candidates
    /// is paired with the current swipe reranked as if that candidate stood
    /// before it, and the pairs compete on their summed scores. The previous
    /// word changes only when another pair beats the one keeping it by
    /// `margin`.
    ///
    /// - Parameters:
    ///   - previous: the previous swipe's candidates as ranked at its commit.
    ///   - committed: the word that commit wrote (any case).
    ///   - context: the words before the previous one, oldest first.
    ///   - current: the current swipe's candidates straight from the decoder.
    /// - Returns: the word the previous swipe should now read (lowercase, or
    ///   `committed` unchanged), and the current swipe's candidates ranked
    ///   behind that word.
    public static func revise(previous: [GestureCandidate],
                              committed: String,
                              context: [String],
                              current: [GestureCandidate],
                              model: ContextModel?,
                              decoder: GestureDecoder,
                              weight: Double = defaultWeight,
                              breadth: Int = revisionBreadth,
                              margin: Double = revisionMargin)
        -> (previousWord: String, current: [GestureCandidate]) {
        func ranked(after word: String) -> [GestureCandidate] {
            rerank(current, context: Array((context + [word]).suffix(2)),
                   model: model, decoder: decoder, weight: weight)
        }
        let kept = committed.lowercased()
        let keptRanking = ranked(after: kept)
        guard model != nil, let keptPrevious = previous.first(where: { $0.word == kept }),
              let keptCurrent = keptRanking.first else {
            return (committed, keptRanking)
        }
        let keptScore = keptPrevious.score + keptCurrent.score
        var best: (word: String, score: Double, ranking: [GestureCandidate])?
        for candidate in previous.prefix(breadth) where candidate.word != kept {
            let ranking = ranked(after: candidate.word)
            guard let top = ranking.first else { continue }
            let score = candidate.score + top.score
            if score > (best?.score ?? -.infinity) { best = (candidate.word, score, ranking) }
        }
        if let best, best.score > keptScore + margin {
            return (best.word, best.ranking)
        }
        return (committed, keptRanking)
    }
}
