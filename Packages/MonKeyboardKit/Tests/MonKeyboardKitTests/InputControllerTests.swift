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

/// `BufferTextProxy` variant exposing only `window` characters on each side
/// of the cursor — `UITextDocumentProxy`'s truncated context, which is what
/// broke vertical movement on device (the window edge, often a sentence
/// boundary, looked like the first line and the cursor lurched to it).
private final class WindowedTextProxy: TextProxy {
    private var characters: [Character] = []
    private var cursor = 0
    private let window: Int

    init(window: Int) { self.window = window }

    var buffer: String { String(characters) }

    var textBeforeCursor: String? {
        String(characters[max(0, cursor - window)..<cursor])
    }

    var textAfterCursor: String? {
        String(characters[cursor..<min(characters.count, cursor + window)])
    }

    func insertText(_ text: String) {
        characters.insert(contentsOf: text, at: cursor)
        cursor += text.count
    }

    func deleteBackward() {
        guard cursor > 0 else { return }
        characters.remove(at: cursor - 1)
        cursor -= 1
    }

    func adjustPosition(by offset: Int) {
        cursor = min(max(cursor + offset, 0), characters.count)
    }
}

@Suite struct VerticalCursorTests {

    /// Places the cursor at `|`, applies the vertical move, and returns the
    /// buffer with `|` re-inserted at the landing position. Optionally
    /// truncates the visible context to `window` chars per side.
    private func moved(_ text: String, lines: Int, window: Int? = nil) -> String {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false)
        let proxy: any TextProxy
        let buffer: () -> String
        if let window {
            let windowed = WindowedTextProxy(window: window)
            proxy = windowed
            buffer = { windowed.buffer }
        } else {
            let plain = BufferTextProxy()
            proxy = plain
            buffer = { plain.buffer }
        }
        proxy.insertText(String(parts[0]) + String(parts[1]))
        proxy.adjustPosition(by: -parts[1].count)
        let navigator = LineNavigator(proxy: proxy)
        navigator.move(lines: lines) // in-memory proxies settle synchronously
        proxy.insertText("|")
        return buffer()
    }

    @Test func upPreservesColumn() {
        #expect(moved("абвг\nдеж|з", lines: -1) == "абв|г\nдежз")
    }

    @Test func upClampsToShorterLine() {
        #expect(moved("аб\nвгде|ж", lines: -1) == "аб|\nвгдеж")
    }

    @Test func downPreservesColumn() {
        #expect(moved("аб|вг\nдежзий", lines: 1) == "абвг\nде|жзий")
    }

    @Test func downClampsToShorterLine() {
        #expect(moved("абвгд|е\nжз", lines: 1) == "абвгде\nжз|")
    }

    @Test func multipleLinesKeepTheColumn() {
        #expect(moved("аб\nвг\nде|ж", lines: -2) == "аб|\nвг\nдеж")
        #expect(moved("а|б\nвг\nдеж", lines: 2) == "аб\nвг\nд|еж")
    }

    /// The goal column survives passing through a shorter line.
    @Test func goalColumnRestoredAfterShortLine() {
        #expect(moved("абвгд\nж\nклм|но", lines: -2) == "абв|гд\nж\nклмно")
    }

    @Test func firstLineClampsToStart() {
        #expect(moved("абв|г", lines: -1) == "|абвг")
        #expect(moved("абв\nде|ж", lines: -5) == "|абв\nдеж") // overshoot
    }

    @Test func lastLineClampsToEnd() {
        #expect(moved("аб|вг", lines: 1) == "абвг|")
        #expect(moved("а|б\nвгд", lines: 5) == "аб\nвгд|") // overshoot
    }

    @Test func emptyTargetLine() {
        #expect(moved("абв\n\nде|ж", lines: -1) == "абв\n|\nдеж")
        #expect(moved("аб|в\n\nгд", lines: 1) == "абв\n|\nгд")
    }

    @Test func zeroLinesIsNoop() {
        #expect(moved("аб|в", lines: 0) == "аб|в")
    }

    // MARK: Truncated context (the on-device regression)

    /// The newline sits outside the visible window: the walker must find it
    /// instead of treating the window edge as the line start.
    @Test func truncatedUpStillLandsOnPreviousLine() {
        #expect(moved("абвг\nдеж|з", lines: -1, window: 3) == "абв|г\nдежз")
    }

    @Test func truncatedDownStillLandsOnNextLine() {
        #expect(moved("аб|вг\nдежзий", lines: 1, window: 3) == "абвг\nде|жзий")
    }

    /// Single-line document wider than the window: up means document start,
    /// not the window edge (the old sentence-start lurch).
    @Test func truncatedSingleLineClampsToDocumentStart() {
        #expect(moved("Сайн уу Өнөөдөр сайхан|", lines: -1, window: 8)
            == "|Сайн уу Өнөөдөр сайхан")
    }

    @Test func truncatedDownClampsToDocumentEnd() {
        #expect(moved("абвг\nдеж|з", lines: 1, window: 3) == "абвг\nдежз|")
    }

    /// No newline within the walk budget: restore the starting position
    /// rather than teleporting part-way.
    @Test func budgetExhaustionRestoresPosition() {
        let long = String(repeating: "а", count: LineNavigator.walkBudget + 100)
        #expect(moved(long + "|б", lines: -1, window: 50) == long + "|б")
    }

    @Test func moveCursorLinesDrivesProxy() {
        let proxy = BufferTextProxy()
        proxy.insertText("абв\nгде")
        let c = InputController(proxy: proxy)
        c.moveCursor(lines: -1) // from end of line 2 (col 3) to end of line 1
        proxy.insertText("х")
        #expect(proxy.buffer == "абвх\nгде")
    }

    /// Horizontal motion picks a new lane: the goal column re-derives from
    /// the moved-to position, not the drag's original column.
    @Test func horizontalMoveResetsGoalColumn() {
        let proxy = BufferTextProxy()
        proxy.insertText("абвгд\nжз")
        let navigator = LineNavigator(proxy: proxy)
        navigator.move(lines: -1)  // col 2 → line 1 col 2
        navigator.move(chars: 1)   // col 3, forgets the old lane
        navigator.move(lines: 1)   // back down: clamps to line 2 end (col 2)
        proxy.insertText("|")
        #expect(proxy.buffer == "абвгд\nжз|")
    }
}
