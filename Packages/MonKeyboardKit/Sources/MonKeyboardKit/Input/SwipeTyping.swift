import Foundation

/// Everything between a finished stroke and a word in the text: the learned
/// touch offset, the decoder, the previous words, and what the user has
/// corrected before. The keyboard extension and the app's Lab both type
/// through this, so a swipe reads the same in either.
public final class SwipeTyping {

    /// What one swipe did, for the recorder and the diagnostics overlay.
    public struct Outcome {
        /// As ranked when written; the first is the word in the text.
        public let candidates: [GestureCandidate]
        /// The word as cased on screen.
        public let committed: String
        /// What this swipe rewrote the one before it to, if it did.
        public let revisedPrevious: String?
        /// The offset taken out of the stroke before decoding.
        public let touchOffset: TouchOffset
    }

    private let input: InputController
    private let model: ContextModel?
    private let build: ([String: Int], Set<String>) -> GestureDecoder?

    /// What the user has corrected. `onLesson` reports each change to keep.
    public var memory = SwipeMemory()
    public var onLesson: ((SwipeMemory.Change) -> Void)?
    public var touchOffset = TouchOffset()
    public var onTouchOffset: ((TouchOffset) -> Void)?

    private var personal: [String: Int] = [:]
    private var excluded: Set<String> = []
    private var decoderCache: GestureDecoder?
    /// The last swipe and the word it was read as.
    private var last: (stroke: GestureStroke, word: String)?

    public init(
        input: InputController, model: ContextModel? = ContextModel.bundled,
        decoder build: @escaping ([String: Int], Set<String>) -> GestureDecoder? = {
            GestureDecoder.bundled(personal: $0, excluding: $1)
        }
    ) {
        self.input = input
        self.model = model
        self.build = build
    }

    /// The user's words with the frequency each counts as, and the ones they
    /// removed. The decoder is rebuilt, on the next swipe, only if these moved.
    public func setVocabulary(personal: [String: Int], excluding: Set<String>) {
        guard personal != self.personal || excluding != excluded else { return }
        self.personal = personal
        excluded = excluding
        decoderCache = nil
    }

    private var decoder: GestureDecoder? {
        if decoderCache == nil { decoderCache = build(personal, excluded) }
        return decoderCache
    }

    // MARK: Swiping

    /// Show what the stroke reads as so far.
    public func preview(_ stroke: GestureStroke) {
        guard let decoder else { return }
        let corrected = touchOffset.correcting(stroke)
        let ranked = GestureContext.rerank(decoder.decode(corrected, limit: GestureContext.depth),
                                           context: input.precedingWords, model: model, decoder: decoder)
        input.previewGesture(memory.adjusting(ranked, for: corrected))
    }

    /// Write the stroke's word. Nil when it reads as nothing.
    public func commit(_ stroke: GestureStroke) -> Outcome? {
        guard let decoder else {
            input.clearGesturePreview()
            return nil
        }
        let offset = touchOffset
        let corrected = offset.correcting(stroke)
        // Deeper than the bar shows: the previous words re-sort the shortlist.
        let raw = decoder.decode(corrected, limit: GestureContext.depth)
        var candidates = GestureContext.rerank(raw, context: input.precedingWords,
                                               model: model, decoder: decoder)
        // Post-correction: this swipe is evidence about the one before it. If
        // the pair reads better with another of that swipe's candidates,
        // rewrite it before writing this one.
        var revisedPrevious: String?
        if !raw.isEmpty, let previous = input.revisableGesture {
            let revision = GestureContext.revise(
                previous: previous.candidates, committed: previous.word,
                context: previous.context, current: raw, model: model, decoder: decoder
            )
            if revision.previousWord != previous.word {
                input.reviseGesture(to: revision.previousWord)
                revisedPrevious = revision.previousWord
            }
            candidates = revision.current
        }
        candidates = memory.adjusting(candidates, for: corrected).filter { !excluded.contains($0.word) }
        guard let best = candidates.first else {
            input.clearGesturePreview()
            return nil
        }
        input.applyGesture(candidates)
        last = (corrected, best.word)
        touchOffset.learn(from: corrected, word: best.word)
        onTouchOffset?(touchOffset)
        return Outcome(
            candidates: candidates,
            committed: input.currentWord.isEmpty ? best.word : input.currentWord,
            revisedPrevious: revisedPrevious, touchOffset: offset
        )
    }

    // MARK: Being corrected

    /// The last swipe meant `word`: picked from the bar in place of what was
    /// written, or entered after pressing the button beside the bar.
    public func correct(to word: String) {
        guard let last, last.word != word.lowercased() else { return }
        self.last = nil
        for change in [memory.unlearn(last.stroke, as: last.word), memory.learn(last.stroke, as: word)] {
            if let change { onLesson?(change) }
        }
    }

    /// The user removed the word from their dictionary.
    public func forget(_ word: String) {
        memory.forget(word)
        input.forgetGestureCandidate(word)
    }
}
