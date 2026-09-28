import Testing
@testable import MonKeyboardKit

@Suite struct InputControllerTests {

    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        let controller = InputController(proxy: proxy)
        return (controller, proxy)
    }

    @Test func typingComposesWord() {
        let (c, proxy) = make()
        for letter in ["с", "а", "й", "н"] { c.handle(.input(letter)) }
        #expect(proxy.buffer == "Сайн") // auto-shift at document start
        #expect(c.currentWord == "Сайн")
    }

    @Test func autoShiftAtDocumentStartOnly() {
        let (atStart, _) = make()
        #expect(atStart.shiftState == .shifted)

        let (midWord, _) = make("сайн")
        #expect(midWord.shiftState == .lowercase)
    }

    @Test func autoShiftAfterSentenceEnd() {
        let (c, _) = make("Сайн уу. ")
        #expect(c.shiftState == .shifted)

        let (noSpace, _) = make("Сайн уу.")
        #expect(noSpace.shiftState == .lowercase)

        let (newline, _) = make("Сайн уу\n")
        #expect(newline.shiftState == .shifted)
    }

    @Test func oneShotShiftRevertsAfterLetter() {
        let (c, proxy) = make("аа ")
        c.handle(.shift)
        c.handle(.input("б"))
        c.handle(.input("б"))
        #expect(proxy.buffer == "аа Бб")
        #expect(c.shiftState == .lowercase)
    }

    @Test func capsLockPersists() {
        let (c, proxy) = make("аа ")
        c.engageCapsLock()
        c.handle(.input("б"))
        c.handle(.input("б"))
        #expect(proxy.buffer == "аа ББ")
        #expect(c.shiftState == .capsLock)
    }

    @Test func doubleSpaceInsertsPeriod() {
        let (c, proxy) = make("Сайн")
        c.handle(.space)
        c.handle(.space)
        #expect(proxy.buffer == "Сайн. ")
        #expect(c.shiftState == .shifted) // and auto-shift kicks in
    }

    @Test func doubleSpaceAfterPunctuationDoesNotAddPeriod() {
        let (c, proxy) = make("Сайн,")
        c.handle(.space)
        c.handle(.space)
        #expect(proxy.buffer == "Сайн,  ")
    }

    @Test func backspaceShrinksCurrentWord() {
        let (c, _) = make("сайн")
        #expect(c.currentWord == "сайн")
        c.handle(.backspace)
        #expect(c.currentWord == "сай")
    }

    @Test func backspaceAcrossSpaceRecoversPreviousWord() {
        let (c, _) = make("сайн уу ")
        #expect(c.currentWord.isEmpty)
        c.handle(.backspace)
        #expect(c.currentWord == "уу")
    }

    @Test func punctuationBreaksComposition() {
        let (c, _) = make("сайн")
        c.handle(.switchLayer(.numbers))
        c.handle(.input(","))
        #expect(c.currentWord.isEmpty)
        #expect(c.layer == .numbers)
    }

    /// The pad is a layer like any other: digits type as typed, it stays up
    /// between them, and АБВ brings the letters back.
    @Test func numpadTypesDigitsAndLatches() {
        let (c, proxy) = make("утас ")
        c.handle(.switchLayer(.numpad))
        for digit in ["9", "9", "1", "1"] { c.handle(.input(digit)) }
        #expect(c.layer == .numpad)
        c.handle(.backspace)
        #expect(proxy.textBeforeCursor == "утас 991")
        c.handle(.switchLayer(.letters))
        #expect(c.layer == .letters)
    }

    // MARK: - Autocorrect flow (real engine, seed lexicon)

    private func makeWithEngine(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        let controller = InputController(
            proxy: proxy,
            engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())
        )
        return (controller, proxy)
    }

    @Test func autocorrectAppliesOnSpace() {
        let (c, proxy) = makeWithEngine()
        for letter in ["с", "а", "и", "н"] { c.handle(.input(letter)) }
        #expect(proxy.buffer == "Саин") // auto-shift capitalized, typo intact
        c.handle(.space)
        #expect(proxy.buffer == "Сайн ") // и → й corrected, case preserved
    }

    @Test func backspaceRevertsAutocorrect() {
        let (c, proxy) = makeWithEngine()
        for letter in ["с", "а", "и", "н"] { c.handle(.input(letter)) }
        c.handle(.space)
        #expect(proxy.buffer == "Сайн ")
        c.handle(.backspace)
        #expect(proxy.buffer == "Саин") // the user meant it — restore
        #expect(c.currentWord == "Саин")
        c.handle(.backspace) // second backspace is a normal delete
        #expect(proxy.buffer == "Саи")
    }

    @Test func knownWordPassesThroughUncorrected() {
        let (c, proxy) = makeWithEngine()
        for letter in ["с", "а", "й", "н"] { c.handle(.input(letter)) }
        c.handle(.space)
        #expect(proxy.buffer == "Сайн ")
        c.handle(.backspace)
        #expect(proxy.buffer == "Сайн") // plain delete, no revert surprise
    }

    @Test func autocorrectDisabledBySetting() {
        let (c, proxy) = makeWithEngine()
        c.settings.autocorrect = false
        for letter in ["с", "а", "и", "н"] { c.handle(.input(letter)) }
        c.handle(.space)
        #expect(proxy.buffer == "Саин ")
    }

    @Test func suggestionTapReplacesCurrentWord() {
        let (c, proxy) = makeWithEngine()
        for letter in ["б", "а", "я"] { c.handle(.input(letter)) }
        c.applySuggestion(Suggestion(text: "Баярлалаа"))
        #expect(proxy.buffer == "Баярлалаа ")
        #expect(c.currentWord.isEmpty)
    }

    @Test func literalTapLearnsTypedWord() {
        let (c, proxy) = makeWithEngine()
        var learned: [String] = []
        c.onLearnWord = { learned.append($0) }

        for letter in ["з", "у", "р", "м", "д"] { c.handle(.input(letter)) }
        let literal = c.suggestions[0]
        #expect(literal.isLiteral)
        c.applySuggestion(literal)
        #expect(learned == ["Зурмд"]) // unknown typed word gets saved
        #expect(proxy.buffer == "Зурмд ")

        // Known words are not re-learned.
        for letter in ["с", "а", "й", "н"] { c.handle(.input(letter)) }
        c.applySuggestion(c.suggestions[0])
        #expect(learned.count == 1)
    }

    @Test func returnStartsNewSentence() {
        let (c, proxy) = make("Сайн")
        c.handle(.return)
        #expect(proxy.buffer == "Сайн\n")
        #expect(c.shiftState == .shifted)
    }
}

@Suite struct CursorMoveTests {

    @Test func moveAdjustsInsertionPoint() {
        let proxy = BufferTextProxy()
        proxy.insertText("абвг")
        let c = InputController(proxy: proxy)
        c.moveCursor(by: -2)
        proxy.insertText("|")
        #expect(proxy.buffer == "аб|вг")
    }

    @Test func moveClampsAtDocumentEdges() {
        let proxy = BufferTextProxy()
        proxy.insertText("аб")
        let c = InputController(proxy: proxy)
        c.moveCursor(by: -10)
        proxy.insertText("|")
        c.moveCursor(by: 10)
        proxy.insertText("|")
        #expect(proxy.buffer == "|аб|")
    }

    /// Moving re-derives composition state at the new position.
    @Test func moveResynchronizesCurrentWord() {
        let proxy = BufferTextProxy()
        proxy.insertText("сайн уу")
        let c = InputController(proxy: proxy)
        c.moveCursor(by: -3)
        #expect(c.currentWord == "сайн")
    }
}
