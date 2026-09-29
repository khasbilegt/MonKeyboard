import Testing
@testable import MonKeyboardKit

/// User words and shortcuts flowing through the engine and input controller.
@Suite struct UserDataEngineTests {

    private var engine: CorrectionEngine {
        CorrectionEngine(
            lexicon: MemoryLexicon.bundledSeed(),
            userLexicon: MemoryLexicon(entries: [("оюутэлмэн", 40_000)])
        )
    }

    /// REGRESSION: the literal slot used to be exempt from long-press removal
    /// on the theory that it is "the user's own text, not a dictionary entry".
    /// That was backwards. When a dictionary typo is typed it lands in exactly
    /// that slot, unquoted (= known) and with nothing armed to autocorrect it —
    /// so the entries you actually notice were the ones you could not remove.
    /// The test is quoted-ness (known or not), never which slot it is.
    @Test func knownTypedWordIsRemovableFromTheLiteralSlot() {
        let engine = CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        let literal = engine.suggestions(forCurrentWord: "байна")[0]
        #expect(literal.isLiteral)
        #expect(!literal.isQuoted, "a known word shows unquoted")
        #expect(literal.isRemovable)
    }

    @Test func unknownTypedWordIsNotRemovable() {
        let engine = CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        let literal = engine.suggestions(forCurrentWord: "зжщыв")[0]
        #expect(literal.isLiteral)
        #expect(literal.isQuoted, "an unknown word shows quoted")
        #expect(!literal.isRemovable, "nothing in the dictionary to remove")
    }

    @Test func dictionaryCandidatesStayRemovable() {
        let engine = CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        let candidates = engine.suggestions(forCurrentWord: "бай").dropFirst()
        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { $0.isRemovable })
        #expect(!Suggestion(text: "").isRemovable, "empty slots are inert")
    }

    /// Excluding a dictionary word (long-press on the suggestion) must remove
    /// it from every candidate channel AND stop it counting as known, so
    /// typing it autocorrects to a real word instead of standing as-is.
    @Test func excludedWordIsNeitherSuggestedNorKnown() {
        let excluding = CorrectionEngine(
            lexicon: MemoryLexicon.bundledSeed(),
            excludedWords: ["байх"]
        )
        #expect(!excluding.contains("байх"))
        #expect(!excluding.contains("Байх"), "case-insensitive")
        // Not offered as a completion of a shared prefix…
        #expect(!excluding.suggestions(forCurrentWord: "бай").map(\.text).contains("байх"))
        // …nor as a correction of a near miss.
        #expect(!excluding.suggestions(forCurrentWord: "байг").map(\.text).contains("байх"))
        // Still reachable for everyone who has not excluded it.
        let plain = CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        #expect(plain.contains("байх"))
    }

    /// REGRESSION (owner, 0.1.1 127): removing баына did nothing. It is a
    /// dictionary typo that case grammar ALSO accepts (ба + -ына), and that
    /// path ignored the removal, so the word still showed unquoted and was
    /// never corrected. The real dictionary, because the seed lexicon lacks
    /// the stem that makes it grammatical.
    @Test func removedWordStaysRemovedEvenWhenCaseGrammarAcceptsIt() {
        let lexicon = Dictionaries.bundled()
        #expect(CaseGrammar.validates("баына", lexicon: lexicon),
                "premise: grammar vouches for the typo")
        let excluding = CorrectionEngine(lexicon: lexicon, excludedWords: ["баына"])
        let suggestions = excluding.suggestions(forCurrentWord: "баына", context: [])
        #expect(suggestions[0].isQuoted, "a removed word must read as unknown")
        #expect(!suggestions[0].isRemovable, "nothing left to remove")
        #expect(suggestions.first { $0.isAutocorrect }?.text == "байна",
                "got \(suggestions.map(\.text))")
        #expect(!suggestions.dropFirst().map(\.text).contains("баына"))
    }

    /// The same, end to end: once removed, typing the word and a space
    /// corrects it, instead of leaving it standing as a known word.
    @Test func removedWordAutocorrectsOnSpace() {
        let proxy = BufferTextProxy()
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: Dictionaries.bundled(), excludedWords: ["баына"])
        )
        for letter in "баына" { controller.handle(.input(String(letter))) }
        controller.handle(.space)
        // Capitalised: it is the first word, and the fix keeps the typed case.
        #expect(proxy.textBeforeCursor == "Байна ", "got \(proxy.textBeforeCursor ?? "nil")")
    }

    @Test func excludingOneWordLeavesOthersRankable() {
        let excluding = CorrectionEngine(
            lexicon: MemoryLexicon.bundledSeed(),
            excludedWords: ["байх"]
        )
        let texts = excluding.suggestions(forCurrentWord: "бай").map(\.text)
        #expect(texts.contains("байна"), "got \(texts)")
    }

    @Test func userWordIsKnownAndNeverAutocorrected() {
        #expect(engine.contains("оюутэлмэн"))
        #expect(engine.contains("Оюутэлмэн"))
        let suggestions = engine.suggestions(forCurrentWord: "оюутэлмэн")
        #expect(!suggestions.contains { $0.isAutocorrect })
    }

    @Test func userWordCompletes() {
        let texts = engine.suggestions(forCurrentWord: "оюутэ").map(\.text)
        #expect(texts.contains("оюутэлмэн"), "got \(texts)")
    }

    @Test func typoOfUserWordCorrects() {
        // ү↔у confusion inside a personal word
        let auto = engine.suggestions(forCurrentWord: "оюүтэлмэн").first { $0.isAutocorrect }
        #expect(auto?.text == "оюутэлмэн")
    }

    @Test func shortcutExpandsOnSpaceAndReverts() {
        let proxy = BufferTextProxy()
        let controller = InputController(proxy: proxy, engine: engine)
        controller.shortcuts = ["бб": "Баярлалаа"]

        for letter in ["б", "б"] { controller.handle(.input(letter)) }
        controller.handle(.space)
        #expect(proxy.buffer == "Баярлалаа ") // trigger was "Бб" (auto-shift), matched case-insensitively

        controller.handle(.backspace) // revert restores the literal trigger
        #expect(proxy.buffer == "Бб")
    }

    @Test func shortcutWinsOverAutocorrect() {
        let proxy = BufferTextProxy()
        proxy.insertText("аа ") // avoid auto-shift for a clean lowercase trigger
        let controller = InputController(proxy: proxy, engine: engine)
        // "саин" would autocorrect to "сайн", but the user made it a shortcut.
        controller.shortcuts = ["саин": "Сайн байна уу"]
        for letter in ["с", "а", "и", "н"] { controller.handle(.input(letter)) }
        controller.handle(.space)
        #expect(proxy.buffer == "аа Сайн байна уу ")
    }
}
