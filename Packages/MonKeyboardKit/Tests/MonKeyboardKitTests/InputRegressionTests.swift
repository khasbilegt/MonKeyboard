import Foundation
import Testing
@testable import MonKeyboardKit

/// Input defects found in review, 2026-12-22. Most of them lost or rewrote
/// text the user had finished with.
@Suite struct InputRegressionTests {

    private func make(_ initial: String = "", engine: (any SuggestionEngine)? = nil,
                      settings: InputSettings = InputSettings()) -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        let controller = InputController(
            proxy: proxy,
            engine: engine ?? CorrectionEngine(lexicon: MemoryLexicon.bundledSeed(), contextModel: nil),
            settings: settings
        )
        return (controller, proxy)
    }

    private func type(_ text: String, into controller: InputController) {
        for ch in text {
            switch ch {
            case " ": controller.handle(.space)
            case "\n": controller.handle(.return)
            default: controller.handle(.input(String(ch)))
            }
        }
    }

    private func candidates(_ words: String...) -> [GestureCandidate] {
        words.enumerated().map { GestureCandidate(word: $1, score: -Double($0)) }
    }

    // MARK: Autocorrect and its revert

    @Test func aRevertedCorrectionIsNotAppliedAgain() {
        let (c, proxy) = make()
        type("саин ", into: c)
        #expect(proxy.buffer == "Сайн ")
        c.handle(.backspace)
        #expect(proxy.buffer == "Саин")
        #expect(!c.suggestions.contains { $0.isAutocorrect }, "the bar must not promise it either")
        c.handle(.space)
        #expect(proxy.buffer == "Саин ")
        type("саин ", into: c)
        #expect(proxy.buffer == "Саин сайн ", "the next one corrects as usual")
    }

    @Test func aRevertedShortcutIsNotExpandedAgain() {
        let (c, proxy) = make("за ")
        c.shortcuts = ["бб": "баярлалаа"]
        type("бб ", into: c)
        c.handle(.backspace)
        c.handle(.space)
        #expect(proxy.buffer == "за бб ")
    }

    @Test func revertNeedsTheCorrectionStillAtTheCaret() {
        let (c, proxy) = make()
        type("саин ", into: c)
        proxy.adjustPosition(by: -5)
        c.synchronize()
        c.handle(.backspace)
        #expect(proxy.buffer == "Сайн ")
    }

    @Test func aRejectedCorrectionIsNotLearned() {
        let (c, _) = make()
        var learned: [String] = []
        c.onWordFinished = { word, _ in learned.append(word) }
        type("саин ", into: c)
        c.handle(.backspace)
        type(" байна ", into: c)
        #expect(learned == ["Саин", "байна"])
    }

    @Test(arguments: [".", ",", "?", "!"])
    func punctuationAppliesTheCorrection(mark: String) {
        let (c, proxy) = make()
        type("саин" + mark, into: c)
        #expect(proxy.buffer == "Сайн" + mark)
        c.handle(.backspace)
        #expect(proxy.buffer == "Саин")
        type(mark, into: c)
        #expect(proxy.buffer == "Саин" + mark, "and a revert sticks")
    }

    @Test func returnAppliesTheCorrection() {
        let (c, proxy) = make()
        type("саин\n", into: c)
        #expect(proxy.buffer == "Сайн\n")
        c.handle(.backspace)
        #expect(proxy.buffer == "Сайн")
    }

    @Test func marksInsideAWordDoNotCorrectIt() {
        for mark in ["-", "/", "@", "1"] {
            let (c, proxy) = make()
            type("саин" + mark, into: c)
            #expect(proxy.buffer == "Саин" + mark)
        }
        var settings = InputSettings()
        settings.autocorrect = false
        let (c, proxy) = make(settings: settings)
        type("саин.", into: c)
        #expect(proxy.buffer == "Саин.")
    }

    @Test func doubleSpaceEndsTheSentenceAfterACorrection() {
        let (c, proxy) = make()
        c.now = { 100 }
        type("саин  ", into: c)
        #expect(proxy.buffer == "Сайн. ")
        let (d, other) = make("за ")
        d.now = { 100 }
        d.shortcuts = ["бб": "баярлалаа"]
        type("бб  ", into: d)
        #expect(other.buffer == "за баярлалаа. ")
    }

    // MARK: Suggestion taps

    @Test func aTappedWordIsSpacedFromPunctuation() {
        let (c, proxy) = make("сайн,")
        c.applySuggestion(Suggestion(text: "би"))
        #expect(proxy.buffer == "сайн, би ")
    }

    @Test func aSelectionIsReplacedAndNothingElse() {
        // Within a word, as dragging a selection handle leaves it.
        for action in 0..<3 {
            let (c, proxy) = make("маш сайхан")
            proxy.selection = 7..<10 // «хан»
            c.synchronize()
            switch action {
            case 0: c.applySuggestion(Suggestion(text: "н"))
            case 1: c.handle(.space)
            default: c.applyGesture(candidates("бас"))
            }
            #expect(proxy.buffer.hasPrefix("маш сай"), "got \(proxy.buffer)")
            #expect(!proxy.buffer.contains("хан"))
        }
    }

    // MARK: Swipes

    @Test func aSwipeNeverDeletesFinishedText() {
        // The space after байна backspaced away.
        let (a, first) = make("сайн байна ")
        a.handle(.backspace)
        #expect(a.precedingWords == ["сайн", "байна"])
        a.applyGesture(candidates("уу"))
        #expect(first.buffer == "сайн байна уу")

        // The keyboard reopened, or the caret put, right behind a word.
        let (b, second) = make("сайн байна")
        b.applyGesture(candidates("уу"))
        #expect(second.buffer == "сайн байна уу")

        // A finished word reopened and touched up.
        let (d, third) = make("сайн байн")
        type("а", into: d)
        d.applyGesture(candidates("уу"))
        #expect(third.buffer == "сайн байна уу")
    }

    @Test func aSwipeStillReplacesWhatWasBeingTyped() {
        let (c, proxy) = make("сайн ")
        type("ба", into: c)
        #expect(c.precedingWords == ["сайн"])
        c.applyGesture(candidates("байна"))
        #expect(proxy.buffer == "сайн байна")
    }

    /// Owner report, 2026-12-29: a mark dragged from the 123 key leaves no
    /// space, so the next swipe writes its own. It starts a sentence all the
    /// same, and came out in lowercase.
    @Test(arguments: [".", "?", "!"])
    func aSwipeRightAfterASentenceStartsWithACapital(mark: String) {
        let (c, proxy) = make("за ")
        c.applyGesture(candidates("сайн"))
        c.handle(.switchLayer(.numbers))
        c.handle(.input(mark))
        c.handle(.switchLayer(.letters))
        c.previewGesture(candidates("байна", "байх"))
        #expect(c.suggestions[1].text == "Байна", "the preview shows what will be written")
        c.applyGesture(candidates("байна", "байх"))
        #expect(proxy.buffer == "за сайн\(mark) Байна")
        #expect(c.suggestions.first?.text == "Байх")
        // One capital, not a run of them.
        c.applyGesture(candidates("уу"))
        #expect(proxy.buffer == "за сайн\(mark) Байна уу")
    }

    @Test func aDeletedSentenceStartIsCapitalisedAgain() {
        let (c, proxy) = make("за.")
        c.applyGesture(candidates("байна"))
        c.handle(.backspace)
        #expect(proxy.buffer == "за.")
        c.applyGesture(candidates("сайн"))
        #expect(proxy.buffer == "за. Сайн")
    }

    @Test func aPredictionTappedRightAfterASentenceStartsWithACapital() {
        let (c, proxy) = make("за")
        c.handle(.input("."))
        c.acceptComputedSuggestions([Suggestion(text: "би")], for: "")
        #expect(c.suggestions.map(\.text) == ["Би"])
        c.applySuggestion(c.suggestions[0])
        #expect(proxy.buffer == "за. Би ")
    }

    /// Only where the swipe starts a sentence and the setting asks for it.
    @Test func otherSwipesRightAfterAMarkStayLowercase() {
        let (comma, first) = make("за")
        comma.handle(.input(","))
        comma.applyGesture(candidates("байна"))
        #expect(first.buffer == "за, байна")

        var settings = InputSettings()
        settings.autoCapitalize = false
        let (off, second) = make("за", settings: settings)
        off.handle(.input("."))
        off.applyGesture(candidates("байна"))
        #expect(second.buffer == "за. байна")

        // A selection is replaced in place: no space, so no new sentence.
        let (selected, third) = make("за.сайн")
        third.selection = 3..<7
        selected.synchronize()
        selected.applyGesture(candidates("байна"))
        #expect(third.buffer == "за.байна")

        // A letter typed straight after the mark is part of an address.
        let (address, fourth) = make("жишээ")
        address.handle(.input("."))
        address.handle(.input("м"))
        #expect(fourth.buffer == "жишээ.м")
    }

    @Test func capsLockSwipesInCapitals() {
        let (c, proxy) = make("за ")
        c.engageCapsLock()
        c.applyGesture(candidates("сайн", "сайхан"))
        #expect(proxy.buffer == "за САЙН")
        #expect(c.suggestions.map(\.text) == ["САЙХАН"])
        c.reviseGesture(to: "сайхан")
        #expect(proxy.buffer == "за САЙХАН")
    }

    @Test func anAbandonedPreviewNeverReachesTheText() {
        let (c, proxy) = make("за ")
        c.applyGesture(candidates("сайн", "сайхан"))
        c.previewGesture(candidates("морь", "мод"))
        c.clearGesturePreview()
        #expect(c.suggestions.map(\.text) == ["сайхан"], "the last swipe's alternatives are back")
        c.previewGesture(candidates("морь", "мод"))
        c.handle(.space) // the other thumb, mid-stroke
        #expect(proxy.buffer == "за сайн ")

        let (d, typed) = make("за ")
        type("са", into: d)
        d.previewGesture(candidates("морь", "мод"))
        d.handle(.space)
        #expect(typed.buffer == "за са ")
    }

    @Test func aRemovedWordCannotComeBackThroughRevision() {
        let (c, _) = make("за ")
        c.applyGesture(candidates("сайт", "сайн"))
        c.forgetGestureCandidate("сайн")
        #expect(c.revisableGesture?.candidates.map(\.word) == ["сайт"])
    }

    // MARK: Learning from swipes

    private func learning(_ body: (InputController) -> Void) -> [String] {
        let (c, _) = make("за ")
        var learned: [String] = []
        c.onWordFinished = { learned.append("\($1 ?? "-") \($0)") }
        body(c)
        return learned
    }

    @Test func aReplacedSwipeTeachesTheReplacement() {
        #expect(learning {
            $0.applyGesture(candidates("байна", "байх"))
            $0.applySuggestion(Suggestion(text: "байх"))
            type("уу ", into: $0)
        } == ["за байх", "байх уу"])
    }

    @Test func aDeletedSwipeTeachesNothing() {
        #expect(learning {
            $0.applyGesture(candidates("байна"))
            $0.handle(.backspace)
            $0.applyGesture(candidates("байх"))
            $0.handle(.space)
        } == ["за байх"])
    }

    @Test func aRevisedSwipeTeachesTheRevision() {
        #expect(learning {
            $0.applyGesture(candidates("сайт", "сайн"))
            $0.reviseGesture(to: "сайн")
            $0.applyGesture(candidates("байна"))
            $0.settle() // the keyboard goes away
        } == ["за сайн", "сайн байна"])
    }

    // MARK: Emoji and Latin

    @Test func wordsEndedByAnEmojiOrInLatinAreLearned() {
        #expect(learning {
            type("сайн", into: $0)
            $0.insertEmoji("😊")
        } == ["за сайн"])

        var settings = InputSettings()
        settings.inputMode = .latin
        let (c, _) = make("за ", engine: NoopSuggestionEngine(), settings: settings)
        var learned: [String] = []
        c.onWordFinished = { word, _ in learned.append(word) }
        type("sain,", into: c)
        type("bna", into: c)
        c.insertEmoji("😊")
        #expect(learned == ["sain", "bna"])
    }

    /// The host moved the caret, or took the text away, mid-composition.
    @Test(arguments: [true, false])
    func aLatinCompositionLeftBehindIsNotReplayed(marked: Bool) {
        var settings = InputSettings()
        settings.inputMode = .latin
        settings.latinMarkedText = marked
        let (c, proxy) = make("hello world ", engine: NoopSuggestionEngine(), settings: settings)
        type("sai", into: c)
        proxy.unmarkText() // what UIKit does when the caret leaves marked text
        proxy.adjustPosition(by: -9)
        c.synchronize()
        type("n ", into: c)
        #expect(proxy.buffer == "hello n world sai" || proxy.buffer == "hellon  world sai"
                || proxy.buffer.contains("world sai"), "got \(proxy.buffer)")
        #expect(!proxy.buffer.contains("sain"))
    }

    // MARK: Found reviewing the fixes above

    /// The letters before the selection still belong to the word.
    @Test func typingOverPartOfAWordKeepsTheWord() {
        let (c, proxy) = make("маш сайхан", engine: NoopSuggestionEngine())
        var learned: [String] = []
        c.onWordFinished = { word, _ in learned.append(word) }
        proxy.selection = 7..<10
        c.synchronize()
        c.handle(.input("н"))
        #expect(proxy.buffer == "маш сайн")
        #expect(c.currentWord == "сайн")
        c.handle(.space)
        #expect(learned == ["сайн"])
    }

    /// Words from address fields are never learned, whichever field has the
    /// focus by the time the word is released.
    @Test func whetherAWordMayBeLearnedIsDecidedWhereItWasWritten() {
        let (c, _) = make("за ")
        var learned: [String] = []
        var addressField = true
        c.mayLearn = { !addressField }
        c.onWordFinished = { word, _ in learned.append(word) }
        c.applyGesture(candidates("сайн"))
        addressField = false
        c.synchronize()
        #expect(learned.isEmpty)
        addressField = true
        c.applyGesture(candidates("байна", "байх"))
        c.applySuggestion(Suggestion(text: "байх"))
        #expect(learned.isEmpty)
        addressField = false
        c.applyGesture(candidates("уу"))
        addressField = true
        c.synchronize()
        #expect(learned == ["уу"])
    }

    @Test func latinLettersSurviveTheKeyboardClosing() {
        var settings = InputSettings()
        settings.inputMode = .latin
        let (c, proxy) = make("за ", engine: NoopSuggestionEngine(), settings: settings)
        type("sai", into: c)
        c.settle()
        c.synchronize()
        type("b", into: c)
        #expect(proxy.buffer.hasPrefix("за sai"), "got \(proxy.buffer)")
    }
}
