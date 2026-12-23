import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct TransliterationMapTests {

    let map = TransliterationMap.default

    @Test(arguments: [
        ("sain", "саин"),          // table alone: i → и, the dictionary picks й
        ("bayarlalaa", "баярлалаа"),
        ("tsag", "цаг"),
        ("chi", "чи"),
        ("shine", "шинэ"),
        ("hool", "хоол"),
        ("khool", "хоол"),
        ("xar", "хар"),
        ("juram", "журам"),
        ("yum", "юм"),
        ("yavna", "явна"),
        ("yor", "ёр"),
        ("undur", "ундур"),        // u alone renders у; ү/ө need the dictionary
    ])
    func deterministicRender(latin: String, expected: String) {
        #expect(map.render(latin) == expected)
    }

    @Test func readingsCoverVowelAmbiguity() {
        // Silent letters aside (they multiply the lattice without a dictionary).
        let readings = map.readings(of: "uildver") { !$0.contains("ь") && !$0.contains("ъ") }
        let words = Set(readings.map(\.cyrillic))
        #expect(words.contains("үйлдвэр"))
        #expect(words.contains("уилдвер"))
        // Canonical spellings cost nothing (ү, й and э are all canonical for
        // u, i, e); reading "e" as е is a non-canonical spelling and costs.
        let canonical = readings.first { $0.cyrillic == "үйлдвэр" }
        #expect(canonical?.cost == 0)
        let alternative = readings.first { $0.cyrillic == "уилдвер" }
        #expect((alternative?.cost ?? 0) > 0)
    }

    @Test func readingsArePrunedByAcceptor() {
        let lexicon = MemoryLexicon.bundledSeed()
        let readings = map.readings(of: "sain") { lexicon.hasWords(withPrefix: $0) }
        #expect(readings.map(\.cyrillic).contains("сайн"))
        #expect(!readings.map(\.cyrillic).contains("саын"))
    }

    @Test func digraphsAreTriedLongestFirstButBothWays() {
        // "sh" is ш, but с+х is also a reading — the dictionary decides.
        let readings = map.readings(of: "ash") { _ in true }
        let words = Set(readings.map(\.cyrillic))
        #expect(words.contains("аш"))
        #expect(words.contains("асх"))
    }

    @Test func silentLettersMayBeInserted() {
        // Chat-Latin leaves ъ out: "bolyo" must still reach болъё.
        let readings = map.readings(of: "bolyo") { _ in true }
        let hard = readings.first { $0.cyrillic == "болъё" }
        #expect(hard != nil)
        #expect((hard?.cost ?? 0) >= TransliterationMap.silentLetterCost)
        // but never first, never doubled
        #expect(!readings.contains { $0.cyrillic.hasPrefix("ъ") || $0.cyrillic.contains("ъъ") || $0.cyrillic.contains("ъь") })
        // and the deterministic rendering never invents one
        #expect(map.render("bolyo") == "болё")
    }

    @Test func userSpellingsRoundTripThroughDefaults() {
        let suite = UserDefaults(suiteName: "translit-test-\(UUID().uuidString)")!
        var edited = TransliterationMap.default
        edited.setSpellings("x, h", for: "х")
        edited.save(to: suite)
        let loaded = TransliterationMap.load(from: suite)
        #expect(loaded.spellings["х"] == ["x", "h"])
        #expect(loaded.render("xool") == "хоол")
    }

    @Test func savedEditsDoNotFreezeTheRestOfTheTable() {
        // Device regression (build 120 → 121): the editor had persisted the
        // whole table, so a user who touched one letter kept an old default
        // without silent ъ/ь and "bolyo" could never reach болъё.
        let suite = UserDefaults(suiteName: "translit-test-\(UUID().uuidString)")!
        var edited = TransliterationMap.default
        edited.setSpellings("x, h", for: "х")
        edited.setSpellings("", for: "щ")
        edited.save(to: suite)
        // Only the edits are stored …
        let stored = try? JSONDecoder().decode([String: [String]].self, from: suite.data(forKey: TransliterationMap.defaultsKey)!)
        #expect(stored == ["х": ["x", "h"], "щ": []])
        // … and load merges them over the current default.
        let loaded = TransliterationMap.load(from: suite)
        #expect(loaded.spellings["х"] == ["x", "h"])
        #expect(loaded.spellings["щ"] == nil)
        #expect(loaded.spellings["ъ"]?.contains(TransliterationMap.silentMark) == true)
        #expect(loaded.readings(of: "bolyo") { _ in true }.contains { $0.cyrillic == "болъё" })
        // A build-120 whole-table blob under the old key is ignored.
        var old = TransliterationMap.default.spellings
        old["ъ"] = ["\""]
        let legacy = UserDefaults(suiteName: "translit-test-\(UUID().uuidString)")!
        legacy.set(try? JSONEncoder().encode(old), forKey: "settings.latinMap")
        #expect(TransliterationMap.load(from: legacy) == .default)
    }

    @Test func emptySpellingsRemoveTheLetter() {
        var edited = TransliterationMap.default
        edited.setSpellings("", for: "щ")
        #expect(edited.spellings["щ"] == nil)
        #expect(edited.render("sch") == "сч")
    }
}

@Suite struct TransliterationEngineTests {

    /// Seed dictionary plus a tiny English list; no context model (tests
    /// must run without the 21 MB trigram).
    let engine = TransliterationEngine(
        lexicon: MemoryLexicon.bundledSeed(),
        english: MemoryLexicon(tsv: "the\t22761659\none\t2263956\nbi\t2020\nta\t5568\niphone\t1027\nhello\t900000\nnom\t500"),
        abbreviations: [:],
        contextModel: nil
    )

    @Test(arguments: [
        ("sain", "сайн"),
        ("baina", "байна"),
        ("bayarlalaa", "баярлалаа"),
        ("unuudur", "өнөөдөр"),   // every u/о reads differently; only one is a word
        ("mongol", "монгол"),
        ("saihan", "сайхан"),
    ])
    func latinConvertsToTheDictionaryWord(latin: String, expected: String) {
        let suggestions = engine.suggestions(forCurrentWord: latin)
        let pill = suggestions.first { $0.isAutocorrect }
        #expect(pill?.text == expected, "\(latin): got \(suggestions.map(\.text))")
        #expect(suggestions.first?.isLiteral == true)
        #expect(suggestions.first?.isQuoted == true) // Latin as typed is not a word
    }

    @Test func shortMongolianWordBeatsRareEnglishLookalike() {
        // би outweighs English "bi"; та outweighs English "ta".
        #expect(engine.suggestions(forCurrentWord: "bi").first { $0.isAutocorrect }?.text == "би")
        #expect(engine.suggestions(forCurrentWord: "ta").first { $0.isAutocorrect }?.text == "та")
    }

    @Test func englishWordKeepsLatin() {
        for word in ["the", "iphone", "hello", "one"] {
            let suggestions = engine.suggestions(forCurrentWord: word)
            let literal = suggestions[0]
            #expect(literal.isLiteral && literal.isAutocorrect && !literal.isQuoted, Comment(rawValue: word))
            #expect(!suggestions.dropFirst().contains { $0.isAutocorrect }, Comment(rawValue: word))
        }
    }

    @Test func englishLookalikeOfACommonMongolianWordStillConverts() {
        // "nom" is in the English list at a trickle; ном is a real word.
        #expect(engine.suggestions(forCurrentWord: "nom").first { $0.isAutocorrect }?.text == "ном")
    }

    @Test func unknownWordFallsBackToTheTable() {
        let suggestions = engine.suggestions(forCurrentWord: "khasbilegt")
        #expect(suggestions.first { $0.isAutocorrect }?.text == "хасбилэгт")
    }

    @Test func typoInTheLatinIsRepairedOnTheCyrillicSide() {
        // баярлала is not a word; the Cyrillic engine's dropped-long-vowel
        // repair reaches баярлалаа.
        #expect(engine.suggestions(forCurrentWord: "bayarlala").first { $0.isAutocorrect }?.text == "баярлалаа")
    }

    @Test func prefixCompletesLikeCyrillicMode() {
        let suggestions = engine.suggestions(forCurrentWord: "bayar")
        #expect(suggestions.contains { $0.text == "баярлалаа" })
    }

    @Test func capitalisationCarriesOver() {
        #expect(engine.suggestions(forCurrentWord: "Sain").first { $0.isAutocorrect }?.text == "Сайн")
    }

    @Test func latinWordTheUserKeptStaysLatin() {
        let kept = TransliterationEngine(
            lexicon: MemoryLexicon.bundledSeed(),
            userLexicon: MemoryLexicon(entries: [("sain", 40_000)]),
            english: nil, abbreviations: [:], contextModel: nil
        )
        let suggestions = kept.suggestions(forCurrentWord: "sain")
        #expect(suggestions[0].isAutocorrect && !suggestions[0].isQuoted)
        #expect(kept.contains("sain"))
    }

    @Test func cyrillicInputDefersToTheCyrillicEngine() {
        let suggestions = engine.suggestions(forCurrentWord: "саин")
        #expect(suggestions.first { $0.isAutocorrect }?.text == "сайн")
        #expect(engine.contains("сайн"))
        #expect(!engine.contains("sain"))
    }

    @Test func emptyWordGivesStarters() {
        #expect(!engine.suggestions(forCurrentWord: "").isEmpty)
    }
}

@Suite struct LatinInputTests {

    private func make(_ initial: String = "", live: Bool = false, marked: Bool = true) -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        var settings = InputSettings()
        settings.inputMode = .latin
        settings.latinLiveCyrillic = live
        settings.latinMarkedText = marked
        let engine = TransliterationEngine(
            lexicon: MemoryLexicon.bundledSeed(),
            english: MemoryLexicon(tsv: "the\t22761659\niphone\t1027"),
            abbreviations: [:], contextModel: nil
        )
        let controller = InputController(proxy: proxy, engine: engine, settings: settings)
        controller.handle(.shift) // tests type lowercase unless they say otherwise
        return (controller, proxy)
    }

    private func type(_ text: String, into controller: InputController) {
        for letter in text { controller.handle(.input(String(letter))) }
    }

    @Test func lettersComposeAsMarkedText() {
        let (c, proxy) = make()
        type("sai", into: c)
        #expect(proxy.markedText == "sai")
        #expect(proxy.textBeforeCursor == "")
        #expect(proxy.buffer == "sai")
        #expect(c.currentWord == "sai")
    }

    @Test func spaceCommitsTheCyrillicReading() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.handle(.space)
        #expect(proxy.buffer == "сайн ")
        #expect(proxy.markedText == nil)
        #expect(c.currentWord == "")
    }

    @Test func backspaceRightAfterCommitRestoresTheLatin() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.handle(.space)
        c.handle(.backspace)
        #expect(proxy.buffer == "sain")
        #expect(proxy.markedText == "sain")
        #expect(c.currentWord == "sain")
        c.handle(.space) // and it converts again
        #expect(proxy.buffer == "сайн ")
    }

    @Test func englishStaysLatinOnSpace() {
        let (c, proxy) = make()
        type("iphone", into: c)
        c.handle(.space)
        #expect(proxy.buffer == "iphone ")
    }

    @Test func mixedSentence() {
        let (c, proxy) = make()
        type("sain", into: c); c.handle(.space)
        type("iphone", into: c); c.handle(.space)
        type("baina", into: c); c.handle(.space)
        #expect(proxy.buffer == "сайн iphone байна ")
    }

    @Test func backspaceEditsTheLatinNotTheCyrillic() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.handle(.backspace)
        #expect(proxy.markedText == "sai")
        c.handle(.backspace); c.handle(.backspace); c.handle(.backspace)
        #expect(proxy.markedText == nil)
        #expect(proxy.buffer == "")
        #expect(c.currentWord == "")
    }

    @Test func punctuationCommitsThenFollows() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.handle(.input(","))
        #expect(proxy.buffer == "сайн,")
        #expect(c.currentWord == "")
    }

    @Test func returnCommits() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.handle(.return)
        #expect(proxy.buffer == "сайн\n")
    }

    @Test func barTapCommitsTheTappedWord() {
        let (c, proxy) = make()
        type("sai", into: c)
        c.applySuggestion(Suggestion(text: "сайхан"))
        #expect(proxy.buffer == "сайхан ")
        #expect(proxy.markedText == nil)
    }

    @Test func tappingTheLiteralKeepsLatinAndLearnsIt() {
        let (c, proxy) = make()
        var learned: String?
        c.onLearnWord = { learned = $0 }
        type("sain", into: c)
        c.applySuggestion(c.suggestions[0])
        #expect(proxy.buffer == "sain ")
        #expect(learned == "sain")
    }

    @Test func liveCyrillicShowsTheReadingWhileTyping() {
        let (c, proxy) = make(live: true)
        type("sain", into: c)
        // Until the engine answers, the Latin shows; the reading replaces it
        // when the async result lands (the scheduler's job in the UI).
        #expect(proxy.markedText == "sain")
        let (word, compute) = c.suggestionComputation()
        c.acceptComputedSuggestions(compute(), for: word)
        #expect(proxy.markedText == "сайн")
        #expect(c.currentWord == "sain")
        c.handle(.space)
        #expect(proxy.buffer == "сайн ")
    }

    @Test func plainTextFallbackWritesAndReplaces() {
        let (c, proxy) = make(marked: false)
        type("sain", into: c)
        #expect(proxy.buffer == "sain")
        #expect(proxy.markedText == nil)
        c.handle(.space)
        #expect(proxy.buffer == "сайн ")
        c.handle(.backspace)
        #expect(proxy.buffer == "sain")
    }

    @Test func synchronizeDoesNotWipeAComposition() {
        let (c, proxy) = make()
        type("sai", into: c)
        c.synchronize() // host reports the marked-text change
        #expect(c.currentWord == "sai")
        #expect(proxy.markedText == "sai")
    }

    @Test func shiftCapitalisesTheCommittedWord() {
        let (c, proxy) = make()
        c.handle(.shift)
        type("sain", into: c)
        c.handle(.space)
        #expect(proxy.buffer == "Сайн ")
    }

    @Test func autoShiftAtSentenceStart() {
        let proxy = BufferTextProxy()
        var settings = InputSettings()
        settings.inputMode = .latin
        let engine = TransliterationEngine(
            lexicon: MemoryLexicon.bundledSeed(), english: nil, abbreviations: [:], contextModel: nil
        )
        let c = InputController(proxy: proxy, engine: engine, settings: settings)
        type("sain", into: c)
        c.handle(.space)
        #expect(proxy.buffer == "Сайн ")
    }

    @Test func apostropheExtendsACompositionButIsPunctuationAlone() {
        let (c, proxy) = make()
        type("sai", into: c)
        c.handle(.input("'"))
        #expect(proxy.markedText == "sai'") // still composing (ь spelling)
        #expect(c.currentWord == "sai'")
        c.handle(.space)
        #expect(proxy.markedText == nil)
        // No composition under way: a quote is just a quote.
        c.handle(.input("'"))
        #expect(proxy.buffer.hasSuffix("'"))
        #expect(c.currentWord == "")
    }

    @Test func switchingModeCommitsTheCompositionAndSwapsLayers() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.setInputMode(.cyrillic)
        #expect(proxy.buffer == "сайн")
        #expect(proxy.markedText == nil)
        #expect(c.settings.inputMode == .cyrillic)
        // Cyrillic letters now type plainly.
        c.handle(.input("б"))
        #expect(proxy.buffer == "сайнб")
        c.setInputMode(.latin)
        c.handle(.input("a"))
        #expect(proxy.markedText == "a") // a fresh Latin composition
    }

    @Test func movingTheCursorCommitsFirst() {
        let (c, proxy) = make()
        type("sain", into: c)
        c.moveCursor(by: -1)
        #expect(proxy.buffer == "сайн")
        #expect(proxy.markedText == nil)
    }

    // MARK: Selecting while a word is being composed

    /// iOS reports no selection while marked text exists, so the default must
    /// not compose in it.
    @Test func lettersAreWrittenPlainlyByDefault() {
        #expect(!InputSettings().latinMarkedText)
    }

    /// Double-tap the word before the space that would have finished it: one
    /// backspace deletes the selection and nothing else.
    @Test(arguments: [true, false])
    func backspaceDeletesTheSelection(synced: Bool) {
        let (c, proxy) = make(marked: false)
        type("sain", into: c); c.handle(.space)
        type("baina", into: c)
        proxy.select("baina")
        if synced { c.synchronize() }
        c.handle(.backspace)
        #expect(proxy.buffer == "сайн ")
        #expect(c.currentWord == "")
        type("sain", into: c); c.handle(.space)
        #expect(proxy.buffer == "сайн сайн ")
    }

    @Test(arguments: [true, false])
    func backspaceDeletesASelectionAwayFromTheComposition(synced: Bool) {
        let (c, proxy) = make(marked: false)
        type("sain", into: c); c.handle(.space)
        type("baina", into: c)
        proxy.select("сайн")
        if synced { c.synchronize() }
        c.handle(.backspace)
        #expect(proxy.buffer == " baina")
        c.handle(.input("b"))
        #expect(proxy.buffer.lowercased() == "b baina") // capital: a sentence start
    }

    /// One letter: what was shown before it was nothing, which is also what
    /// the host reports before a selection of it.
    @Test func backspaceDeletesASelectedSingleLetter() {
        let (c, proxy) = make("за ", marked: false)
        c.handle(.shift) // no auto-shift here, so `make` turned it on
        type("s", into: c)
        proxy.select("s")
        #expect(proxy.selectedText == "s")
        c.synchronize()
        c.handle(.backspace)
        #expect(proxy.buffer == "за ")
        type("b", into: c)
        #expect(proxy.buffer == "за b")
    }

    @Test(arguments: [true, false])
    func typingReplacesTheSelection(synced: Bool) {
        let (c, proxy) = make("за ", marked: false)
        c.handle(.shift) // no auto-shift here, so `make` turned it on
        type("baina", into: c)
        proxy.select("baina")
        #expect(proxy.selectedText == "baina")
        if synced { c.synchronize() }
        type("sain", into: c); c.handle(.space)
        #expect(proxy.buffer == "за сайн ")
    }

    /// The app took the text (a message sent) before the word was finished.
    @Test func anEmptiedFieldEndsTheComposition() {
        let host = SilentWhenEmptyProxy()
        var settings = InputSettings()
        settings.inputMode = .latin
        let c = InputController(proxy: host, engine: NoopSuggestionEngine(), settings: settings)
        c.handle(.shift)
        type("sain", into: c)
        host.text = ""
        c.synchronize()
        type("bi", into: c)
        #expect(host.text == "Bi")
    }

    /// The first letter, reported after the host answered for the empty field.
    @Test func aLateReportKeepsTheComposition() {
        let host = SilentWhenEmptyProxy()
        var settings = InputSettings()
        settings.inputMode = .latin
        let c = InputController(proxy: host, engine: NoopSuggestionEngine(), settings: settings)
        c.handle(.shift)
        type("s", into: c)
        host.text = ""
        c.synchronize()
        #expect(c.currentWord == "s")
    }
}

/// Reports no text at all for an empty field, as UIKit does.
private final class SilentWhenEmptyProxy: TextProxy {
    var text = ""
    var textBeforeCursor: String? { text.isEmpty ? nil : text }
    var selectedText: String? { nil }
    func insertText(_ added: String) { text += added }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    func adjustPosition(by offset: Int) {}
    func setMarkedText(_ text: String) {}
    func unmarkText() {}
}
