import Testing
@testable import MonKeyboardKit

@Suite struct MongolianLayoutTests {

    @Test func letterRowsMatchSystemArrangement() {
        #expect(MongolianLayout.letterRows[0].count == 12)
        #expect(MongolianLayout.letterRows[1].count == 12)
        #expect(MongolianLayout.letterRows[2].count == 9)
        // System keyboard row endings (device-verified)
        #expect(MongolianLayout.letterRows[0].last == "е")
        #expect(MongolianLayout.letterRows[1].last == "ю")
        #expect(MongolianLayout.letterRows[2].last == "в")
    }

    @Test func letterLayerCoversKeysWithoutDuplicates() {
        let keys = MongolianLayout.letterRows.flatMap { $0 }
        #expect(keys.count == Set(keys).count, "duplicate key on letter layer")
        for key in keys {
            #expect(MongolianLayout.alphabet.contains(key), "\(key) is not Mongolian Cyrillic")
        }
    }

    @Test func mongolianSpecificLettersArePresent() {
        let keys = Set(MongolianLayout.letterRows.flatMap { $0 })
        #expect(keys.contains("ө"))
        #expect(keys.contains("ү"))
    }

    @Test func alphabetHas35Letters() {
        #expect(MongolianLayout.alphabet.count == 35)
    }

    @Test(arguments: [Layer.letters, .numbers, .symbols])
    func everyLayerHasFourRowsAndBottomRowControls(layer: Layer) {
        let layout = MongolianLayout.layout(for: layer)
        #expect(layout.rows.count == 4)
        let bottom = layout.rows[3]
        #expect(bottom.contains { $0.action == .space })
        #expect(bottom.contains { $0.action == .return })
        #expect(bottom.contains { $0.action == .nextKeyboard })
    }

    @Test func hiddenLettersReachableViaLongPress() {
        #expect(MongolianLayout.alternates["ш"] == ["щ"])
        #expect(MongolianLayout.alternates["ь"] == ["ъ"])
        let keys = MongolianLayout.letters().rows.flatMap { $0 }
        let shKey = keys.first { $0.action == .input("ш") }
        #expect(shKey?.alternates == ["щ"])
    }

    @Test func globeKeyOmittedWhenSystemProvidesOne() {
        let without = MongolianLayout.letters(withGlobe: false)
        #expect(!without.rows[3].contains { $0.action == .nextKeyboard })
        let with = MongolianLayout.letters(withGlobe: true)
        #expect(with.rows[3].contains { $0.action == .nextKeyboard })
    }

    @Test func tugrikSignOnDollarLongPress() {
        let keys = MongolianLayout.numbers().rows.flatMap { $0 }
        let dollar = keys.first { $0.action == .input("$") }
        #expect(dollar?.alternates.first == "₮")
        #expect(MongolianLayout.symbols().inputCharacters.contains("•"))
    }

    @Test func cursorMovesWithSpaceBarDrag() {
        let proxy = BufferTextProxy()
        proxy.insertText("сайн")
        let controller = InputController(proxy: proxy)
        controller.moveCursor(by: -2)
        #expect(proxy.textBeforeCursor == "са")
        controller.handle(.input("й"))
        #expect(proxy.buffer == "саййн")
        controller.moveCursor(by: 10) // clamps to end
        #expect(proxy.textBeforeCursor == "саййн")
    }
}
