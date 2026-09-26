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
        guard weight > 0, !context.isEmpty, let model, candidates.count > 1 else { return candidates }
        let rescored = candidates.map { candidate -> GestureCandidate in
            guard let lnFrequency = decoder.logFrequency(of: candidate.word),
                  let logProbability = model.score(word: candidate.word, context: context)
            else { return candidate }
            let swapped = (logProbability * log(10.0) + lnCorpusTokens) - lnFrequency
            return GestureCandidate(word: candidate.word, score: candidate.score + weight * swapped)
        }
        return rescored.sorted { $0.score > $1.score }
    }
}
