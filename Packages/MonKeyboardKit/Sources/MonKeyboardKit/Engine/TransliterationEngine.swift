import Foundation

/// English vocabulary with frequencies (OpenSubtitles 2018 word list, top
/// ~29K lowercase a–z words), for telling an English word typed on the
/// Latin layer from a Latin-spelled Mongolian one.
public enum EnglishWords {
    /// Memory-mapped MKD1 (tools/encode_lexicon.py from
    /// tools/lists/english-words.tsv); parsed into a MemoryLexicon it cost
    /// the keyboard 1.6 MB of resident memory.
    public static let bundled: (any Lexicon)? = SharedData.url("english", "dict")
        .flatMap { try? BinaryLexicon(url: $0) }
}

/// Suggestion engine for the Latin layer: the composed word is Latin, the
/// candidates are Cyrillic. Every Cyrillic reading of the Latin string that
/// the dictionary can continue is scored like a correction candidate
/// (ln frequency, or the trigram's conditional probability with context,
/// minus a cost for non-canonical spellings), so vowel harmony and context
/// pick ү/у/ө and э/е where the letters alone cannot. The Cyrillic-side
/// `CorrectionEngine` then adds typo tolerance and harmony twins on top of
/// the best readings.
///
/// Bar convention, same three slots as Cyrillic mode:
///   [0] the Latin as typed — the pill moves HERE when the word reads as
///       English (space keeps it Latin: mixed-language messages)
///   [1] the Cyrillic word space will commit (pill)
///   [2] runner-up
public struct TransliterationEngine: SuggestionEngine {

    private let lexicon: any Lexicon
    private let userLexicon: (any Lexicon)?
    private let english: (any Lexicon)?
    private let map: TransliterationMap
    private let contextModel: ContextModel?
    private let excludedWords: Set<String>
    /// Cyrillic-side engine: empty-word starters, and typo/harmony
    /// corrections of the best readings.
    private let cyrillic: CorrectionEngine

    private let alpha = 2.4
    /// Completion of a reading that is only a prefix: same cap as the
    /// Cyrillic engine's.
    private let completionCostPerLetter = 0.3
    /// Candidates the Cyrillic engine corrected a reading INTO pay this flat
    /// cost (their own edit cost is not visible here): about one edit, so a
    /// repaired word needs a real frequency edge over a clean reading.
    private let correctionSurcharge = 1.2
    /// A reading nothing in the dictionary supports — the table's own
    /// rendering — is offered at this cost, so unknown Mongolian words
    /// (names, slang) still convert instead of staying Latin.
    private let renderCost = 1.0
    /// Mongolian gets the benefit of the doubt: the user picked the
    /// Mongolian keyboard. English must beat the best Mongolian reading by
    /// this many nats to keep the Latin.
    private let mongolianBias = 1.0
    /// What a completion or repair gives up against an English word that
    /// matches the typed letters outright.
    private let partialWordHandicap = 3.0
    /// Ranking edge of a whole-word reading over completions and repairs.
    private let exactReadingBonus = 4.0
    /// Puts the English list's counts on the Mongolian corpus's scale.
    private static let englishScale = log(806_832_999.0 / 300_000_000.0)
    private static let lnCorpusTokens = log(806_832_999.0)

    public init(lexicon: any Lexicon,
                userLexicon: (any Lexicon)? = nil,
                english: (any Lexicon)? = EnglishWords.bundled,
                map: TransliterationMap = .default,
                abbreviations: [String: String] = Abbreviations.bundled,
                contextModel: ContextModel? = ContextModel.bundled,
                excludedWords: Set<String> = [],
                personal: PersonalModel? = nil,
                habitual: (any Lexicon)? = nil) {
        self.lexicon = lexicon
        self.userLexicon = userLexicon
        self.english = english
        self.map = map
        self.contextModel = contextModel
        self.excludedWords = excludedWords
        self.cyrillic = CorrectionEngine(
            lexicon: lexicon, userLexicon: userLexicon, abbreviations: abbreviations,
            contextModel: contextModel, excludedWords: excludedWords,
            personal: personal, habitual: habitual,
            // Its candidates replace one composed Latin word.
            restoresMissedSpaces: false,
            repairsLatin: true
        )
    }

    /// Whether `word` is spelled in Latin letters only.
    static func isLatin(_ word: String) -> Bool {
        !word.isEmpty && word.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x41 && scalar.value <= 0x5A) || (scalar.value >= 0x61 && scalar.value <= 0x7A)
                || scalar == "'" || scalar == "\""
        }
    }

    /// A Latin word is "known" when it should stay Latin: English, or a
    /// word the user kept before. Cyrillic words defer to the dictionary.
    public func contains(_ word: String) -> Bool {
        let lower = word.lowercased()
        guard Self.isLatin(lower) else { return cyrillic.contains(word) }
        if userLexicon?.contains(lower) == true { return true }
        return english?.contains(lower) == true
    }

    public func suggestions(forCurrentWord word: String, context: [String]) -> [Suggestion] {
        guard !word.isEmpty, Self.isLatin(word) else {
            return cyrillic.suggestions(forCurrentWord: word, context: context)
        }
        let typed = word.lowercased()

        struct Scored {
            let word: String
            let score: Double
            /// A whole-word reading (not a completion or correction).
            let exact: Bool
        }
        var seen = Set<String>()
        var scored: [Scored] = []

        func base(_ candidate: String, frequency: Int) -> Double {
            var base = log(Double(max(frequency, 1)))
            if !context.isEmpty, let model = contextModel,
               let logProbability = model.score(word: candidate, context: context) {
                base = logProbability * log(10.0) + Self.lnCorpusTokens
            }
            return base
        }
        func add(_ candidate: String, cost: Double, frequency: Int, exact: Bool) {
            guard !excludedWords.contains(candidate), seen.insert(candidate).inserted else { return }
            scored.append(Scored(word: candidate,
                                 score: base(candidate, frequency: frequency) - alpha * cost,
                                 exact: exact))
        }

        // Readings the dictionary (or the user's words) can continue.
        let readings = map.readings(of: typed) { prefix in
            lexicon.hasWords(withPrefix: prefix) || userLexicon?.hasWords(withPrefix: prefix) == true
        }
        for reading in readings {
            if let frequency = userLexicon?.frequency(of: reading.cyrillic) {
                add(reading.cyrillic, cost: reading.cost, frequency: frequency, exact: true)
            }
            if let frequency = lexicon.frequency(of: reading.cyrillic) {
                add(reading.cyrillic, cost: reading.cost, frequency: frequency, exact: true)
            }
        }
        // Completions of the cleanest readings: the word is probably unfinished.
        for reading in readings.prefix(6) where reading.cost <= 0.5 {
            for completion in lexicon.completions(of: reading.cyrillic, limit: 4) {
                let missing = Double(completion.count - reading.cyrillic.count)
                add(completion,
                    cost: reading.cost + completionCostPerLetter * min(missing, 3),
                    frequency: lexicon.frequency(of: completion) ?? 1, exact: false)
            }
            if let user = userLexicon {
                for completion in user.completions(of: reading.cyrillic, limit: 2) {
                    let missing = Double(completion.count - reading.cyrillic.count)
                    add(completion,
                        cost: reading.cost + completionCostPerLetter * min(missing, 3),
                        frequency: user.frequency(of: completion) ?? 1, exact: false)
                }
            }
        }

        // The table's own rendering: typo-corrected and harmony-fixed by the
        // Cyrillic engine (бaярлала → баярлалаа, багшын → багшийн), and kept
        // as the last-resort reading of an unknown word.
        let rendered = map.render(typed)
        // A dictionary word that reads exactly is what the user meant, the
        // way a known word never autocorrects in Cyrillic mode: no repairs
        // (which are also the slow path — a correction scan of a long
        // unknown word runs to a few hundred ms).
        let anyExact = scored.contains(where: \.exact)
        if typed.count >= 3, !anyExact {
            for candidate in cyrillic.suggestions(forCurrentWord: rendered, context: context)
            where !candidate.isLiteral {
                let frequency = lexicon.frequency(of: candidate.text.lowercased())
                    ?? userLexicon?.frequency(of: candidate.text.lowercased()) ?? 500
                add(candidate.text.lowercased(), cost: correctionSurcharge,
                    frequency: frequency, exact: false)
            }
        }
        // A single Cyrillic letter is always a valid thing to type (л, ч, the
        // particles the dictionary's two-letter minimum leaves out), so it
        // reads as a whole word and converts.
        let singleLetter = rendered.count == 1
        let renderedKnown = singleLetter || lexicon.contains(rendered)
            || userLexicon?.contains(rendered) == true
            || CaseGrammar.validates(rendered, lexicon: lexicon)
        add(rendered, cost: renderedKnown ? 0.1 : renderCost,
            // A lone letter outranks completions of itself (ч over чухал):
            // the user typed one letter and stopped.
            frequency: singleLetter ? 2_000_000
                : renderedKnown ? (lexicon.frequency(of: rendered) ?? 500) : 1,
            exact: renderedKnown)

        // Whole-word readings lead: the user typed a word, and a dictionary
        // word that reads exactly so is what they meant — the way a known
        // word in Cyrillic mode is never autocorrected into its completions.
        // A bonus rather than a hard tier, so a junk tail entry that happens
        // to read exactly (ёу) still loses to an overwhelming completion (юу).
        scored.sort { a, b in
            (a.score + (a.exact ? exactReadingBonus : 0))
                > (b.score + (b.exact ? exactReadingBonus : 0))
        }

        // English or Mongolian? Compare the word's English frequency with
        // the best Mongolian reading — a whole word on equal terms, a mere
        // completion or repair only if it is overwhelming. A word the user
        // kept in Latin before always stays Latin.
        let bestMongolian = scored.first
        let keptBefore = userLexicon?.contains(typed) == true
        let englishScore: Double? = english?.frequency(of: typed).map {
            log(Double($0)) + Self.englishScale
        }
        let keepLatin: Bool = {
            if keptBefore { return true }
            guard let englishScore else { return false }
            guard let bestMongolian else { return true }
            let handicap = bestMongolian.exact ? 0 : partialWordHandicap
            return englishScore > bestMongolian.score - handicap + mongolianBias
        }()

        let visible = Array(scored.prefix(2))
        // Arm the best candidate: a whole-word reading at any length, else
        // only once the word is long enough to be more than a stub.
        let armable = !keepLatin && !visible.isEmpty
            && (visible[0].exact || typed.count >= 3)

        var result: [Suggestion] = [
            Suggestion(text: word, isAutocorrect: keepLatin, isLiteral: true,
                       isQuoted: !keepLatin),
        ]
        for (index, entry) in visible.enumerated() {
            result.append(Suggestion(
                text: matchCase(of: word, to: entry.word),
                isAutocorrect: armable && index == 0
            ))
        }
        return result
    }

    private func matchCase(of typed: String, to candidate: String) -> String {
        guard let first = typed.first, first.isUppercase else { return candidate }
        if typed.count > 1, typed == typed.uppercased() {
            return candidate.uppercased()
        }
        return candidate.prefix(1).uppercased() + candidate.dropFirst()
    }
}
