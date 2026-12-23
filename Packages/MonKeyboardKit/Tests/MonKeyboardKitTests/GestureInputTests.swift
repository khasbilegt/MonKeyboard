import Foundation
import Testing
@testable import MonKeyboardKit

/// What a swiped word does to the text and the suggestion bar, as distinct from
/// how a stroke is decoded (GestureDecoderTests). All owner-reported ergonomics
/// from the first device round live here.
@Suite struct GestureInputTests {

    /// Most cases start mid-sentence ("сайн ") so auto-shift is *not* engaged
    /// and the assertions are about gestures rather than capitalisation, which
    /// gets its own test below.
    private func make(_ initial: String = "сайн ") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        return (controller, proxy)
    }

    private func candidates(_ words: String...) -> [GestureCandidate] {
        words.enumerated().map {
            GestureCandidate(word: $1, score: -Double($0))
        }
    }

    @Test func gestureCommitsTheWordWithItsOwnSpace() {
        let (controller, proxy) = make()
        controller.applyGesture(candidates("байна", "байх", "байгаа"))
        #expect(proxy.buffer == "сайн байна")
    }

    /// Owner report 3: a gesture entered the word as a unit, so backspace must
    /// remove the unit — not nibble a letter off the end.
    @Test func backspaceAfterAGestureRemovesTheWholeWord() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(candidates("байна", "байх"))
        #expect(proxy.buffer == "сайн байна")
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн ", "whole swiped word and its space go")
    }

    /// ...but only the first backspace. A second one behaves normally, or
    /// holding backspace would eat the text a word at a time. The whole-word
    /// delete takes the leading space with it, restoring the text exactly.
    @Test func secondBackspaceAfterAGestureIsOrdinary() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(candidates("байна"))
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн ", "the word and the space it brought")
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн", "then ordinary single-character deletes")
    }

    /// Typing after a gesture must not leave the word armed for whole-word
    /// deletion — backspace then belongs to what was just typed. The letter also
    /// collects the space the swipe owed, so it starts a new word.
    @Test func typingEndsTheWholeWordDeleteWindow() {
        let (controller, proxy) = make()
        controller.applyGesture(candidates("байна"))
        controller.handle(.input("х"))
        #expect(proxy.buffer == "сайн байна х", "the owed space lands first")
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн байна ", "only the typed letter")
    }

    /// Owner report 4: all three columns should carry something. Owner report 3:
    /// and none of them may look pressed, since the word is already written.
    @Test func alternativesFillThreeColumnsWithTheBestInTheMiddle() {
        let (controller, _) = make()
        controller.applyGesture(candidates("байна", "байх", "байгаа", "байсан"))
        let slots = controller.suggestions
        #expect(slots.count == 3, "got \(slots.map(\.text))")
        #expect(!slots.contains { $0.isAutocorrect },
                "no pill once the word is written — it reads as a pending action")
        #expect(!slots.contains { $0.text == "байна" }, "the committed word is not re-offered")
    }

    @Test func previewShowsTheLiveWordWithoutTouchingText() {
        let (controller, proxy) = make()
        controller.previewGesture(candidates("байна", "байх", "байгаа"))
        #expect(proxy.buffer == "сайн ", "a preview must never write")
        let slots = controller.suggestions
        #expect(slots[1].text == "байна")
        #expect(slots[1].isAutocorrect)
    }

    /// A single candidate still sits in the middle, padded by a blank spacer
    /// that the bar renders as untappable.
    @Test func singleCandidatePreviewStaysCentred() {
        let (controller, _) = make()
        controller.previewGesture(candidates("байна"))
        let slots = controller.suggestions
        #expect(slots.count == 2)
        #expect(slots[0].text.isEmpty, "left column is a spacer")
        #expect(slots[1].text == "байна")
    }

    @Test func abandonedPreviewClears() {
        let (controller, _) = make()
        controller.previewGesture(candidates("байна", "байх"))
        controller.clearGesturePreview()
        #expect(!controller.suggestions.contains { $0.isAutocorrect && $0.text == "байна" })
    }

    /// Clearing a preview must not undo a committed word.
    @Test func clearingPreviewLeavesACommittedGestureAlone() {
        let (controller, proxy) = make()
        controller.applyGesture(candidates("байна", "байх"))
        controller.clearGesturePreview()
        #expect(proxy.buffer == "сайн байна")
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн ", "still deletable as a whole word")
    }

    /// Tapping an alternative replaces the swiped word rather than appending
    /// after it, and the replacement is itself deletable as a unit.
    @Test func tappingAnAlternativeReplacesTheSwipedWord() {
        let (controller, proxy) = make()
        controller.applyGesture(candidates("байна", "байх", "байгаа"))
        controller.applySuggestion(Suggestion(text: "байх"))
        // Accepting COMPLETES the word, so it takes a real trailing space.
        #expect(proxy.buffer == "сайн байх ")
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн байх", "an accepted word deletes normally")
    }

    /// A gesture at a sentence start is capitalised like a typed word — and the
    /// middle-column pill must survive that restyling (it used to be dropped).
    @Test func gestureAtASentenceStartIsCapitalised() {
        let (controller, proxy) = make("")
        controller.previewGesture(candidates("байна", "байх"))
        let preview = controller.suggestions
        #expect(preview[1].text == "Байна")
        #expect(preview[1].isAutocorrect, "the pill must survive auto-shift restyling")
        controller.applyGesture(candidates("байна", "байх"))
        #expect(proxy.buffer == "Байна")
    }
}

/// Owner reports from the second device round: space placement and word pickup.
@Suite struct GestureSpacingTests {

    private func make(_ initial: String) -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        return (InputController(proxy: proxy,
                                engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())),
                proxy)
    }

    private func one(_ word: String) -> [GestureCandidate] {
        [GestureCandidate(word: word, score: 0)]
    }

    /// Owner report 1: the space leads, so the text always ends on the word and
    /// punctuation attaches without deleting anything first.
    @Test func punctuationAttachesDirectlyAfterASwipe() {
        // A comma ends the composition, so the gesture appends rather than
        // replacing — and it brings its own leading space.
        let (controller, proxy) = make("сайн,")
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "сайн, байна")
        controller.handle(.input(","))
        #expect(proxy.buffer == "сайн, байна,", "no stray space before the comma")
    }

    /// A swipe over an in-progress word replaces it, rather than appending.
    @Test func gestureReplacesAnActiveComposition() {
        let (controller, proxy) = make("сайн ")
        controller.handle(.input("б"))
        controller.handle(.input("а"))
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "сайн байна")
    }

    @Test func noLeadingSpaceAtTheStartOfTheField() {
        let (controller, proxy) = make("")
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "Байна")
    }

    @Test func noDoubledSpaceAfterExistingWhitespace() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "сайн байна")
    }

    @Test func leadingSpaceLogicDirectly() {
        #expect(!InputController.needsLeadingSpace(before: ""))
        #expect(!InputController.needsLeadingSpace(before: "сайн "))
        #expect(!InputController.needsLeadingSpace(before: "сайн\n"))
        #expect(InputController.needsLeadingSpace(before: "сайн"))
        #expect(InputController.needsLeadingSpace(before: "сайн,"))
        // Openers hug the word they introduce.
        for opener in ["(", "«", "“", "-", "/"] {
            #expect(!InputController.needsLeadingSpace(before: "сайн \(opener)"),
                    "after \(opener)")
        }
    }

    /// Owner report 5: a word taught to the keyboard must be swipeable at once,
    /// and a banished one must not come back through a gesture.
    /// The app lets people add words the dictionary already has.
    @Test func aUserWordAlreadyInTheListIsNotListedTwice() throws {
        let plain = try #require(GestureDecoder.bundled())
        let decoder = try #require(GestureDecoder.bundled(extraWords: ["байна", "өчигдөржингөө", "өчигдөржингөө"]))
        #expect(decoder.vocabularyCount == plain.vocabularyCount + 1)
        #expect(decoder.logFrequency(of: "байна") == plain.logFrequency(of: "байна"), "adding it never demotes it")
    }

    @Test func personalWordsAreSwipeableAndRemovedOnesAreNot() throws {
        let plain = try #require(GestureDecoder.bundled())
        let withUser = try #require(GestureDecoder.bundled(extraWords: ["оюутэлмэн"]))
        #expect(withUser.vocabularyCount == plain.vocabularyCount + 1)

        let excluding = try #require(GestureDecoder.bundled(excluding: ["байна"]))
        #expect(excluding.vocabularyCount == plain.vocabularyCount - 1)
    }
}

/// Consecutive gestures. The first version of this deleted the previous word on
/// every new swipe, because `currentWord` stays on a committed gesture so that
/// typing can extend it — and no test had ever run two gestures in a row.
@Suite struct GestureSequenceTests {

    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        return (InputController(proxy: proxy,
                                engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())),
                proxy)
    }

    private func one(_ word: String) -> [GestureCandidate] {
        [GestureCandidate(word: word, score: 0)]
    }

    @Test func consecutiveGesturesAccumulateWords() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.applyGesture(one("байна"))
        controller.applyGesture(one("юу"))
        #expect(proxy.buffer == "Сайн байна юу")
    }

    /// Each committed word stays deletable as a unit, and deleting one must not
    /// disturb the word before it.
    @Test func backspaceAfterTheSecondGestureRemovesOnlyTheSecond() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.applyGesture(one("байна"))
        controller.handle(.backspace)
        #expect(proxy.buffer == "Сайн")
    }

    /// Owner report: swipe three words, backspace the third, swipe again — the
    /// new word must land third. The whole-word delete leaves the caret on the
    /// second word, and the next swipe used to take that finished word for a
    /// composition and overwrite it.
    @Test func swipeAfterDeletingASwipedWordAppendsInsteadOfReplacing() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.applyGesture(one("байна"))
        controller.applyGesture(one("юу"))
        controller.handle(.backspace)
        #expect(proxy.buffer == "Сайн байна")
        controller.applyGesture(one("уу"))
        #expect(proxy.buffer == "Сайн байна уу", "the second word must survive")
        controller.handle(.backspace)
        #expect(proxy.buffer == "Сайн байна", "and the new word deletes as a unit")
    }

    /// Same, with shift pressed in between for a capital: navigation keys must
    /// not make the second word replaceable again.
    @Test func shiftBetweenTheDeleteAndTheSwipeStillAppends() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.applyGesture(one("байна"))
        controller.handle(.backspace)
        controller.handle(.shift)
        controller.applyGesture(one("бат"))
        #expect(proxy.buffer == "Сайн Бат")
    }

    /// Typing between gestures starts a NEW word (the owed space lands first),
    /// and those letters are a composition the next gesture replaces.
    @Test func gestureReplacesLettersTypedAfterAGesture() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.handle(.input("б"))
        controller.handle(.input("а"))
        #expect(proxy.buffer == "Сайн ба", "owed space, then a new word")
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "Сайн байна", "only the composition is replaced")
    }

    @Test func spaceBetweenGesturesKeepsBothWords() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.handle(.space)
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "Сайн байна", "no doubled space")
    }

    @Test func alternativesStillReplaceRatherThanAccumulate() {
        let (controller, proxy) = make()
        controller.applyGesture(one("сайн"))
        controller.applyGesture([GestureCandidate(word: "байна", score: 0),
                                 GestureCandidate(word: "байх", score: -1)])
        controller.applySuggestion(Suggestion(text: "байх"))
        #expect(proxy.buffer == "Сайн байх ")
    }
}

/// The deferred-space model, exactly as the owner specified it from the system
/// keyboard: a swiped word owes a space, and what comes next decides whether it
/// is ever written. Accepting a suggestion instead completes the word outright,
/// so it takes a real trailing space that punctuation later removes.
@Suite struct GestureSpaceTimingTests {

    private func make() -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText("сайн ")
        return (InputController(proxy: proxy,
                                engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())),
                proxy)
    }

    private func one(_ word: String) -> [GestureCandidate] {
        [GestureCandidate(word: word, score: 0)]
    }

    // MARK: Owner report 2 — the owed space

    @Test func aLetterAfterASwipeCollectsTheOwedSpace() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.handle(.input("х"))
        #expect(proxy.buffer == "сайн байна х")
    }

    @Test func aDigitAfterASwipeAlsoCollectsIt() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.handle(.input("7"))
        #expect(proxy.buffer == "сайн байна 7")
    }

    @Test func punctuationAfterASwipeDoesNot() {
        for mark in [",", ".", "?", "!", "»", ":"] {
            let (controller, proxy) = make()
            controller.applyGesture(one("байна"))
            controller.handle(.input(mark))
            #expect(proxy.buffer == "сайн байна\(mark)", "for \(mark)")
        }
    }

    @Test func spaceBarAfterASwipeWritesExactlyOne() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.handle(.space)
        #expect(proxy.buffer == "сайн байна ")
    }

    /// A space finishes the swiped word, so it is no longer the unit backspace
    /// removes — the space is. Leaving the unit armed made backspace delete as
    /// many characters as the word was long, from text that had grown since.
    @Test func aSpaceAfterASwipeEndsTheWholeWordWindow() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.handle(.space)
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн байна", "only the space it just wrote")
    }

    /// Owner report: swipe, double-space for the full stop, then one backspace.
    /// The stale whole-word unit deleted five characters from "сайн байна. ",
    /// eating back into the word instead of lifting the trailing space.
    @Test func backspaceAfterADoubleSpaceFullStopRemovesOnlyTheSpace() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.handle(.space)
        controller.handle(.space)
        #expect(proxy.buffer == "сайн байна. ", "two presses make the full stop")
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн байна.", "the word keeps its full stop")
    }

    @Test func classificationOfWhatEarnsASpace() {
        #expect(InputController.wantsSpaceBefore("х"))
        #expect(InputController.wantsSpaceBefore("7"))
        #expect(!InputController.wantsSpaceBefore(","))
        #expect(!InputController.wantsSpaceBefore("."))
        #expect(!InputController.wantsSpaceBefore("«"))
    }

    // MARK: Owner report 1 and 3 — accepted suggestions

    @Test func twoSuggestionsInARowGiveTwoWords() {
        let (controller, proxy) = make()
        controller.applyGesture([GestureCandidate(word: "байна", score: 0),
                                 GestureCandidate(word: "байх", score: -1)])
        controller.applySuggestion(Suggestion(text: "байх"))
        #expect(proxy.buffer == "сайн байх ", "replaced the swipe, with a space")
        controller.applySuggestion(Suggestion(text: "юу"))
        #expect(proxy.buffer == "сайн байх юу ", "a second word, not a replacement")
    }

    @Test func punctuationAfterAnAcceptedSuggestionEatsTheTrailingSpace() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.applySuggestion(Suggestion(text: "байх"))
        #expect(proxy.buffer == "сайн байх ")
        controller.handle(.input(","))
        #expect(proxy.buffer == "сайн байх,")
    }

    @Test func aLetterAfterAnAcceptedSuggestionKeepsTheSpace() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.applySuggestion(Suggestion(text: "байх"))
        controller.handle(.input("ю"))
        #expect(proxy.buffer == "сайн байх ю", "space already written, not doubled")
    }

    @Test func spaceBarAfterAnAcceptedSuggestionIsNotDoubled() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.applySuggestion(Suggestion(text: "байх"))
        controller.handle(.space)
        #expect(proxy.buffer == "сайн байх ")
    }

    /// The press that an accepted suggestion's own space swallows is still a
    /// press, so the next one ends the sentence. It used to write a second
    /// space instead, which left a full stop unreachable after any suggestion
    /// tap — every following press then sat on a space, never on a letter.
    @Test func doubleSpaceAfterAnAcceptedSuggestionMakesAFullStop() {
        let (controller, proxy) = make()
        controller.applyGesture(one("байна"))
        controller.applySuggestion(Suggestion(text: "байх"))
        #expect(proxy.buffer == "сайн байх ")
        controller.handle(.space)
        controller.handle(.space)
        #expect(proxy.buffer == "сайн байх. ", "got \(proxy.buffer)")
    }
}

/// Owner reports from the third device round: a selected word backspaced while a
/// swipe was still queued, and a digit arriving unspaced.
@Suite struct GestureSelectionTests {

    private func make(_ initial: String) -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        return (InputController(proxy: proxy,
                                engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())),
                proxy)
    }

    private func one(_ word: String) -> [GestureCandidate] {
        [GestureCandidate(word: word, score: 0)]
    }

    /// Owner report 1. Double-tapping a word and pressing backspace must remove
    /// exactly that word. The whole-word gesture delete used to keep deleting
    /// past the selection and eat the words either side.
    @Test func backspaceOnASelectionRemovesOnlyTheSelection() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        #expect(proxy.buffer == "сайн байна")
        proxy.select("байна")            // double-tap
        controller.synchronize()          // what selectionDidChange delivers
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн ", "the first word and its space survive")
    }

    /// Even without a selectionDidChange having arrived, a live selection must
    /// veto every multi-character delete path.
    @Test func selectionVetoesWholeWordDeleteEvenWithStaleState() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        proxy.select("байна")
        controller.handle(.backspace)     // no synchronize: state is stale
        #expect(proxy.buffer == "сайн ")
    }

    /// And the space that follows must be a space, not a full stop — the
    /// double-space-period rule only fires on a genuine trailing space.
    @Test func spaceAfterDeletingASelectionInsertsASpace() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        proxy.select("байна")
        controller.synchronize()
        controller.handle(.backspace)
        controller.handle(.space)
        #expect(proxy.buffer == "сайн  ", "got \(proxy.buffer)")
        #expect(!proxy.buffer.contains("."), "no full stop, got \(proxy.buffer)")
    }

    /// Owner report 2: a digit lives on the numbers layer, so reaching it means a
    /// .switchLayer first. That must not discard the space the swipe owed.
    @Test func switchingLayersKeepsTheOwedSpaceForADigit() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        controller.handle(.switchLayer(.numbers))
        controller.handle(.input("7"))
        #expect(proxy.buffer == "сайн байна 7")
    }

    @Test func shiftDoesNotDiscardTheOwedSpaceEither() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        controller.handle(.shift)
        controller.handle(.input("х"))
        #expect(proxy.buffer == "сайн байна Х")
    }

    /// A moved caret invalidates the queued word, so backspace there is ordinary.
    @Test func movingTheCaretEndsTheWholeWordWindow() {
        let (controller, proxy) = make("сайн ")
        controller.applyGesture(one("байна"))
        controller.synchronize()          // as a caret tap would deliver
        controller.handle(.backspace)
        #expect(proxy.buffer == "сайн байн", "one character, not the word")
    }
}

/// The double-space-period rule needs two space PRESSES. It used to test only
/// whether the text ended with a space, so a single press became a full stop
/// whenever one was already there — after deleting a selected word, or after
/// moving the caret past one.
@Suite struct DoubleSpacePeriodTests {

    private func make(_ initial: String) -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        return (InputController(proxy: proxy,
                                engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())),
                proxy)
    }

    @Test func twoPressesStillMakeAFullStop() {
        let (controller, proxy) = make("сайн")
        controller.handle(.space)
        controller.handle(.space)
        #expect(proxy.buffer == "сайн. ")
    }

    @Test func onePressOntoAnExistingSpaceDoesNot() {
        let (controller, proxy) = make("сайн ")
        controller.handle(.space)
        #expect(proxy.buffer == "сайн  ", "got \(proxy.buffer)")
    }

    @Test func aThirdPressDoesNotCascade() {
        let (controller, proxy) = make("сайн")
        controller.handle(.space)
        controller.handle(.space)
        controller.handle(.space)
        #expect(proxy.buffer == "сайн.  ", "got \(proxy.buffer)")
    }

    /// The two states the second press can arrive in: on the letter, when the
    /// space it pays for was only owed, and on that letter's single trailing
    /// space. Anything else keeps its plain space.
    @Test func theTwoAnchorsAFullStopCanReplace() {
        #expect(InputController.fullStopReplacement(in: "сайн") == 0,
                "on the letter: append, delete nothing")
        #expect(InputController.fullStopReplacement(in: "сайн ") == 1,
                "on its trailing space: replace that space")
        #expect(InputController.fullStopReplacement(in: "7") == 0, "digits end sentences too")
        #expect(InputController.fullStopReplacement(in: "сайн  ") == nil, "a second space")
        #expect(InputController.fullStopReplacement(in: "сайн. ") == nil, "already ended")
        #expect(InputController.fullStopReplacement(in: "сайн,") == nil, "punctuation is not a word")
        #expect(InputController.fullStopReplacement(in: " ") == nil, "nothing to end")
        #expect(InputController.fullStopReplacement(in: "") == nil, "empty field")
    }

    @Test func aCaretMoveBreaksTheSpaceRun() {
        let (controller, proxy) = make("сайн")
        controller.handle(.space)
        controller.synchronize()   // caret tapped elsewhere and back
        controller.handle(.space)
        #expect(!proxy.buffer.contains("."), "got \(proxy.buffer)")
    }
}

/// Owner report (build 109): swipe, space, swipe, space wrote a full stop
/// after every second word. The double-space rule saw two space *presses*
/// because the swipe in between was not a key and never cleared the flag.
@Suite struct GestureDoubleSpaceTests {
    @Test func spaceAfterEachSwipedWordIsJustASpace() {
        let proxy = BufferTextProxy()
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        let words = ["сайн", "байна", "уу"]
        for word in words {
            controller.applyGesture([GestureCandidate(word: word, score: 0)])
            controller.handle(.space)
        }
        #expect(proxy.buffer == "Сайн байна уу ", "got \(proxy.buffer)")
    }

    /// Owner rule: a double *tap*. Two spaces with a pause between them are
    /// two spaces.
    @Test func aSlowSecondSpaceIsJustASpace() {
        let proxy = BufferTextProxy()
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        var clock: TimeInterval = 100
        controller.now = { clock }
        for letter in "сайн" { controller.handle(.input(String(letter))) }
        controller.handle(.space)
        clock += InputController.doubleSpaceWindow + 0.2
        controller.handle(.space)
        #expect(proxy.buffer == "Сайн  ", "a slow second space made a full stop: \(proxy.buffer)")

        // ...and a quick one still does.
        for letter in "уу" { controller.handle(.input(String(letter))) }
        controller.handle(.space)
        clock += 0.15
        controller.handle(.space)
        #expect(proxy.buffer == "Сайн  уу. ", "got \(proxy.buffer)")
    }

    @Test func twoQuickSpacesAfterASwipeStillMakeAFullStop() {
        let proxy = BufferTextProxy()
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        controller.applyGesture([GestureCandidate(word: "байна", score: 0)])
        controller.handle(.space)
        controller.handle(.space)
        #expect(proxy.buffer == "Байна. ", "got \(proxy.buffer)")
    }
}

/// The observation hooks the swipe recorder relies on. They must fire for
/// words the user composed and stay silent for words merely under the caret.
@Suite struct InputObservationTests {

    private func make(_ initial: String = "сайн ") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        return (controller, proxy)
    }

    private func candidates(_ words: String...) -> [GestureCandidate] {
        words.enumerated().map { GestureCandidate(word: $1, score: -Double($0)) }
    }

    @Test func gestureCommitAndAlternativePickAreReported() {
        let (controller, _) = make()
        var committed: [(String, InputController.WordCommitSource)] = []
        var replaced: [String] = []
        controller.onWordCommitted = { committed.append(($0, $1)) }
        controller.onGestureReplaced = { replaced.append($0) }

        controller.applyGesture(candidates("ахмад", "ахад", "ард"))
        #expect(committed.map(\.0) == ["ахмад"])
        #expect(committed.first?.1 == .gesture)

        controller.applySuggestion(Suggestion(text: "ахад"))
        #expect(replaced == ["ахад"])
    }

    @Test func wholeWordDeleteThenRetypeReportsBoth() {
        let (controller, proxy) = make("сайн ")
        var deleted: [String] = []
        var committed: [(String, InputController.WordCommitSource)] = []
        controller.onGestureDeleted = { deleted.append($0) }
        controller.onWordCommitted = { committed.append(($0, $1)) }

        // Two swipes, then delete the second: the caret lands on the end of
        // the first swiped word, which is finished text, not a composition.
        controller.applyGesture(candidates("байна"))
        controller.applyGesture(candidates("ахмад", "ахад"))
        #expect(proxy.buffer == "сайн байна ахмад")
        controller.handle(.backspace)
        #expect(deleted == ["ахмад"])
        #expect(proxy.buffer == "сайн байна")

        // The space after the leftover word finishes nothing the user composed
        // here — it must NOT be reported as a commit.
        controller.handle(.space)
        #expect(proxy.buffer == "сайн байна ")
        #expect(committed.map(\.0) == ["байна", "ахмад"], "only the gestures so far, got \(committed.map(\.0))")

        for letter in "ахад" { controller.handle(.input(String(letter))) }
        controller.handle(.space)
        #expect(committed.map(\.0) == ["байна", "ахмад", "ахад"])
        #expect(committed.last?.1 == .typed)
        #expect(proxy.buffer == "сайн байна ахад ")
    }

    @Test func autocorrectedWordIsReportedAsCorrected() {
        let (controller, proxy) = make()
        var committed: [String] = []
        controller.onWordCommitted = { word, _ in committed.append(word) }
        for letter in "сайхн" { controller.handle(.input(String(letter))) }
        controller.handle(.space)
        #expect(proxy.buffer.hasSuffix("сайхан "), "got \(proxy.buffer)")
        #expect(committed == ["сайхан"])
    }

    @Test func extendingTheWordUnderTheCaretCountsAsComposition() {
        // A word re-derived from the document plus typed letters IS composed
        // text once letters land: the hook reports the resulting word.
        let (controller, _) = make("байн")
        var committed: [String] = []
        controller.onWordCommitted = { word, _ in committed.append(word) }
        controller.handle(.input("а"))
        controller.handle(.space)
        #expect(committed == ["байна"])
    }

    @Test func returnFinishesATypedWord() {
        let (controller, _) = make("сайн ")
        var committed: [String] = []
        controller.onWordCommitted = { word, _ in committed.append(word) }
        for letter in "сайн" { controller.handle(.input(String(letter))) }
        controller.handle(.return)
        #expect(committed == ["сайн"])
    }
}

/// The button beside the bar: "that swipe was wrong, it should have been…".
@Suite struct GestureCorrectionTests {

    private final class Log { var corrected: [[String]] = []; var learned: [String] = [] }

    private func make(_ initial: String = "сайн ") -> (InputController, BufferTextProxy, Log) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        let log = Log()
        controller.onGestureCorrected = { log.corrected.append([$0, $1]) }
        controller.onLearnWord = { log.learned.append($0) }
        return (controller, proxy, log)
    }

    private func candidates(_ words: String...) -> [GestureCandidate] {
        words.enumerated().map { GestureCandidate(word: $1, score: -Double($0)) }
    }

    private func type(_ text: String, into controller: InputController) {
        for letter in text { controller.handle(.input(String(letter))) }
    }

    @Test func correctingTakesTheWordOutAndMapsTheNextOne() {
        let (controller, proxy, log) = make("сайн")
        controller.applyGesture(candidates("төгс", "төгөс"))
        #expect(proxy.buffer == "сайн төгс")
        #expect(controller.canCorrectGesture)
        controller.beginCorrectingGesture()
        #expect(proxy.buffer == "сайн")
        #expect(controller.correctingGesture == "төгс")
        #expect(controller.suggestions.isEmpty)

        type("төгсбилэг", into: controller)
        #expect(proxy.buffer == "сайн төгсбилэг", "the space the swipe had comes back")
        #expect(!controller.suggestions.contains { $0.isAutocorrect })
        controller.handle(.space)
        #expect(proxy.buffer == "сайн төгсбилэг ")
        #expect(log.corrected == [["төгс", "төгсбилэг"]])
        #expect(log.learned == ["төгсбилэг"], "a word it did not know becomes the user's")
        #expect(controller.correctingGesture == nil)
    }

    /// What is typed in place of a wrong swipe is meant, even where the
    /// keyboard would normally fix it.
    @Test func nothingIsAutocorrectedWhileCorrecting() {
        let (controller, proxy, log) = make()
        controller.applyGesture(candidates("ахмад"))
        controller.beginCorrectingGesture()
        type("сайхн", into: controller)
        controller.handle(.space)
        #expect(proxy.buffer == "сайн сайхн ")
        #expect(log.corrected == [["ахмад", "сайхн"]])
    }

    @Test func aBarTapOrPunctuationAlsoEndsTheCorrection() {
        for finish in ["tap", "."] {
            let (controller, _, log) = make()
            controller.applyGesture(candidates("ахмад"))
            controller.beginCorrectingGesture()
            type("байна", into: controller)
            if finish == "tap" {
                controller.applySuggestion(Suggestion(text: "байгаа"))
            } else {
                controller.handle(.input("."))
            }
            #expect(log.corrected == [["ахмад", finish == "tap" ? "байгаа" : "байна"]], "\(finish)")
            #expect(log.learned.isEmpty)
        }
    }

    @Test func aCorrectedSentenceStartStaysCapitalised() {
        let (controller, proxy, log) = make("")
        controller.applyGesture(candidates("ахмад"))
        #expect(proxy.buffer == "Ахмад")
        controller.beginCorrectingGesture()
        #expect(controller.shiftState == .shifted)
        type("байна", into: controller)
        controller.handle(.space)
        #expect(proxy.buffer.lowercased() == "байна ")
        #expect(log.corrected.count == 1)
    }

    @Test func cancellingBringsTheWordBack() {
        let (controller, proxy, log) = make("сайн")
        controller.applyGesture(candidates("ахмад"))
        controller.beginCorrectingGesture()
        controller.cancelCorrectingGesture()
        #expect(proxy.buffer == "сайн ахмад")
        #expect(controller.correctingGesture == nil)
        controller.handle(.input("б"))
        #expect(proxy.buffer == "сайн ахмад б")
        #expect(log.corrected.isEmpty)
    }

    /// A second swipe is a new guess. It is not taken for the answer, and can
    /// be corrected in turn.
    @Test func swipingAgainEndsTheCorrection() {
        let (controller, proxy, log) = make("сайн")
        controller.applyGesture(candidates("ахмад"))
        controller.beginCorrectingGesture()
        controller.applyGesture(candidates("байна"))
        #expect(proxy.buffer == "сайн байна")
        #expect(controller.correctingGesture == nil)
        #expect(controller.canCorrectGesture)
        #expect(log.corrected.isEmpty)
    }

    @Test func onlyAFreshSwipeCanBeCorrected() {
        let (controller, proxy, _) = make()
        #expect(!controller.canCorrectGesture)
        controller.applyGesture(candidates("ахмад"))
        #expect(controller.canCorrectGesture)
        controller.handle(.space)
        #expect(!controller.canCorrectGesture)
        controller.beginCorrectingGesture()
        #expect(proxy.buffer == "сайн ахмад ")
    }

    @Test func movingTheCaretEndsTheCorrection() {
        let (controller, _, log) = make("сайн")
        controller.applyGesture(candidates("ахмад"))
        controller.beginCorrectingGesture()
        controller.synchronize()
        #expect(controller.correctingGesture == "ахмад", "the host echoing our own edit is no move")
        controller.moveCursor(by: -2)
        controller.synchronize()
        #expect(controller.correctingGesture == nil)
        type("б", into: controller)
        controller.handle(.space)
        #expect(log.corrected.isEmpty)
    }
}
