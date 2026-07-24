import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct ContextModelTests {

    @Test func bundledModelLoadsAndDiscriminates() throws {
        let model = try #require(ContextModel.bundled, "context.lm missing")
        let after = try #require(model.score(word: "байна", context: ["сайн"]))
        let wrong = try #require(model.score(word: "байдал", context: ["сайн"]))
        #expect(after > wrong + 2,
                "context must strongly prefer байна after сайн (got \(after) vs \(wrong))")
        #expect(model.score(word: "БОАЖЯ", context: ["сайн"]) == nil,
                "outside-vocabulary words report nil for unigram fallback")
    }

    /// Context flips the ranking: with unigram frequencies rigged so байдал
    /// dominates, the preceding word сайн must still surface байна first.
    @Test func contextOutranksUnigramFrequency() {
        let lexicon = MemoryLexicon(entries: [("байдал", 10_000_000), ("байна", 1_000)])
        let engine = CorrectionEngine(lexicon: lexicon)

        let bare = engine.suggestions(forCurrentWord: "бай").dropFirst().first?.text
        #expect(bare == "байдал", "without context the rigged unigram wins: \(String(describing: bare))")

        let contextual = engine.suggestions(forCurrentWord: "бай", context: ["сайн"])
            .dropFirst().first?.text
        #expect(contextual == "байна", "after сайн the trigram must win: \(String(describing: contextual))")
    }

    @Test func nextWordPredictionAfterCommittedWord() {
        let lexicon = MemoryLexicon(entries: [("би", 1000), ("та", 900), ("энэ", 800)])
        let engine = CorrectionEngine(lexicon: lexicon)

        let after = engine.suggestions(forCurrentWord: "", context: ["сайн"]).map(\.text)
        #expect(after.contains("байна"), "got \(after)")
        #expect(after.first == "дурын", "news-corpus bigram order: \(after)")

        // Unknown previous word → static starters, none armed.
        let fallback = engine.suggestions(forCurrentWord: "", context: ["жждл"])
        #expect(fallback.map(\.text).allSatisfy { ["би", "та", "энэ"].contains($0) })
        #expect(!fallback.contains { $0.isAutocorrect })
    }

    @Test func precedingWordsExtraction() {
        #expect(InputController.precedingWords(of: "сайн байна уу") == ["сайн", "байна"])
        #expect(InputController.precedingWords(of: "Тэр явсан. Би") == [])
        #expect(InputController.precedingWords(of: "би явна ") == ["би", "явна"])
        #expect(InputController.precedingWords(of: "нэг хоёр гурав дөрөв") == ["хоёр", "гурав"])
        #expect(InputController.precedingWords(of: "гар") == [])
        #expect(InputController.precedingWords(of: "") == [])
    }
}
