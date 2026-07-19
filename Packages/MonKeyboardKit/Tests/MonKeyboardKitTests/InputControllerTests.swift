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

    @Test func returnStartsNewSentence() {
        let (c, proxy) = make("Сайн")
        c.handle(.return)
        #expect(proxy.buffer == "Сайн\n")
        #expect(c.shiftState == .shifted)
    }
}
