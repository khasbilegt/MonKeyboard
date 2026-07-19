import Testing
@testable import MonKeyboardKit

@Suite struct MongolianLayoutTests {

    @Test func letterRowsMatchSystemArrangement() {
        #expect(MongolianLayout.letterRows[0].count == 12)
        #expect(MongolianLayout.letterRows[1].count == 12)
        #expect(MongolianLayout.letterRows[2].count == 10)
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

    @Test func tugrikSignOnNumberLayer() {
        #expect(MongolianLayout.numbers().inputCharacters.contains("₮"))
    }
}
