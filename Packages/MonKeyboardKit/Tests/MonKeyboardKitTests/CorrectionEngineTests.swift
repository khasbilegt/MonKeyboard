import Testing
@testable import MonKeyboardKit

@Suite struct CorrectionEngineTests {

    let engine = CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())

    @Test func seedLexiconLoads() {
        let lexicon = MemoryLexicon.bundledSeed()
        #expect(lexicon.count > 150)
        #expect(lexicon.contains("сайн"))
        #expect(lexicon.contains("Сайн")) // case-insensitive
    }

    // MARK: - Golden corrections: typo → expected autocorrect

    @Test(arguments: [
        ("саин", "сайн"),        // й↔и confusion
        ("баина", "байна"),      // й↔и mid-word
        ("онөөдөр", "өнөөдөр"),  // о↔ө confusion
        ("сайхн", "сайхан"),     // dropped letter
        ("номм", "ном"),         // doubled letter
        ("баярлала", "баярлалаа"), // dropped trailing long vowel
        ("монгл", "монгол"),     // dropped letter mid-word
        ("уучлаарай", "уучлаарай"), // already correct → no autocorrect
    ])
    func goldenCorrections(typo: String, expected: String) {
        let suggestions = engine.suggestions(forCurrentWord: typo)
        if typo == expected {
            // Known word: literal first, nothing flagged for autocorrect.
            #expect(suggestions.first?.text == typo)
            #expect(!suggestions.contains { $0.isAutocorrect })
        } else {
            let auto = suggestions.first { $0.isAutocorrect }
            #expect(auto?.text == expected, "\(typo): got \(suggestions.map(\.text))")
        }
    }

    @Test func literalTypedStringIsAlwaysFirst() {
        let suggestions = engine.suggestions(forCurrentWord: "саин")
        #expect(suggestions.first?.text == "саин")
        #expect(suggestions.first?.isAutocorrect == false)
    }

    @Test func completionsForPrefix() {
        let suggestions = engine.suggestions(forCurrentWord: "сай")
        let texts = suggestions.map(\.text)
        // Most frequent completion offered (and, like iOS, a confident
        // prefix does autocorrect to the full word on space).
        #expect(texts.contains("сайн"), "got \(texts)")
    }

    @Test func capitalizationIsPreserved() {
        let suggestions = engine.suggestions(forCurrentWord: "Саин")
        let auto = suggestions.first { $0.isAutocorrect }
        #expect(auto?.text == "Сайн")
    }

    @Test func literalQuotedOnlyWhenWordIsUnknown() {
        let lexicon = MemoryLexicon(entries: [("ном", 1000), ("сайн", 1000)])
        let engine = CorrectionEngine(lexicon: lexicon)

        let known = engine.suggestions(forCurrentWord: "ном").first
        #expect(known?.isLiteral == true)
        #expect(known?.isQuoted == false, "a dictionary word must render unquoted")

        let novel = engine.suggestions(forCurrentWord: "жждл").first
        #expect(novel?.isLiteral == true)
        #expect(novel?.isQuoted == true, "an unrecognized word keeps the quotes")
    }

    @Test func knownWordsNeverAutocorrect() {
        for word in ["сайн", "байна", "монгол", "өнөөдөр"] {
            let suggestions = engine.suggestions(forCurrentWord: word)
            #expect(!suggestions.contains { $0.isAutocorrect }, Comment(rawValue: word))
        }
    }

    @Test func shortWordsNeverAutocorrect() {
        // 1-2 letter inputs are too ambiguous to force-correct.
        for word in ["с", "са", "аь", "юы"] {
            let suggestions = engine.suggestions(forCurrentWord: word)
            #expect(!suggestions.contains { $0.isAutocorrect }, Comment(rawValue: word))
        }
    }

    @Test func gibberishGetsNoConfidentCorrection() {
        let suggestions = engine.suggestions(forCurrentWord: "фцужз")
        #expect(!suggestions.contains { $0.isAutocorrect })
    }

    // MARK: - Adjacency & distance sanity

    @Test func confusionCheaperThanNeighborCheaperThanRandom() {
        let confusion = EditDistance.weighted("сайн", "саин")
        let random = EditDistance.weighted("сайн", "сажн")
        #expect(confusion < random)
        #expect(KeyAdjacency.substitutionCost("х", "р") == 0.6) // neighbors
        #expect(KeyAdjacency.substitutionCost("ө", "о") == 0.3) // confusion
        #expect(KeyAdjacency.substitutionCost("ф", "ю") == 1.0) // unrelated
    }

    @Test func transpositionIsCheap() {
        #expect(EditDistance.weighted("сйан", "сайн") == 0.7)
    }
}
