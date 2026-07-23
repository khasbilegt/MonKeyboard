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
        // 7+ letters typed: the best visible candidate arms even at higher
        // edit cost — an unknown word that long is nearly always a typo.
        ("хэжгьэй", "хэрэгтэй"),
    ])
    func goldenCorrectionsOnCorpus(typo: String, expected: String) {
        let engine = CorrectionEngine(lexicon: lexicon)
        let auto = engine.suggestions(forCurrentWord: typo).first { $0.isAutocorrect }
        #expect(auto?.text == expected,
                "\(typo): got \(engine.suggestions(forCurrentWord: typo).map(\.text))")
    }

    @Test func knownWordsStillNeverAutocorrect() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for word in ["сайн", "байна", "монгол", "гэж", "юм"] {
            #expect(!engine.suggestions(forCurrentWord: word).contains { $0.isAutocorrect },
                    Comment(rawValue: word))
        }
    }

    /// Capitalized unknown words (names, typed as names are) must stay
    /// untouched: the corpus contains sibling names one edit apart
    /// (Хасбилэг/Хасбилэгт), so only near-certain fixes may arm.
    @Test func unknownNamesNeverAutocorrect() {
        let engine = CorrectionEngine(lexicon: lexicon)
        for word in ["Хасбилэгт", "Цэрэнбямбаа", "Мөнхтулга"] {
            #expect(!engine.suggestions(forCurrentWord: word).contains { $0.isAutocorrect },
                    Comment(rawValue: word))
        }
    }

    /// Keyboard launch budget: the dictionary loads on the extension's
    /// critical path — mmap + bucket index must stay well under 150 ms.
    @Test func dictionaryLoadUnderBudget() throws {
        let url = try #require(Bundle.module.url(forResource: "main", withExtension: "dict"))
        let start = ContinuousClock.now
        let lexicon = try BinaryLexicon(url: url)
        let elapsed = start.duration(to: .now)
        #expect(lexicon.count > 50_000)
        // The real gate is the release build (the extension ships -O, where
        // the 300k dictionary loads in ~25 ms). Debug is 10-20x slower on
        // the byte scan (~2.6 s at 300k words), so there it is only a
        // catastrophic-regression smoke check.
        #if DEBUG
        let budget = Duration.milliseconds(6000)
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
        let start = ContinuousClock.now
        for input in inputs {
            _ = engine.suggestions(forCurrentWord: input)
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
