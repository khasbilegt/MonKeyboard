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
        #expect(elapsed < .milliseconds(16), "avg \(elapsed) per keystroke")
    }
}
