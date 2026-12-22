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

/// Correction defects found in review, 2026-12-22.
@Suite struct CorrectionRegressionTests {

    /// The longest matching family tail (ны) can leave a stem that is not a
    /// word (иргэ); the shorter one (ы, on иргэн) still has the right twin.
    @Test(arguments: [("иргэны", "иргэний"), ("тэмцээны", "тэмцээний"),
                      ("багшын", "багшийн"), ("номийн", "номын")])
    func wrongHarmonySuffixFindsItsTwin(typed: String, expected: String) {
        let engine = CorrectionEngine(lexicon: Dictionaries.bundled())
        let suggestions = engine.suggestions(forCurrentWord: typed)
        #expect(suggestions.first { $0.isAutocorrect }?.text == expected,
                "got \(suggestions.map(\.text))")
    }

    @Test func aRemovedAbbreviationStaysRemoved() {
        let lexicon = MemoryLexicon(entries: [("сайн", 50_000)])
        let engine = CorrectionEngine(lexicon: lexicon, abbreviations: ["уих": "УИХ"],
                                      contextModel: nil, excludedWords: ["уих"])
        for typed in ["уих", "уи", "уихх", "уих-ын"] {
            let texts = engine.suggestions(forCurrentWord: typed).dropFirst().map(\.text)
            #expect(!texts.contains { $0.hasPrefix("УИХ") }, "\(typed): got \(texts)")
        }
    }

    @Test func aRemovedWordIsNotASentenceStarter() {
        let lexicon = MemoryLexicon(entries: [("би", 90), ("та", 80), ("энэ", 70), ("тэр", 60)])
        let engine = CorrectionEngine(lexicon: lexicon, abbreviations: [:],
                                      contextModel: nil, excludedWords: ["би"])
        #expect(engine.suggestions(forCurrentWord: "").map(\.text) == ["та", "энэ", "тэр"])
    }

    /// Two dropped ү and a swap: 2.1, inside the 2.2 cap, but the row before
    /// the swap is over it.
    @Test func aSwapAfterAnExpensiveRowIsStillFound() {
        #expect(abs(EditDistance.weighted("дргинй", "дүүргийн", cap: 2.2) - 2.1) < 1e-9)
    }

    /// The banded, table-driven DP against the textbook one, on random words.
    @Test func theFastDistanceMatchesTheTextbookOne() {
        func textbook(_ a: String, _ b: String) -> Double {
            let s = Array(a), t = Array(b)
            func omission(_ c: Character) -> Double { EditDistance.vowels.contains(c) ? 0.7 : 0.95 }
            var d = [[Double]](repeating: .init(repeating: 0, count: t.count + 1), count: s.count + 1)
            for i in 0...s.count { d[i][0] = Double(i) * 1.2 }
            for j in 1...t.count { d[0][j] = d[0][j - 1] + omission(t[j - 1]) }
            for i in 1...s.count {
                for j in 1...t.count {
                    let pair: Set<Character> = [s[i - 1], t[j - 1]]
                    var swap = s[i - 1] == t[j - 1] ? 0
                        : KeyAdjacency.confusions.contains(pair) ? 0.3
                        : KeyAdjacency.neighbors[s[i - 1]]?.contains(t[j - 1]) == true ? 0.6 : 1
                    if i == 1, j == 1 { swap *= 2 }
                    d[i][j] = min(d[i - 1][j - 1] + swap, d[i][j - 1] + omission(t[j - 1]), d[i - 1][j] + 1.2)
                    if i > 1, j > 1, s[i - 1] == t[j - 2], s[i - 2] == t[j - 1] {
                        d[i][j] = min(d[i][j], d[i - 2][j - 2] + 0.7)
                    }
                }
            }
            return d[s.count][t.count]
        }
        let letters = Array("абвгдеёжзийклмноөпрстуүфхцчшъыьэюя-")
        var state: UInt64 = 42
        func roll(_ n: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % n
        }
        for cap in [2.2, 3.0] {
            var within = 0
            for _ in 0..<4_000 {
                let word = (0..<(1 + roll(9))).map { _ in letters[roll(letters.count)] }
                var typo = word
                for _ in 0..<roll(4) {
                    switch roll(4) {
                    case 0 where typo.count > 1: typo.remove(at: roll(typo.count))
                    case 1: typo.insert(letters[roll(letters.count)], at: roll(typo.count + 1))
                    case 2 where typo.count > 1: typo.swapAt(0, 1 + roll(typo.count - 1))
                    default: typo[roll(typo.count)] = letters[roll(letters.count)]
                    }
                }
                let a = String(typo), b = String(word)
                let exact = textbook(a, b), fast = EditDistance.weighted(a, b, cap: cap)
                if exact <= cap - 1e-9 {
                    within += 1
                    #expect(abs(fast - exact) < 1e-9, "\(a) → \(b)")
                } else if exact > cap + 1e-9 {
                    #expect(fast > cap, "\(a) → \(b)")
                }
            }
            #expect(within > 1_000, "the sample must exercise the interesting range")
        }
    }

    /// A twin found only behind a longer tail must not un-know a form the case
    /// grammar vouches for.
    @Test func aValidInflectionOutranksAFallbackTwin() {
        let lexicon = MemoryLexicon(entries: [("клуб", 44_697), ("клубууд", 2_059), ("клубуудээ", 6)])
        let engine = CorrectionEngine(lexicon: lexicon, abbreviations: [:], contextModel: nil)
        let suggestions = engine.suggestions(forCurrentWord: "клубуудаа")
        #expect(!suggestions[0].isQuoted)
        #expect(!suggestions.contains { $0.isAutocorrect }, "got \(suggestions.map(\.text))")
    }
}
