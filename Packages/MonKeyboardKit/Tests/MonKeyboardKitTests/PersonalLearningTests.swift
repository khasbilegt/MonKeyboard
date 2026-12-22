import Foundation
import Testing
@testable import MonKeyboardKit

/// On-device learning: what gets recorded while typing, how it is stored,
/// and how it changes suggestions.
@Suite struct PersonalLearningTests {

    // MARK: - Recording finished words

    private func record(_ keys: [Key.Action], initial: String = "") -> [(String, String?)] {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        let c = InputController(proxy: proxy)
        var events: [(String, String?)] = []
        c.onWordFinished = { events.append(($0, $1)) }
        for key in keys { c.handle(key) }
        return events
    }

    private func typing(_ text: String) -> [Key.Action] {
        text.map { ch in
            switch ch {
            case " ": .space
            case "\n": .return
            default: .input(String(ch))
            }
        }
    }

    @Test func eachWordIsRecordedWithTheOneBefore() {
        let events = record(typing("сайн байна уу "))
        #expect(events.map(\.0) == ["Сайн", "байна", "уу"])
        #expect(events.map(\.1) == [nil, "сайн", "байна"])
    }

    @Test func punctuationFinishesAWordAndSentencesStartFresh() {
        let events = record(typing("сайн, байна. тэр "))
        #expect(events.map(\.0) == ["Сайн", "байна", "Тэр"]) // auto-capitalized; learning lowercases
        #expect(events.map(\.1) == [nil, "сайн", nil])
    }

    @Test func returnFinishesTheWordAndStartsFresh() {
        let events = record(typing("сайн байна\nтэр "))
        #expect(events.map(\.0) == ["Сайн", "байна", "Тэр"]) // auto-capitalized; learning lowercases
        #expect(events.map(\.1) == [nil, "сайн", nil])
    }

    @Test func previousWordReadsTheDocumentEitherWay() {
        // Caret still touching the finished word.
        #expect(InputController.previousWord(before: "уу", in: "Сайн байна уу") == "байна")
        // Word already followed by its space.
        #expect(InputController.previousWord(before: "уу", in: "Сайн байна уу ") == "байна")
        #expect(InputController.previousWord(before: "Сайн", in: "Сайн ") == nil)
        #expect(InputController.previousWord(before: "тэр", in: "Сайн. тэр ") == nil)
    }

    // MARK: - Model

    @Test func normalizeKeepsOnlyWords() {
        #expect(PersonalModel.normalize("Сайн") == "сайн")
        #expect(PersonalModel.normalize("Улаан-Баатар") == "улаан-баатар")
        #expect(PersonalModel.normalize("123") == nil)
        #expect(PersonalModel.normalize("сайн1") == nil)
        #expect(PersonalModel.normalize("-сайн") == nil)
        #expect(PersonalModel.normalize("") == nil)
    }

    @Test func successorsNeedTwoSightingsAndRankByCount() {
        let model = PersonalModel()
        model.record("байна", after: "сайн")
        #expect(model.successors(of: "сайн", limit: 3).isEmpty, "once is a coincidence")
        model.record("байна", after: "Сайн")
        for _ in 0..<3 { model.record("уу", after: "сайн") }
        #expect(model.successors(of: "сайн", limit: 3) == ["уу", "байна"])
    }

    @Test func bonusGrowsWithUseAndIsCapped() {
        let model = PersonalModel()
        #expect(model.bonus(for: "сайн", after: nil) == 0)
        model.record("сайн", after: nil)
        let once = model.bonus(for: "сайн", after: nil)
        for _ in 0..<1000 { model.record("сайн", after: "маш") }
        let lots = model.bonus(for: "сайн", after: nil)
        #expect(once > 0 && lots > once)
        #expect(lots <= PersonalModel.unigramBonusCap)
        #expect(model.bonus(for: "сайн", after: "маш") > lots, "after its usual previous word")
        #expect(model.bonus(for: "сайн", after: "маш")
                <= PersonalModel.unigramBonusCap + PersonalModel.bigramBonusCap)
    }

    @Test func forgettingRemovesTheWordEverywhere() {
        let model = PersonalModel()
        for _ in 0..<3 {
            model.record("байна", after: "сайн")
            model.record("сайн", after: "маш")
        }
        model.forget("сайн")
        #expect(model.count(of: "сайн") == 0)
        #expect(model.successors(of: "сайн", limit: 3).isEmpty)
        #expect(model.successors(of: "маш", limit: 3).isEmpty)
        #expect(model.count(of: "байна") == 3)
    }

    // MARK: - Storage

    private func makeStore() throws -> UserStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkb-learn-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try #require(UserStore(directory: dir))
    }

    @Test func storeCountsWordsAndPairs() throws {
        let store = try makeStore()
        store.recordUsage([("сайн", nil), ("байна", "сайн"), ("сайн", nil), ("байна", "сайн")])
        store.recordUsage([("уу", "байна")])
        #expect(store.learnedWords(limit: 10).map(\.word) == ["байна", "сайн", "уу"]
                || store.learnedWords(limit: 10).map(\.word) == ["сайн", "байна", "уу"])
        #expect(Dictionary(uniqueKeysWithValues: store.learnedWords(limit: 10).map { ($0.word, $0.count) })
                == ["сайн": 2, "байна": 2, "уу": 1])
        let pairs = store.learnedBigrams(limit: 10)
        #expect(pairs.first.map { [$0.previous, $0.word] } == ["сайн", "байна"])
        #expect(pairs.first?.count == 2)
        #expect(store.learnedWordCount() == 3)
    }

    @Test func removingAWordErasesWhatWasLearnedAboutIt() throws {
        let store = try makeStore()
        store.recordUsage([("сайн", "маш"), ("байна", "сайн"), ("уу", "байна")])
        store.excludeWord("сайн")
        #expect(!store.learnedWords(limit: 10).map(\.word).contains("сайн"))
        #expect(store.learnedBigrams(limit: 10).map { [$0.previous, $0.word] } == [["байна", "уу"]])
    }

    @Test func clearingForgetsEverything() throws {
        let store = try makeStore()
        store.recordUsage([("сайн", nil), ("байна", "сайн")])
        store.clearLearned()
        #expect(store.learnedWordCount() == 0)
        #expect(store.learnedBigrams(limit: 10).isEmpty)
    }

    // MARK: - Suggestions

    private let lexicon = MemoryLexicon(entries: [
        ("сайн", 50_000), ("сайхан", 40_000), ("байна", 90_000), ("байгаа", 60_000),
        ("уу", 30_000), ("тэр", 70_000), ("байр", 20_000),
    ])

    @Test func ownNextWordsComeFirst() {
        let model = PersonalModel()
        for _ in 0..<3 { model.record("байр", after: "тэр") }
        let engine = CorrectionEngine(lexicon: lexicon, abbreviations: [:], contextModel: nil, personal: model)
        let next = engine.suggestions(forCurrentWord: "", context: ["тэр"]).map(\.text)
        #expect(next.first == "байр")
    }

    @Test func habitReordersCompletions() {
        let model = PersonalModel()
        let plain = CorrectionEngine(lexicon: lexicon, abbreviations: [:], contextModel: nil)
        #expect(plain.suggestions(forCurrentWord: "бай", context: []).dropFirst().first?.text == "байна")
        for _ in 0..<10 { model.record("байгаа", after: nil) }
        let habitual = MemoryLexicon(entries: [("байгаа", 60_000)])
        let learned = CorrectionEngine(lexicon: lexicon, abbreviations: [:], contextModel: nil,
                                       personal: model, habitual: habitual)
        #expect(learned.suggestions(forCurrentWord: "бай", context: []).dropFirst().first?.text == "байгаа")
    }

    // MARK: - What the engines are told

    private func vocabulary(_ model: PersonalModel, taught: Set<String> = [],
                            excluded: Set<String> = []) -> LearnedVocabulary {
        LearnedVocabulary(model: model, dictionary: lexicon, taught: taught, excluded: excluded,
                          abbreviations: ["уих": "УИХ"], promotedLimit: 100, habitualLimit: 100)
    }

    /// Learning is case-blind, so accepting УИХ records уих. Promoting that to
    /// a word would switch the correction off after three uses.
    @Test func acceptingAnAbbreviationNeverSwitchesItOff() {
        let model = PersonalModel()
        for _ in 0..<5 { model.record("УИХ", after: "тэр"); model.record("УИХ-ын", after: nil) }
        #expect(vocabulary(model).promoted.isEmpty)
        #expect(vocabulary(model).habitual.isEmpty)
        #expect(vocabulary(model, taught: ["уих"]).habitual == ["уих"], "taught on purpose")
        let engine = CorrectionEngine(lexicon: lexicon, abbreviations: ["уих": "УИХ"],
                                      contextModel: nil, personal: model)
        #expect(engine.suggestions(forCurrentWord: "", context: ["тэр"]).first?.text == "УИХ")
    }

    /// Twice is not enough to correct other words towards it.
    @Test func anUnknownWordIsNoCorrectionTargetUntilPromoted() {
        let model = PersonalModel()
        for _ in 0..<2 { model.record("сайхм", after: nil); model.record("байна", after: nil) }
        #expect(vocabulary(model).habitual == ["байна"])
        model.record("сайхм", after: nil)
        #expect(vocabulary(model).promoted == ["сайхм"])
        #expect(Set(vocabulary(model).habitual) == ["сайхм", "байна"])
        #expect(vocabulary(model, excluded: ["сайхм"]).promoted.isEmpty)
    }
}
