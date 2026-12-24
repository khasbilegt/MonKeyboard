import Foundation
import Testing
@testable import MonKeyboardKit

/// Two words run together because iOS kept the space for itself: a tap under a
/// third-party keyboard's space bar never reaches it.
@Suite struct MissedSpaceTests {

    private let engine = CorrectionEngine(lexicon: Dictionaries.bundled())

    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        return (InputController(proxy: proxy, engine: engine), proxy)
    }

    private func type(_ text: String, into controller: InputController) {
        for ch in text { controller.handle(ch == " " ? .space : .input(String(ch))) }
    }

    private func correction(_ word: String, after context: [String] = [],
                            by engine: CorrectionEngine? = nil) -> String? {
        (engine ?? self.engine).suggestions(forCurrentWord: word, context: context)
            .first(where: \.isAutocorrect)?.text
    }

    // MARK: Engine

    @Test(arguments: [
        ("сайханбайна", "сайхан байна"),
        ("юухийж", "юу хийж"),
        ("маргаашуулзъя", "маргааш уулзъя"),
        ("Сайханбайна", "Сайхан байна"),
    ])
    func wordsRunTogetherComeApart(typed: String, expected: String) {
        #expect(correction(typed) == expected)
    }

    @Test func aWordInTheDictionaryIsLeftAlone() {
        for word in ["байгаа", "өнөөдөр", "монголын", "ажиллаж"] {
            #expect(correction(word)?.contains(" ") != true, "\(word)")
        }
    }

    /// Endings are in the dictionary as words of their own; a rare word with
    /// one on it is still one word.
    @Test func anEndingIsNotSplitOff() {
        for word in ["уругвайтай", "уругвайаас"] {
            let texts = engine.suggestions(forCurrentWord: word).filter { !$0.isLiteral }.map(\.text)
            #expect(!texts.contains { $0.contains(" ") }, "\(word): \(texts)")
        }
    }

    @Test func aRemovedWordIsNotAHalf() {
        let without = CorrectionEngine(lexicon: Dictionaries.bundled(), excludedWords: ["сайхан"])
        #expect(correction("сайханбайна", by: without) != "сайхан байна")
    }

    @Test func aPairIsNotAWordToRemove() throws {
        let pair = try #require(engine.suggestions(forCurrentWord: "сайханбайна").first { $0.isAutocorrect })
        #expect(pair.restoresMissedSpace)
        #expect(!pair.isRemovable)
    }

    @Test func latinInputIsNotSplit() {
        let latin = TransliterationEngine(lexicon: Dictionaries.bundled())
        for word in ["saihanbaina", "yuuhiij"] {
            #expect(!latin.suggestions(forCurrentWord: word).contains { $0.text.contains(" ") }, "\(word)")
        }
    }

    // MARK: Input

    @Test func theSpaceBarWritesBothWords() {
        let (c, proxy) = make()
        type("сайханбайна ", into: c)
        #expect(proxy.buffer == "Сайхан байна ")
    }

    @Test func aMarkWritesBothWords() {
        let (c, proxy) = make()
        type("сайханбайна.", into: c)
        #expect(proxy.buffer == "Сайхан байна.")
    }

    @Test func aBarTapWritesBothWords() throws {
        let (c, proxy) = make("за ")
        type("сайханбайна", into: c)
        let pair = try #require(c.suggestions.first { $0.restoresMissedSpace })
        c.applySuggestion(pair)
        #expect(proxy.buffer == "за сайхан байна ")
    }

    @Test func backspaceTakesTheSpaceBack() {
        let (c, proxy) = make()
        var events: [Bool] = []
        c.onMissedSpace = { events.append($0) }
        type("сайханбайна ", into: c)
        c.handle(.backspace)
        #expect(proxy.buffer == "Сайханбайна")
        c.handle(.space)
        #expect(proxy.buffer == "Сайханбайна ", "it stands as typed")
        #expect(events == [true, false])
    }

    @Test func bothWordsAreLearnedEachAfterItsOwn() {
        let (c, _) = make("за ")
        var learned: [String] = [], committed: [String] = []
        c.onWordFinished = { learned.append("\($1 ?? "-") \($0)") }
        c.onWordCommitted = { word, _ in committed.append(word) }
        type("сайханбайна ", into: c)
        c.settle()
        #expect(learned == ["за сайхан", "сайхан байна"])
        #expect(committed == ["сайхан", "байна"])
    }

    @Test func aPairTakenBackIsNotLearned() {
        let (c, _) = make()
        var learned: [String] = []
        c.onWordFinished = { word, _ in learned.append(word) }
        type("сайханбайна ", into: c)
        c.handle(.backspace)
        c.settle()
        #expect(!learned.contains("байна"), "\(learned)")
    }

    /// A shortcut may expand to several words; no space went missing there.
    @Test(arguments: [InputMode.cyrillic, .latin])
    func aShortcutOfSeveralWordsIsNotAMissedSpace(mode: InputMode) {
        var settings = InputSettings()
        settings.inputMode = mode
        let proxy = BufferTextProxy()
        proxy.insertText("за ")
        let c = InputController(proxy: proxy, engine: engine, settings: settings)
        c.shortcuts = ["bb": "сайн байна уу", "бб": "сайн байна уу"]
        var spaces = 0, committed: [String] = []
        c.onMissedSpace = { _ in spaces += 1 }
        c.onWordCommitted = { word, _ in committed.append(word) }
        type(mode == .latin ? "bb " : "бб ", into: c)
        #expect(proxy.buffer == "за сайн байна уу ")
        #expect(!committed.contains("байна"), "\(committed)")
        c.applySuggestion(Suggestion(text: "сайн байна уу"))
        c.handle(.backspace)
        #expect(spaces == 0)
        #expect(!committed.contains("байна"), "\(committed)")
    }

    /// While the bar asks what a swipe should have been, the answer is a word.
    @Test func aSwipeIsNotCorrectedToAPair() {
        let (c, _) = make("за ")
        c.applyGesture([GestureCandidate(word: "сайн", score: 0)])
        c.beginCorrectingGesture()
        type("сайханбайна", into: c)
        #expect(!c.suggestions.contains { $0.restoresMissedSpace })
    }
}

@Suite struct SpaceTapLogTests {

    private func tap(_ log: inout SpaceTapLog, _ height: Double, keyboard: Double = 243) {
        log.recordTap(aboveEdge: height, width: 393, keyboardHeight: keyboard)
    }

    @Test func tapsAreCountedByHeightAboveTheEdge() {
        var log = SpaceTapLog()
        for height in [0.5, 3.9, 4, 20, 300, -2] { tap(&log, height) }
        #expect(log.taps == 6)
        #expect(log.bands[0] == 3)
        #expect(log.bands[1] == 1)
        #expect(log.bands[5] == 1)
        #expect(log.bands.last == 1)
        #expect(log.shareAtEdge == 0.5)
    }

    @Test func anotherKeyboardSizeStartsOver() {
        var log = SpaceTapLog()
        tap(&log, 1)
        log.recordMissedSpace(restored: true)
        tap(&log, 1, keyboard: 258)
        #expect(log.taps == 1)
        #expect(log.restored == 0)
    }

    @Test func countsSurviveAndClear() throws {
        let name = "SpaceTapLogTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var log = SpaceTapLog()
        tap(&log, 10)
        log.recordMissedSpace(restored: true)
        log.recordMissedSpace(restored: false)
        log.save(to: defaults, lift: .none)
        #expect(SpaceTapLog.load(from: defaults, lift: .none) == log)
        #expect(log.restored == 1 && log.takenBack == 1)
        SpaceTapLog.clear(in: defaults, lift: .none)
        #expect(SpaceTapLog.load(from: defaults, lift: .none) == SpaceTapLog())
    }

    /// Two heights of the bar are compared by their counts, so neither may
    /// touch the other's. The bar on the edge keeps the key of build 219.
    @Test func eachHeightOfTheBarHasItsOwnCounts() throws {
        let name = "SpaceTapLogTests.lift"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for (index, lift) in SpaceBarLift.allCases.enumerated() {
            var log = SpaceTapLog()
            for _ in 0...index { tap(&log, 10) }
            log.save(to: defaults, lift: lift)
        }
        #expect(SpaceBarLift.allCases.map { SpaceTapLog.load(from: defaults, lift: $0).taps } == [1, 2, 3])
        #expect(defaults.data(forKey: "diagnostics.spaceTaps") != nil)
        SpaceTapLog.clear(in: defaults, lift: .raised)
        #expect(SpaceBarLift.allCases.map { SpaceTapLog.load(from: defaults, lift: $0).taps } == [1, 0, 3])
    }

    @Test func theAverageHeightFollowsTheTaps() {
        var log = SpaceTapLog()
        #expect(log.averageHeight == 0)
        for height in [5.0, 5, 13, 13] { tap(&log, height) }
        #expect(log.averageHeight == 10) // bands 4–8 and 12–16, by their middles
    }

    @Test func theSettingIsReadAndDefaultsToRaised() throws {
        let name = "SpaceBarLiftTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(InputSettings.load(from: defaults).spaceBarLift == .raised)
        defaults.set(SpaceBarLift.none.rawValue, forKey: InputSettings.Keys.spaceBarLift)
        #expect(InputSettings.load(from: defaults).spaceBarLift == .none)
        defaults.set("бусад", forKey: InputSettings.Keys.spaceBarLift)
        #expect(InputSettings.load(from: defaults).spaceBarLift == .raised)
    }
}
