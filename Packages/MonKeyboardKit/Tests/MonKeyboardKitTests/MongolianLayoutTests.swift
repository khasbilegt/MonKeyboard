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

    /// The iOS number pad: 1–9 in three rows, then АБВ · 0 · delete.
    @Test func numpadMirrorsTheSystemPad() {
        let rows = MongolianLayout.layout(for: .numpad).rows
        #expect(rows.map(\.count) == [3, 3, 3, 3])
        #expect(rows.prefix(3).flatMap { $0 }.map(\.action)
            == (1...9).map { Key.Action.input(String($0)) })
        #expect(rows[3].map(\.action) == [.switchLayer(.letters), .input("0"), .backspace])
        // Equal widths: the grid is three even columns on every row.
        #expect(Set(rows.flatMap { $0 }.map(\.width)) == [1.0])
        #expect(MongolianLayout.numpadLetters["7"] == "PQRS")
        #expect(MongolianLayout.numpadLetters["1"] == nil)
    }

    /// The field's characters ride above the digits as a strip, four at most,
    /// and the pad under them is unchanged.
    @Test func numpadSymbolStrip() {
        let plain = MongolianLayout.numpad()
        #expect(!plain.hasSymbolStrip)
        let layout = MongolianLayout.numpad(symbols: [".", ",", "+", "-", "%"])
        #expect(layout.hasSymbolStrip)
        #expect(layout.rows.count == 5)
        #expect(layout.rows[0].map(\.action) == [".", ",", "+", "-"].map { .input($0) })
        #expect(Array(layout.rows.dropFirst()) == plain.rows)
    }

    @Test(arguments: FieldKind.allCases)
    func everyFieldKindOffersAtMostFour(kind: FieldKind) {
        #expect(kind.numpadSymbols.count <= 4)
        #expect(Set(kind.numpadSymbols).count == kind.numpadSymbols.count)
    }

    @Test func fieldKindSets() {
        #expect(FieldKind.digits.numpadSymbols.isEmpty)
        #expect(FieldKind.decimal.numpadSymbols == [".", ","])
        #expect(FieldKind.phone.numpadSymbols.contains("+"))
        #expect(FieldKind.text.numpadSymbols == [".", ",", "+", "-"])
    }

    @Test func hiddenLettersReachableViaLongPress() {
        #expect(MongolianLayout.alternates["ш"] == ["ш", "щ"])
        #expect(MongolianLayout.alternates["ь"] == ["ъ", "ь"])
        let keys = MongolianLayout.letters().rows.flatMap { $0 }
        let shKey = keys.first { $0.action == .input("ш") }
        #expect(shKey?.alternates == ["ш", "щ"])
        #expect(keys.first { $0.action == .input("ь") }?.ownAlternateIndex == 1)
    }

    /// A hold that opened a strip without the key's own character would type
    /// something else when the finger lifts in place.
    @Test func everyStripHoldsItsOwnCharacterOnce() {
        for (own, strip) in MongolianLayout.alternates {
            #expect(strip.filter { $0 == own }.count == 1, "\(own)")
            #expect(Set(strip).count == strip.count)
        }
    }

    @Test func globeKeyOmittedWhenSystemProvidesOne() {
        let without = MongolianLayout.letters(withGlobe: false)
        #expect(!without.rows[3].contains { $0.action == .nextKeyboard })
        let with = MongolianLayout.letters(withGlobe: true)
        #expect(with.rows[3].contains { $0.action == .nextKeyboard })
    }

    @Test func dollarSignOnTugrikLongPress() {
        let keys = MongolianLayout.numbers().rows.flatMap { $0 }
        let tugrik = keys.first { $0.action == .input("₮") }
        // One step to the right of ₮, which the hold starts on.
        #expect(tugrik.map { $0.alternates[$0.ownAlternateIndex + 1] } == "$")
        #expect(!keys.contains { $0.action == .input("$") })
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
