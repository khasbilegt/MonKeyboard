import Foundation
import Testing
@testable import MonKeyboardKit

/// Golden tests against the real corpus-built main.dict — the M2 exit
/// criterion. If a dictionary rebuild regresses these, the build is bad.
@Suite struct BundledDictionaryTests {

    let lexicon = Dictionaries.bundled()

    @Test func corpusDictionaryIsLoaded() {
        #expect(lexicon is BinaryLexicon, "main.dict missing — fell back to seed")
        #expect(lexicon.count > 50_000)
    }

    @Test func coreVocabularyPresent() {
        for word in ["сайн", "байна", "монгол", "өнөөдөр", "баярлалаа",
                     "төгрөг", "улаанбаатар", "хүн", "хэл", "сургууль"] {
            #expect(lexicon.contains(word), Comment(rawValue: word))
        }
    }

    @Test(arguments: [
        ("саин", "сайн"),
        ("баина", "байна"),
        ("онөөдөр", "өнөөдөр"),
        ("сайхн", "сайхан"),
        ("монгл", "монгол"),
        ("баярлала", "баярлалаа"),
        // Unknown words always arm the best visible candidate (owner
        // policy), regardless of length or capitalization.
        ("хэжгьэй", "хэрэгтэй"),
        ("Хэжгьэй", "Хэрэгтэй"),
        ("байгу", "байна"),
        // Wrong-harmony suffixes are harmony shadows: dropped from the
        // dictionary at build time so the correction path owns them.
        ("багшын", "багшийн"),
        ("номийн", "номын"),
    ])
    func goldenCorrectionsOnCorpus(typo: String, expected: String) {
        let engine = CorrectionEngine(lexicon: lexicon)
        let auto = engine.suggestions(forCurrentWord: typo).first { $0.isAutocorrect }
        #expect(auto?.text == expected,
                "\(typo): got \(engine.suggestions(forCurrentWord: typo).map(\.text))")
    }

    /// Misspellings the corpus brought in as words. While they were known the
    /// keyboard suggested them and never corrected them (owner report,
    /// 2026-12-22).
    @Test(arguments: [
        ("баына", "байна"), ("гарья", "гаръя"), ("бодьё", "бодъё"),
        ("явья", "явъя"), ("сургуль", "сургууль"), ("монхол", "монгол"),
        ("хйиж", "хийж"),
        ("шаарлагатай", "шаардлагатай"), ("үйчилгээний", "үйлчилгээний"),
    ])
    func corpusMisspellingsAreCorrected(typo: String, expected: String) {
        #expect(!lexicon.contains(typo))
        let engine = CorrectionEngine(lexicon: lexicon)
        let auto = engine.suggestions(forCurrentWord: typo).first { $0.isAutocorrect }
        #expect(auto?.text == expected,
                "\(typo): got \(engine.suggestions(forCurrentWord: typo).map(\.text))")
    }

    /// The owner's removed list of 2026-12-22, and a dropped first letter: gone
    /// from the dictionary, though too far from the right word to correct.
    @Test func reportedMisspellingsAreNotWords() {
        for word in ["улсбн", "байсаг", "байшаа", "баых", "хамбилэг", "нв", "мэп", "юс", "гь",
                     "йлчилгээний", "йлдвэр"] {
            #expect(!lexicon.contains(word), Comment(rawValue: word))
        }
    }

    /// Real words one slip from a far more common one: the typo clean-up must
    /// leave them alone (tools/lists/keep-words.txt).
    @Test func rareRealWordsSurviveTheTypoCleanup() {
        for word in ["тахиа", "гүрэх", "саагч", "дахих", "гээж", "гуульд", "үгүүлэн",
                     "өнхөрөх", "хүлэхэд", "гинжлэх", "төсвүүдийн", "өтлөлтийг",
                     "төгсбилэг", "ганбилэг"] {
            #expect(lexicon.contains(word), Comment(rawValue: word))
        }
    }

    @Test func knownWordsStillNeverAutocorrect() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for word in ["сайн", "байна", "монгол", "гэж", "юм"] {
            #expect(!engine.suggestions(forCurrentWord: word).contains { $0.isAutocorrect },
                    Comment(rawValue: word))
        }
    }

    /// Abbreviations display and correct to their canonical uppercase form:
    /// lowercase input arms the uppercase (even at 2 letters — exact keys
    /// are unambiguous), while typing the canonical form stays untouched.
    @Test func abbreviationsAutocorrectToUppercase() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for (typed, canonical) in [("боажя", "БОАЖЯ"), ("уих", "УИХ"), ("уб", "УБ"),
                                   ("уих-ын", "УИХ-ын")] {
            let suggestions = engine.suggestions(forCurrentWord: typed)
            let auto = suggestions.first { $0.isAutocorrect }
            #expect(auto?.text == canonical,
                    "\(typed): got \(suggestions.map(\.text))")
        }
        #expect(!engine.suggestions(forCurrentWord: "БОАЖЯ").contains { $0.isAutocorrect })
    }

    /// Real words whose spelling doubles as an acronym (уу ends half of all
    /// questions) must stay ordinary dictionary words — the case-ratio
    /// curation keeps them out of abbreviations.txt.
    @Test func abbreviationLookalikeWordsStayWords() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for word in ["уу", "тус", "аж", "эх", "мэт"] {
            #expect(!engine.suggestions(forCurrentWord: word).contains { $0.isAutocorrect },
                    Comment(rawValue: word))
        }
    }

    /// Valid case inflections the dictionary never enumerated must not be
    /// autocorrected: the case-grammar validator treats dict-stem + valid
    /// case suffix as known. (These forms are verified absent from
    /// main.dict — if a rebuild ships them, swap in rarer examples.)
    @Test func unseenValidInflectionsNeverAutocorrect() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for word in ["хасбилэгтэд", "хасбилэгттэй", "цэрэнбямбаад"] {
            let suggestions = engine.suggestions(forCurrentWord: word)
            #expect(!suggestions.contains { $0.isAutocorrect },
                    "\(word): got \(suggestions.map(\.text))")
        }
    }

    /// Since unknown words always arm (owner policy), name safety rests on
    /// the supplementary name list making names KNOWN: the corpus contains
    /// sibling names one edit apart (Хасбилэг/Хасбилэгт), and a known word
    /// is never autocorrected. If this fails, the name supplement is missing
    /// from the dictionary build.
    @Test func namesFromSupplementNeverAutocorrect() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for word in ["Хасбилэгт", "Цэрэнбямбаа", "Мөнхтулга"] {
            #expect(!engine.suggestions(forCurrentWord: word).contains { $0.isAutocorrect },
                    Comment(rawValue: word))
        }
    }

    /// Keyboard launch budget: the dictionary loads on the extension's
    /// critical path — mmap + bucket index must stay well under 150 ms.
    @Test func dictionaryLoadUnderBudget() throws {
        let url = try #require(SharedData.url("main", "dict"))
        let start = ContinuousClock.now
        let lexicon = try BinaryLexicon(url: url)
        let elapsed = start.duration(to: .now)
        #expect(lexicon.count > 50_000)
        // The real gate is the release build (the extension ships -O, where
        // the 690k dictionary loads in ~50 ms). Debug is 10-20x slower on
        // the byte scan (~7 s at 690k words), so there it is only a
        // catastrophic-regression smoke check.
        #if DEBUG
        let budget = Duration.milliseconds(15000)
        #else
        let budget = Duration.milliseconds(150)
        #endif
        #expect(elapsed < budget, "load took \(elapsed)")
    }

    /// Keyboard latency budget: full suggestion pass (completions +
    /// corrections over the 70k dictionary) must stay well under a frame.
    @Test func suggestionLatencyUnderBudget() {
        let engine = CorrectionEngine(lexicon: lexicon)
        // warm the mmap
        _ = engine.suggestions(forCurrentWord: "байгаа")

        let inputs = ["са", "саи", "саин", "байгу", "монголы", "улаанбаата", "хө"]
        let context = ["сайн", "явж"]  // LM path runs on every candidate
        let start = ContinuousClock.now
        for input in inputs {
            _ = engine.suggestions(forCurrentWord: input, context: context)
        }
        let elapsed = start.duration(to: .now) / inputs.count
        // Frame budget applies to the shipped (-O) build; debug runs ~10x
        // slower and only smoke-checks.
        #if DEBUG
        let budget = Duration.milliseconds(100)
        #else
        let budget = Duration.milliseconds(16)
        #endif
        #expect(elapsed < budget, "avg \(elapsed) per keystroke")
    }
}
