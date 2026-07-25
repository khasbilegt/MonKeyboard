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

@Suite struct VerticalCursorTests {

    /// Offset for moving `lines` from a cursor placed at `|` in the text.
    private func offset(_ text: String, lines: Int) -> Int {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false)
        return InputController.verticalMoveOffset(
            before: String(parts[0]), after: String(parts[1]), lines: lines
        )
    }

    @Test func upPreservesColumn() {
        #expect(offset("абвг\nдеж|з", lines: -1) == -5) // col 3 → col 3
    }

    @Test func upClampsToShorterLine() {
        #expect(offset("аб\nвгде|ж", lines: -1) == -5) // col 4 → col 2 (line end)
    }

    @Test func downPreservesColumn() {
        #expect(offset("аб|вг\nдежзий", lines: 1) == 5) // col 2 → col 2
    }

    @Test func downClampsToShorterLine() {
        #expect(offset("абвгд|е\nжз", lines: 1) == 4) // col 5 → col 2 (line end)
    }

    @Test func multipleLinesInOneStep() {
        #expect(offset("аб\nвг\nде|ж", lines: -2) == -6) // two lines up, col 2
        #expect(offset("а|б\nвг\nдеж", lines: 2) == 6)   // two lines down, col 1
    }

    @Test func firstLineClampsToStart() {
        #expect(offset("абв|г", lines: -1) == -3)
        #expect(offset("абв\nде|ж", lines: -5) == -6) // overshoot → doc start
    }

    @Test func lastLineClampsToEnd() {
        #expect(offset("аб|вг", lines: 1) == 2)
        #expect(offset("а|б\nвгд", lines: 5) == 5) // overshoot → context end
    }

    @Test func emptyTargetLine() {
        #expect(offset("абв\n\nде|ж", lines: -1) == -3) // up into empty line
        #expect(offset("аб|в\n\nгд", lines: 1) == 2)    // down into empty line
    }

    @Test func zeroLinesIsNoop() {
        #expect(offset("аб|в", lines: 0) == 0)
    }

    @Test func moveCursorLinesDrivesProxy() {
        let proxy = BufferTextProxy()
        proxy.insertText("абв\nгде")
        let c = InputController(proxy: proxy)
        c.moveCursor(lines: -1) // from end of line 2 (col 3) to end of line 1
        proxy.insertText("х")
        #expect(proxy.buffer == "абвх\nгде")
    }
}
