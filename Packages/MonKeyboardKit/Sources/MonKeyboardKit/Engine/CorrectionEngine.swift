import Foundation

/// The real suggestion engine: prefix completion + weighted-edit-distance
/// correction over a `Lexicon`, ranked by `log(freq) − α·editCost`.
///
/// Suggestion bar convention (matching iOS):
///   [0] the literal typed string ("keep what I typed")
///   [1] the best candidate — flagged `isAutocorrect` when it should replace
///       the typed word on space
///   [2] runner-up candidate
public struct CorrectionEngine: SuggestionEngine {

    private let lexicon: any Lexicon
    /// Personal words (small, in-memory). They are always "known" — never
    /// autocorrected away — and rank high in completions and corrections.
    private let userLexicon: (any Lexicon)?
    /// lowercase key → canonical uppercase form (УИХ, БОАЖЯ). Typing the key
    /// in any other case autocorrects to the canonical form; typing the
    /// canonical form counts as known.
    private let abbreviations: [String: String]
    /// Words the user banished from the suggestion bar (dictionary typos).
    /// They are filtered out of every candidate channel and stop counting as
    /// known words, so typing one autocorrects instead of standing as-is.
    private let excludedWords: Set<String>
    /// Cost weight: how many powers of e of frequency one edit is worth.
    private let alpha = 2.4
    /// Corrections above this cost aren't shown at all — and therefore never
    /// autocorrect: an unknown word with no candidate this close stays as
    /// typed. Within the display range the policy is owner-decided (2026-07):
    /// any word the dictionary doesn't know autocorrects on space to the
    /// best visible candidate. The escape hatches carry the false positives:
    /// tapping the quoted literal keeps (and learns) the word, and backspace
    /// reverts the replacement.
    private let suggestMaxCost = 2.2

    /// Whether two words run together (сайнбайна) are offered apart.
    private let restoresMissedSpaces: Bool
    /// What a dropped space costs, in the ranking's unit (nats). About one in
    /// fifteen spaces misses the bar when typing by habit, and ln 15 is 2.7;
    /// 2 fixes a little more, and `swipe-bench split` shows no more wrong
    /// splits for it.
    private static let missedSpaceCost = 2.0

    /// Completions looked up per keystroke. The lookup knows only how common a
    /// word is; the context picks from what it returns, so a short list hides
    /// the very word the context points to.
    private static let completionPool = 100
    /// How far (nats) the best completion may score below the runner-up and
    /// still take its slot. Beyond this it is a word nobody was writing
    /// (боже for бож), and the correction is worth more.
    private static let completionSlotMargin = 4.0
    /// How much likelier (nats) another word must be before it replaces a
    /// weakly known one (`isWeaklyKnown`) on space. `swipe-bench predict`
    /// measures both sides; docs/PREDICTION.md has the numbers.
    private static let weaklyKnownMargin = 4.0
    /// The count tools/build_dictionary.py gives names and places that come
    /// from the state registries, not from text.
    static let registryNameFrequency = 30

    /// The word is a rendering of Latin letters, for `TransliterationEngine`:
    /// its weights were set on the six most common completions and the two
    /// best candidates of any kind, so it keeps getting those.
    private let repairsLatin: Bool

    /// Whether a weakly known word may be corrected. Off where the user has no
    /// way to teach the keyboard one: it would be changed every single time.
    private let correctsWeaklyKnown: Bool

    /// Context-ranking trigram; nil runs pure unigram ranking (tests, and
    /// graceful degradation if the resource is missing).
    private let contextModel: ContextModel?
    /// ln of the training corpus token count: converts the LM's conditional
    /// probability onto the same scale as ln(frequency), so LM-scored and
    /// unigram-scored candidates stay comparable in one ranked list.
    private static let lnCorpusTokens = log(806_832_999.0)

    /// What this person's own typing taught (see PersonalModel): a ranking
    /// bonus and their own next words. Nil when learning is off.
    private let personal: PersonalModel?
    /// The words they use most, searched like personal words — unpruned —
    /// so a habitual word is always considered, even where the corpus scan
    /// would have stopped before reaching it.
    private let habitual: (any Lexicon)?

    public init(lexicon: any Lexicon,
                userLexicon: (any Lexicon)? = nil,
                abbreviations: [String: String] = Abbreviations.bundled,
                contextModel: ContextModel? = ContextModel.bundled,
                excludedWords: Set<String> = [],
                personal: PersonalModel? = nil,
                habitual: (any Lexicon)? = nil,
                restoresMissedSpaces: Bool = true,
                correctsWeaklyKnown: Bool = true,
                repairsLatin: Bool = false) {
        self.lexicon = lexicon
        self.userLexicon = userLexicon
        self.abbreviations = abbreviations
        self.contextModel = contextModel
        self.excludedWords = excludedWords
        self.personal = personal
        self.habitual = habitual
        self.restoresMissedSpaces = restoresMissedSpaces
        self.correctsWeaklyKnown = correctsWeaklyKnown && !repairsLatin
        self.repairsLatin = repairsLatin
    }

    public func contains(_ word: String) -> Bool {
        guard !excludedWords.contains(word.lowercased()) else { return false }
        return lexicon.contains(word) || userLexicon?.contains(word) == true
    }

    /// Removed from the bar by the user. Removals are stored in lowercase, and
    /// removing an abbreviation removes its inflections (УИХ, so УИХ-ын too).
    private func isExcluded(_ candidate: String) -> Bool {
        guard !excludedWords.isEmpty else { return false }
        let word = candidate.lowercased()
        if excludedWords.contains(word) { return true }
        guard let dash = word.firstIndex(of: "-") else { return false }
        let stem = String(word[..<dash])
        return abbreviations[stem] != nil && excludedWords.contains(stem)
    }

    /// A word that is known, but on thin evidence: only the case grammar vouches
    /// for it, or it is a registry name nobody was seen to write. One slip in
    /// twelve makes such a word (болж → бож), while real text hardly ever
    /// needs one, so it stands only until a far likelier word is close by.
    /// Never one the user taught or keeps writing, nor one they capitalized in
    /// mid-sentence: that is a name. The capital that starts a sentence says
    /// nothing either way, so a registry name stands there.
    private func isWeaklyKnown(_ word: String, context: [String]) -> Bool {
        let typed = word.lowercased()
        guard correctsWeaklyKnown, typed.count >= 3,
              context.isEmpty || word.first?.isUppercase != true,
              userLexicon?.contains(typed) != true,
              (personal?.count(of: typed) ?? 0) < PersonalModel.promotionCount else { return false }
        guard let frequency = lexicon.frequency(of: typed) else { return true }
        return frequency == Self.registryNameFrequency && !context.isEmpty
    }

    /// Natural sentence starters, ranked by corpus frequency at query time.
    /// The system bar is never empty; until the v1.1 bigram model lands,
    /// empty input gets these instead of next-word predictions.
    private static let starterCandidates = [
        "би", "та", "энэ", "тэр", "бид", "өнөөдөө", "өнөөдөр", "сайн",
        "манай", "одоо", "юу", "маргааш",
    ]

    public func suggestions(forCurrentWord word: String, context: [String]) -> [Suggestion] {
        guard !word.isEmpty else {
            // Next-word prediction: the previous word's precomputed bigram
            // successors (owner-requested after seeing the context model —
            // "after Сайн there's no байна"). Unknown/rare previous words
            // fall back to the static sentence starters.
            // Their own habits first, then the corpus's.
            if let previous = context.last {
                var next = personal?.successors(of: previous, limit: 3) ?? []
                for word in NextWords.bundled?.successors(of: previous) ?? []
                where next.count < 3 && !next.contains(word) {
                    next.append(word)
                }
                next.removeAll { excludedWords.contains($0) }
                if !next.isEmpty {
                    // Learned in lowercase; an abbreviation comes back as one.
                    return next.prefix(3).map {
                        Suggestion(text: contains($0) ? $0 : abbreviations[$0] ?? $0)
                    }
                }
            }
            return Self.starterCandidates
                .filter { !excludedWords.contains($0) }
                .compactMap { starter in
                    lexicon.frequency(of: starter).map { (starter, $0) }
                }
                .sorted { $0.1 > $1.1 }
                .prefix(3)
                .map { Suggestion(text: $0.0) }
        }
        let typed = word.lowercased()
        // Exact key → canonical form; a hyphenated inflection of a key
        // (уих-ын) canonicalizes its stem (УИХ-ын).
        let canonicalAbbreviation: String? = abbreviations[typed] ?? {
            guard let dash = typed.firstIndex(of: "-"),
                  let stem = abbreviations[String(typed[..<dash])] else { return nil }
            return stem + typed[dash...]
        }()
        // Harmony twins of the typed word that ARE dictionary words
        // (багшын → багшийн). Computed up front: a twin's existence also
        // vetoes case-grammar validation below — wrong-harmony typos always
        // have their correct twin in the dictionary (the harmony shadow
        // pass guarantees it), while genuine rare inflections never do.
        //
        // `skippedTail`: a longer tail matched first but left no word as its
        // stem. A twin found past one is worth offering, but is weaker
        // evidence than the grammar (клубуудаа is a sound form of клубууд,
        // whatever the corpus says of клубуудээ).
        let (harmonyTwins, skippedTail): ([(word: String, frequency: Int)], Bool) = {
            guard typed.count >= 4 else { return ([], false) }
            var skipped = false
            // Longest tail first, but a tail whose stem isn't a word says
            // nothing about the shorter ones: иргэны ends in ны (иргэ is no
            // word) and in ы (иргэн is, and иргэний is the word meant).
            for length in stride(
                from: min(HarmonyChains.maxChainLength, typed.count - 2),
                through: 1, by: -1
            ) {
                let tail = String(typed.suffix(length))
                guard let siblings = HarmonyChains.bundled[tail] else { continue }
                let stem = String(typed.dropLast(length))
                guard lexicon.contains(stem) else {
                    skipped = true
                    continue
                }
                let twins = siblings.compactMap { sibling in
                    let twin = stem + sibling
                    return lexicon.frequency(of: twin).map { (word: twin, frequency: $0) }
                }
                if !twins.isEmpty { return (twins, skipped) }
            }
            return ([], skipped)
        }()

        // Typing the canonical form itself (БОАЖЯ) is "known"; any other
        // casing of the key is a correction target. Case-grammar forms
        // (dict stem + valid case suffix) count as known too — the 690k
        // dictionary can't enumerate every inflection, and a valid form
        // must never be autocorrected away.
        //
        // A word the user removed is never known, whichever path would vouch
        // for it: case grammar reads dictionary typos like баына as a valid
        // inflection (ба + -ына), and let that override the removal, so the
        // word stood unquoted, un-corrected and "removable" forever.
        let wordIsKnown = !excludedWords.contains(typed) && (
            contains(typed) || word == canonicalAbbreviation
                || ((harmonyTwins.isEmpty || skippedTail) && CaseGrammar.validates(typed, lexicon: lexicon))
        )

        struct Scored {
            let word: String
            let score: Double
            var cost = 0.0
            var restoresMissedSpace = false
            /// One letter wrong, swapped, left out or too many (or two of the
            /// ө/о kind) away from the `typed` letters.
            func isOneSlip(from typed: String) -> Bool {
                cost <= 1 || word.count == typed.count - 1 && cost <= EditDistance.extraLetterCost
            }
        }
        var seen = Set<String>()
        var scored: [Scored] = []
        /// The two visible slots' scores: a candidate must beat the second.
        var best = -Double.infinity, secondBest = -Double.infinity
        let scorer = EditDistance.Scorer(typed, cap: suggestMaxCost)

        // With preceding words available, a candidate's base weight is its
        // conditional probability from the trigram instead of raw frequency
        // (ln N brings both onto one scale). Candidates outside the LM
        // vocabulary — uppercase abbreviations, user words, rare tail —
        // keep the unigram base, so the two coexist in one ranking. The
        // correction-scan pruning bound below stays frequency-based, which
        // is slightly unsound for LM-boosted tail candidates; high-traffic
        // words enter the scan early (buckets are frequency-sorted), so in
        // practice this only trims candidates that would rank low anyway.
        func weight(of candidate: String, frequency: Int) -> Double {
            var base = log(Double(max(frequency, 1)))
            if !context.isEmpty, let model = contextModel,
               let logProbability = model.score(word: candidate, context: context) {
                base = logProbability * log(10.0) + Self.lnCorpusTokens
            }
            return base + (personal?.bonus(for: candidate, after: context.last) ?? 0)
        }
        func add(_ candidate: String, cost: Double, frequency: Int) {
            guard candidate != typed, !isExcluded(candidate),
                  seen.insert(candidate).inserted else { return }
            let score = weight(of: candidate, frequency: frequency) - alpha * cost
            scored.append(Scored(word: candidate, score: score, cost: cost))
            if score > best {
                (best, secondBest) = (score, best)
            } else if score > secondBest {
                secondBest = score
            }
        }

        // Completions are cheap and their cost is capped: a prefix is likely
        // just an unfinished word, however long the remainder (iOS behaves
        // the same — long words complete readily from short prefixes).
        for completion in lexicon.completions(of: typed, limit: repairsLatin ? 6 : Self.completionPool) {
            let missing = Double(completion.count - typed.count)
            add(completion,
                cost: 0.3 * min(missing, 3),
                frequency: lexicon.frequency(of: completion) ?? 1)
        }
        // Frequency for a candidate from wherever it is known.
        func knownFrequency(_ word: String) -> Int {
            lexicon.frequency(of: word) ?? userLexicon?.frequency(of: word)
                ?? habitual?.frequency(of: word) ?? 1
        }
        if let habitual {
            for completion in habitual.completions(of: typed, limit: 3) {
                let missing = Double(completion.count - typed.count)
                add(completion, cost: 0.3 * min(missing, 3), frequency: knownFrequency(completion))
            }
        }
        if let user = userLexicon {
            for completion in user.completions(of: typed, limit: 3) {
                let missing = Double(completion.count - typed.count)
                add(completion,
                    cost: 0.3 * min(missing, 3),
                    frequency: user.frequency(of: completion) ?? 1)
            }
        }

        // Abbreviations: the exact key is a certain, zero-cost fix (боажя →
        // БОАЖЯ); prefixes complete to the canonical form; nearby typos
        // correct into it like any dictionary word. The synthetic frequency
        // keeps exact matches on top without letting prefix/typo candidates
        // outrank real vocabulary.
        if let canonical = canonicalAbbreviation, word != canonical {
            // Dominant frequency: the exact key must outrank corpus
            // completions of itself (УИХ over уих-тэй style neighbors).
            add(canonical, cost: 0, frequency: 2_000_000)
        } else if !abbreviations.isEmpty {
            for (key, canonical) in abbreviations where key != typed {
                if key.hasPrefix(typed) {
                    let missing = Double(key.count - typed.count)
                    add(canonical, cost: 0.3 * min(missing, 3), frequency: 500)
                } else if typed.count >= 3, abs(key.count - typed.count) <= 2 {
                    let cost = Array(key.utf16).withUnsafeBufferPointer { scorer.cost(of: $0) }
                    if cost <= suggestMaxCost {
                        add(canonical, cost: cost, frequency: 500)
                    }
                }
            }
        }

        // Harmony twins correct at confusion-level cost — raw edit distance
        // rates ы↔ий as ~2 edits and would lose to closer-but-wrong words.
        if !wordIsKnown {
            for twin in harmonyTwins {
                add(twin.word, cost: 0.3, frequency: twin.frequency)
            }
            // ъ has no key of its own (it sits under a long press on ь), so
            // гарья is how people type гаръя: the same keys, not a slip. Below
            // cost 0 because the hard-sign verb forms are rare words that
            // would lose to any common neighbor on frequency.
            let hardSign = ["я", "ё", "е"].reduce(typed) {
                $0.replacingOccurrences(of: "ь" + $1, with: "ъ" + $1)
            }
            if hardSign != typed, let frequency = lexicon.frequency(of: hardSign) {
                add(hardSign, cost: -2, frequency: frequency)
            }
        }

        // Corrections (skip for 1-2 letter words — too ambiguous, like iOS).
        // Candidates arrive frequency-sorted per bucket: once a candidate's
        // best possible score (cost floor 0.3) can't reach the visible slots,
        // the rest of its bucket can't either.
        if typed.count >= 3 {
            // Habitual words, then user words: small pools, no pruning.
            habitual?.enumerateCorrections(for: typed, scorer: scorer, cap: suggestMaxCost,
                                           isWorthScoring: { _ in true }) { candidate, cost, _ in
                add(candidate, cost: cost, frequency: knownFrequency(candidate))
            }
            userLexicon?.enumerateCorrections(for: typed, scorer: scorer, cap: suggestMaxCost,
                                              isWorthScoring: { _ in true }) { candidate, cost, frequency in
                add(candidate, cost: cost, frequency: frequency)
            }
            lexicon.enumerateCorrections(
                for: typed, scorer: scorer, cap: suggestMaxCost,
                isWorthScoring: { log(Double(max($0, 1))) - alpha * 0.3 >= secondBest }
            ) { candidate, cost, frequency in
                add(candidate, cost: cost, frequency: frequency)
            }
        }

        // A missed space: the typed word is two words run together. iOS gives
        // the strip under a third-party keyboard's space bar to itself, so a
        // low tap there is lost without a trace, and only the text can tell.
        // The pair is scored like any candidate, by how likely the two words
        // are to follow the context, one after the other.
        if restoresMissedSpaces, !wordIsKnown, let model = contextModel {
            for (left, right) in Self.splits(of: typed) {
                // A bare ending (-ын, -тай) got into the dictionary as a word;
                // уругвайтай is one word, not two.
                guard !Self.isBareEnding(right), contains(left), contains(right),
                      !isExcluded(left), !isExcluded(right),
                      let first = model.score(word: left, context: context),
                      let second = model.score(word: right, context: context.suffix(1) + [left])
                else { continue }
                scored.append(Scored(
                    word: left + " " + right,
                    score: (first + second) * log(10.0) + Self.lnCorpusTokens - Self.missedSpaceCost,
                    restoresMissedSpace: true
                ))
            }
        }

        scored.sort { $0.score > $1.score }
        var visible = Array(scored.prefix(2))
        func completes(_ entry: Scored) -> Bool {
            entry.word.hasPrefix(typed) && !entry.restoresMissedSpace
        }
        // Mid-word, most of what is typed is close to some common word, and
        // two of those would push out the word being written. The runner-up
        // gives its slot to the best completion, unless that one is a long shot.
        if !repairsLatin, visible.count == 2, !visible.contains(where: completes),
           let completion = scored.first(where: completes),
           completion.score > visible[1].score - Self.completionSlotMargin {
            visible[1] = completion
        }
        // Completions don't count: they go on from the word, they don't
        // replace it. Nor does anything two slips away: a word that reads as a
        // form was hardly mistyped twice (слотууд is not сайтууд).
        var givesWay = false
        if wordIsKnown, word != canonicalAbbreviation, isWeaklyKnown(word, context: context),
           let likelier = scored.first(where: { !completes($0) && $0.isOneSlip(from: typed) }),
           likelier.score > Self.weaklyKnownMargin
               + weight(of: typed, frequency: Self.registryNameFrequency) {
            givesWay = true
            visible = [likelier] + visible.filter { $0.word != likelier.word }.prefix(1)
        }

        // The bold (autocorrect) candidate: an unknown word always arms the
        // best-scored visible candidate (see suggestMaxCost — display range
        // is the only distance bound), a weakly known one the word it gives
        // way to. 1-2 letter inputs stay exempt: too ambiguous to force —
        // except an exact abbreviation key (уб → УБ), which is unambiguous at
        // any length.
        let armable = givesWay
            || !wordIsKnown && (typed.count >= 3 || canonicalAbbreviation != nil)
        let autoWord: String? = armable ? visible.first?.word : nil

        var result: [Suggestion] = [
            Suggestion(text: word, isAutocorrect: false, isLiteral: true, isQuoted: !wordIsKnown || givesWay),
        ]
        for entry in visible {
            result.append(Suggestion(
                text: matchCase(of: word, to: entry.word),
                isAutocorrect: entry.word == autoWord,
                restoresMissedSpace: entry.restoresMissedSpace
            ))
        }
        return result
    }

    /// Every way to read `typed` as two words of two letters or more.
    private static func splits(of typed: String) -> [(String, String)] {
        let letters = Array(typed)
        guard letters.count >= 4, letters.allSatisfy(\.isLetter) else { return [] }
        return (2...(letters.count - 2)).map { (String(letters[..<$0]), String(letters[$0...])) }
    }

    /// Endings the corpus wrote apart from their word, less the few that are
    /// words in their own right (эх "mother", сан "fund", ой "forest").
    private static func isBareEnding(_ word: String) -> Bool {
        HarmonyChains.bundled[word] != nil && !endingsThatAreWords.contains(word)
    }

    private static let endingsThatAreWords: Set<String> = ["дэх", "дээ", "сан", "эх", "ой"]

    /// Restore the typed capitalization onto a lowercase candidate.
    private func matchCase(of typed: String, to candidate: String) -> String {
        guard let first = typed.first, first.isUppercase else { return candidate }
        if typed.count > 1, typed == typed.uppercased() {
            return candidate.uppercased()
        }
        return candidate.prefix(1).uppercased() + candidate.dropFirst()
    }
}
