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
