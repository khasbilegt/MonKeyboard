import Foundation
import Testing
@testable import MonKeyboardKit

/// Which words reach the bar's two slots, and which known words may still be
/// corrected. docs/PREDICTION.md has the measurements behind these rules.
@Suite struct PredictionRankingTests {

    private static let bundled = CorrectionEngine(lexicon: Dictionaries.bundled())

    private func offered(_ typed: String, after context: [String]) -> [String] {
        Self.bundled.suggestions(forCurrentWord: typed, context: context).dropFirst().map(\.text)
    }

    private func written(_ typed: String, after context: [String], by engine: CorrectionEngine = bundled) -> String {
        engine.suggestions(forCurrentWord: typed, context: context).first(where: \.isAutocorrect)?.text ?? typed
    }

    // MARK: - Completions

    /// The word the context points to is offered even when many words with the
    /// same beginning are more common.
    @Test(arguments: [(["би", "чамд"], "ха", "хайртай"), (["төрсөн", "өдрийн"], "м", "мэнд"),
                      (["шинэ", "жилийн"], "м", "мэнд")])
    func contextReachesPastTheMostCommonCompletions(context: [String], typed: String, expected: String) {
        let texts = offered(typed, after: context)
        #expect(texts.contains(expected), "got \(texts)")
    }

    private func engine(_ entries: [(String, Int)], user: [(String, Int)] = [],
                        personal: PersonalModel? = nil, correctsWeaklyKnown: Bool = true,
                        repairsLatin: Bool = false) -> CorrectionEngine {
        CorrectionEngine(lexicon: MemoryLexicon(entries: entries.map { (word: $0.0, frequency: $0.1) }),
                         userLexicon: user.isEmpty ? nil : MemoryLexicon(entries: user.map { (word: $0.0, frequency: $0.1) }),
                         abbreviations: [:], contextModel: nil, personal: personal,
                         correctsWeaklyKnown: correctsWeaklyKnown, repairsLatin: repairsLatin)
    }

    /// сар and сан are one slip from the typed сав; савлагаа goes on from it.
    @Test func aCompletionKeepsASlot() {
        let words = [("сар", 900_000), ("сан", 800_000), ("савлагаа", 20_000)]
        #expect(engine(words).suggestions(forCurrentWord: "сав").map(\.text) == ["сав", "сар", "савлагаа"])
        // The Latin engine was tuned on the two best candidates of any kind.
        #expect(engine(words, repairsLatin: true).suggestions(forCurrentWord: "сав").map(\.text) == ["сав", "сар", "сан"])
    }

    @Test func aLongShotCompletionDoesNotTakeTheSlot() {
        let words = [("сар", 900_000), ("сан", 800_000), ("савлагаа", 40)]
        #expect(engine(words).suggestions(forCurrentWord: "сав").map(\.text) == ["сав", "сар", "сан"])
    }

    // MARK: - Weakly known words

    /// хэлэж reads as a form of a word to the case grammar.
    @Test func aFormOnlyTheGrammarKnowsGivesWayToAFarLikelierWord() {
        #expect(!Dictionaries.bundled().contains("хэлэж"))
        #expect(CaseGrammar.validates("хэлэж", lexicon: Dictionaries.bundled()))
        let list = Self.bundled.suggestions(forCurrentWord: "хэлэж", context: ["гэж"])
        #expect(list.first { $0.isAutocorrect }?.text == "хэлж", "got \(list.map(\.text))")
        #expect(list[0].isQuoted, "the way to keep the word must show")
    }

    @Test(arguments: ["номуудаасаа", "уншсанаараа", "найзуудтайгаа"])
    func aRealRareFormStands(word: String) {
        #expect(written(word, after: ["тэр"]) == word)
    }

    /// No dictionary holds УИХ-ын: the abbreviation vouches for it. First in a
    /// sentence, its capitals prove nothing.
    @Test func anInflectedAbbreviationStands() {
        let engine = CorrectionEngine(lexicon: MemoryLexicon(entries: [(word: "үих-ын", frequency: 5_000_000)]),
                                      abbreviations: ["уих": "УИХ"], contextModel: nil)
        #expect(written("УИХ-ын", after: [], by: engine) == "УИХ-ын")
    }

    private static let slip = [("болж", 2_000_000), ("бож", CorrectionEngine.registryNameFrequency)]

    @Test func aRegistryNameGivesWayToAFarLikelierWord() {
        let engine = engine(Self.slip)
        #expect(written("бож", after: ["ингэж"], by: engine) == "болж")
        // A word seen in text is a word, however rare.
        #expect(written("бож", after: ["ингэж"], by: self.engine([("болж", 2_000_000), ("бож", 31)])) == "бож")
    }

    @Test func aNameStandsWhereItsCapitalOrItsPlaceMayMeanIt() {
        let engine = engine(Self.slip)
        #expect(written("Бож", after: ["ингэж"], by: engine) == "Бож")
        #expect(written("Бож", after: [], by: engine) == "Бож") // auto-shift's capital says nothing
    }

    @Test func aWordTheUserKeepsWritingStands() {
        #expect(written("бож", after: ["ингэж"], by: engine(Self.slip, user: [("бож", 20_000)])) == "бож")
        let twice = PersonalModel(unigrams: [(word: "бож", count: 2)])
        #expect(written("бож", after: ["ингэж"], by: engine(Self.slip, personal: twice)) == "болж")
        let habit = PersonalModel(unigrams: [(word: "бож", count: PersonalModel.promotionCount)])
        #expect(written("бож", after: ["ингэж"], by: engine(Self.slip, personal: habit)) == "бож")
    }

    @Test func nothingTwoSlipsAwayReplacesIt() {
        let name = ("слотууд", CorrectionEngine.registryNameFrequency)
        #expect(written("слотууд", after: ["тэр"], by: engine([name, ("сайтууд", 5_000_000)])) == "слотууд")
        #expect(written("слотууд", after: ["тэр"], by: engine([name, ("слотуд", 5_000_000)])) == "слотуд") // a letter too many
    }

    /// Without Full Access no word can be taught, so none is second-guessed.
    @Test func itStandsWhereItCouldNotBeTaught() {
        #expect(written("бож", after: ["ингэж"], by: engine(Self.slip, correctsWeaklyKnown: false)) == "бож")
    }

    /// Tapping the quoted word keeps it for good, though the dictionary has it.
    @Test func keepingAWeaklyKnownWordTeachesIt() {
        let proxy = BufferTextProxy()
        proxy.insertText("ингэж ")
        let controller = InputController(proxy: proxy, engine: engine(Self.slip))
        var learned: [String] = []
        controller.onLearnWord = { learned.append($0) }
        for letter in ["б", "о", "ж"] { controller.handle(.input(letter)) }
        controller.applySuggestion(controller.suggestions[0])
        #expect(learned == ["бож"])
        #expect(proxy.buffer == "ингэж бож ")
    }

    @Test func backspaceTakesTheCorrectionBack() {
        let proxy = BufferTextProxy()
        proxy.insertText("ингэж ")
        let controller = InputController(proxy: proxy, engine: engine(Self.slip))
        for letter in ["б", "о", "ж"] { controller.handle(.input(letter)) }
        controller.handle(.space)
        #expect(proxy.buffer == "ингэж болж ")
        controller.handle(.backspace)
        controller.handle(.space)
        #expect(proxy.buffer == "ингэж бож ")
    }
}
