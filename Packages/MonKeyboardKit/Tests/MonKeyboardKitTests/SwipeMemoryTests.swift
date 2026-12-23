import CoreGraphics
import Foundation
import SQLite3
import Testing
@testable import MonKeyboardKit

@Suite struct SwipeMemoryTests {

    /// Straight lines through `word`'s keys on a keyboard of the given size,
    /// moved off them by `shift` key widths.
    private func stroke(_ word: String, unit: CGFloat = 32, row: CGFloat = 54, shift: CGFloat = 0) -> GestureStroke {
        var centers: [Character: CGPoint] = [:]
        for (r, keys) in MongolianLayout.letterRows.enumerated() {
            for (i, key) in keys.enumerated() {
                guard let letter = key.first else { continue }
                centers[letter] = CGPoint(x: (CGFloat(i) + (r == 2 ? 2 : 0.5)) * unit, y: (CGFloat(r) + 0.5) * row)
            }
        }
        return GestureStroke(
            points: word.compactMap { centers[$0] }.map { CGPoint(x: $0.x + shift * unit, y: $0.y) },
            keyCenters: centers, keyWidth: unit, keyHeight: row
        )
    }

    private let decoded = [
        GestureCandidate(word: "төгс", score: -1), GestureCandidate(word: "төгөс", score: -2.5),
        GestureCandidate(word: "төс", score: -4), GestureCandidate(word: "төөс", score: -6),
    ]

    @Test func aWordTaughtOnceIsOffered() {
        var memory = SwipeMemory()
        #expect(memory.adjusting(decoded, for: stroke("төгсбл")) == decoded)
        memory.learn(stroke("төгсбл"), as: "Төгсбилэг")
        let words = memory.adjusting(decoded, for: stroke("төгсбл", shift: 0.2)).map(\.word)
        #expect(words.prefix(3).contains("төгсбилэг"), "\(words)")
        #expect(words.contains("төгс"))
    }

    @Test func aRepeatedCorrectionGoesFirstAndStaysOneLesson() {
        var memory = SwipeMemory()
        for shift in [0, 0.1, -0.1] as [CGFloat] {
            memory.learn(stroke("төгсбл", shift: shift), as: "төгсбилэг")
        }
        #expect(memory.lessons.count == 1)
        #expect(memory.lessons.first?.count == 3)
        #expect(memory.adjusting(decoded, for: stroke("төгсбл")).first?.word == "төгсбилэг")
    }

    @Test func otherShapesAreLeftAlone() {
        var memory = SwipeMemory()
        for _ in 0..<3 { memory.learn(stroke("төгсбл"), as: "төгсбилэг") }
        #expect(memory.adjusting(decoded, for: stroke("байна")) == decoded)
    }

    @Test func takingALessonBackWeakensThenDeletesIt() {
        var memory = SwipeMemory()
        memory.learn(stroke("төгс"), as: "төөс")
        memory.learn(stroke("төгс"), as: "төөс")
        let id = memory.lessons[0].id
        guard case .saved(let weaker) = memory.unlearn(stroke("төгс"), as: "төөс") else {
            Issue.record("expected a weaker lesson"); return
        }
        #expect(weaker.count == 1)
        #expect(memory.unlearn(stroke("төгс"), as: "төөс") == .deleted(id))
        #expect(memory.lessons.isEmpty)
        #expect(memory.unlearn(stroke("төгс"), as: "төөс") == nil)
    }

    /// Landscape, another phone: the same drawing over other key sizes.
    @Test func aLessonSurvivesAnotherKeyboardSize() {
        var memory = SwipeMemory()
        memory.learn(stroke("төгсбл"), as: "төгсбилэг")
        let words = memory.adjusting(decoded, for: stroke("төгсбл", unit: 60, row: 40)).map(\.word)
        #expect(words.prefix(3).contains("төгсбилэг"))
    }

    @Test func theStoreKeepsLessonsUntilTheWordOrTheLearningGoes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mkb-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var store = try #require(UserStore(directory: directory))
        var memory = SwipeMemory()
        func teach(_ word: String) {
            if let change = memory.learn(stroke(word), as: word) { store.record(change) }
        }
        for word in ["төгсбилэг", "ганбилэг"] { teach(word) }
        teach("төгсбилэг")

        store = try #require(UserStore(directory: directory))
        let kept = Dictionary(uniqueKeysWithValues: store.swipeLessons().map { ($0.word, $0) })
        #expect(kept["төгсбилэг"] == memory.lessons.first { $0.word == "төгсбилэг" })
        #expect(kept["төгсбилэг"]?.count == 2)
        #expect(kept.count == 2)
        #expect(store.swipeLessons(limit: 1).map(\.word) == ["төгсбилэг"], "latest used first")

        store.excludeWord("төгсбилэг")
        #expect(store.swipeLessons().map(\.word) == ["ганбилэг"])
        store.record(.deleted(try #require(store.swipeLessons().first).id))
        #expect(store.swipeLessons().isEmpty)
        teach("байна")
        store.clearLearned()
        #expect(store.swipeLessons().isEmpty)
    }
}

/// The whole round: swipe, correct, swipe again.
@Suite struct SwipeTypingTests {

    private let words = ["төгс": 90_000, "төгөс": 200, "төс": 300, "байна": 900_000]

    private func make() -> (SwipeTyping, InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText("сайн ")
        let input = InputController(proxy: proxy, engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed()))
        let entries = words.map { (word: $0.key, frequency: $0.value) }
        let swipes = SwipeTyping(input: input, model: nil) { personal, excluded in
            GestureDecoder(base: SwipeVocabulary(entries: entries), personal: personal, excluding: excluded)
        }
        input.onGestureReplaced = { swipes.correct(to: $0) }
        input.onGestureCorrected = { swipes.correct(to: $1) }
        return (swipes, input, proxy)
    }

    private func stroke(_ keys: String) -> GestureStroke {
        var centers: [Character: CGPoint] = [:]
        for (r, row) in MongolianLayout.letterRows.enumerated() {
            for (i, key) in row.enumerated() {
                centers[Character(key)] = CGPoint(x: (CGFloat(i) + (r == 2 ? 2 : 0.5)) * 32, y: (CGFloat(r) + 0.5) * 54)
            }
        }
        return GestureStroke(points: keys.compactMap { centers[$0] }, keyCenters: centers, keyWidth: 32, keyHeight: 54)
    }

    @Test func aCorrectedSwipeIsReadTheUsersWayFromThenOn() throws {
        let (swipes, input, proxy) = make()
        var stored: [SwipeMemory.Change] = []
        swipes.onLesson = { stored.append($0) }

        #expect(swipes.commit(stroke("төгс"))?.committed == "төгс")
        input.beginCorrectingGesture()
        for letter in "төгөлдөр" { input.handle(.input(String(letter))) }
        input.handle(.space)
        #expect(proxy.buffer == "сайн төгөлдөр ")
        #expect(stored.count == 1)

        // Offered the next time...
        let second = try #require(swipes.commit(stroke("төгс")))
        #expect(second.candidates.prefix(3).map(\.word).contains("төгөлдөр"))
        // ...and picking it from the bar makes it the first reading.
        if second.committed != "төгөлдөр" { input.applySuggestion(Suggestion(text: "төгөлдөр")) }
        #expect(swipes.commit(stroke("төгс"))?.committed == "төгөлдөр")
    }

    @Test func aRemovedWordIsNoLongerRead() {
        let (swipes, _, _) = make()
        #expect(swipes.commit(stroke("төгс"))?.committed == "төгс")
        swipes.setVocabulary(personal: [:], excluding: ["төгс"])
        swipes.forget("төгс")
        #expect(swipes.commit(stroke("төгс"))?.candidates.contains { $0.word == "төгс" } != true)
    }
}
