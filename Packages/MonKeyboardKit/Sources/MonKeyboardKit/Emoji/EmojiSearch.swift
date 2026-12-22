import Foundation

/// Offline emoji search over Unicode CLDR keywords, Mongolian and English
/// (`emoji-keywords.tsv`, built by `tools/emoji/gen-emoji-keywords.py`).
///
/// A query may be a word ("гал", "fire") or a description ("маргааш төрсөн
/// өдөр чинь"): each word is matched against every keyword word of every
/// emoji and the best match per query word is summed, so an emoji that
/// answers more of the description ranks higher. Mongolian inflects by
/// suffix, so words sharing a long enough stem match too (инээж ~ инээх).
/// Latin input is read as Cyrillic as well (`gal` → гал).
public final class EmojiSearch: @unchecked Sendable {

    struct Entry {
        let emoji: String
        /// Catalog position: the tie-breaker, so common faces lead.
        let rank: Int
        /// Keyword words, lower-cased, with their weight: the user's own
        /// keywords (Settings) beat the CLDR short name, which beats a loose
        /// CLDR keyword.
        let words: [(word: String, weight: Double)]
        /// Whole keyword phrases, for an exact multi-word hit.
        let phrases: Set<String>
    }

    let entries: [Entry]
    /// Every prefix of every Mongolian keyword word: prunes Latin readings
    /// to ones that can still become a keyword.
    private let cyrillicPrefixes: Set<String>
    private let latin: TransliterationMap
    static let nameWeight = 1.15
    static let userWeight = 1.4

    /// The CLDR Mongolian keywords per emoji, short name first: the
    /// defaults the settings screen shows and edits.
    private let mongolianDefaults: [String: [String]]

    /// `user`: the user's own keywords (Settings). They count as much as the
    /// emoji's CLDR name: someone who typed «баярлалаа» for 🙏 means it.
    public init(
        tsv: String, order: [String], latin: TransliterationMap = .default,
        user: EmojiUserKeywords = EmojiUserKeywords()
    ) {
        let rankOf = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var entries: [Entry] = []
        var prefixes = Set<String>()
        var defaults: [String: [String]] = [:]
        for line in tsv.split(separator: "\n") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 3, let rank = rankOf[fields[0]] else { continue }
            let emoji = fields[0]
            let cldrMongolian = fields[1].split(separator: "|").map(String.init)
            defaults[emoji] = cldrMongolian
            var words: [(String, Double)] = []
            var phrases = Set<String>()
            func add(_ phrase: String, weight: Double, cyrillic: Bool) {
                phrases.insert(phrase)
                for word in Self.words(of: phrase) {
                    words.append((word, weight))
                    if cyrillic {
                        for end in word.indices.dropFirst() { prefixes.insert(String(word[..<end])) }
                        prefixes.insert(word)
                    }
                }
            }
            // Mongolian: the user's list when they edited it (defaults they
            // kept score as before; what they added outranks the CLDR name;
            // what they deleted is gone), else CLDR's.
            for phrase in user.keywords(for: emoji, defaults: cldrMongolian) {
                let index = cldrMongolian.firstIndex(of: phrase)
                let weight = index == nil ? Self.userWeight : index == 0 ? Self.nameWeight : 1
                add(phrase, weight: weight, cyrillic: true)
            }
            for (index, phrase) in fields[2].split(separator: "|").enumerated() {
                add(String(phrase), weight: index == 0 ? Self.nameWeight : 1, cyrillic: false)
            }
            entries.append(Entry(emoji: emoji, rank: rank, words: words, phrases: phrases))
        }
        self.entries = entries
        mongolianDefaults = defaults
        cyrillicPrefixes = prefixes
        self.latin = latin
    }

    /// The bundled keywords over the given catalog's order.
    public static func bundled(
        catalog: EmojiCatalog, latin: TransliterationMap = .default,
        user: EmojiUserKeywords = EmojiUserKeywords()
    ) -> EmojiSearch {
        EmojiSearch(tsv: bundledTSV, order: catalog.sections.flatMap(\.emoji), latin: latin, user: user)
    }

    /// Read once: the keyboard rebuilds the index when the user's keywords
    /// change, and must not re-read 227 KB each time.
    private static let bundledTSV: String = {
        let url = Bundle.module.url(forResource: "emoji-keywords", withExtension: "tsv")
        return url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }()

    /// The emoji's Unicode (CLDR) Mongolian keywords, short name first
    /// (🔥: гал, гал хэрэгсэл): the defaults of its settings field.
    public func defaultKeywords(of emoji: String) -> [String] {
        mongolianDefaults[emoji] ?? []
    }

    /// Best first. Empty when nothing matches (the panel then shows recents).
    /// `boost` lifts emoji the user reaches for (their recents).
    public func search(_ query: String, limit: Int = 100, boost: [String] = []) -> [String] {
        let phrase = Self.words(of: query).joined(separator: " ")
        let queryWords = Self.words(of: query)
        guard !queryWords.isEmpty else { return [] }
        // Each query word with its Cyrillic readings when typed in Latin.
        let variants: [[String]] = queryWords.map { word in
            guard word.unicodeScalars.allSatisfy({ $0.isASCII }) else { return [word] }
            let readings = latin.readings(of: word) { cyrillicPrefixes.contains($0) }
                .prefix(3).map(\.cyrillic)
            return [word] + readings
        }
        // Whole-query phrases, with the Cyrillic readings of a Latin query.
        var phrases: Set<String> = [phrase]
        if variants.count == 1 { phrases.formUnion(variants[0]) }
        let boosted = Dictionary(boost.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var scored: [(emoji: String, score: Double, rank: Int)] = []
        for entry in entries {
            var total = 0.0
            var matched = 0
            for forms in variants {
                var best = 0.0
                for form in forms {
                    for (word, weight) in entry.words {
                        let s = Self.match(form, word) * weight
                        if s > best { best = s }
                    }
                }
                if best > 0 { matched += 1 }
                total += best
            }
            guard matched > 0 else { continue }
            if !entry.phrases.isDisjoint(with: phrases) { total += 1 }
            // A description is answered best by an emoji matching most of it.
            total += Double(matched - 1) * 0.5
            if let position = boosted[entry.emoji] { total += 0.3 - Double(position) * 0.005 }
            scored.append((entry.emoji, total, entry.rank))
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.rank < $1.rank }
        return scored.prefix(limit).map(\.emoji)
    }

    /// How well a typed word matches a keyword word, 0…1.
    static func match(_ typed: String, _ keyword: String) -> Double {
        if typed == keyword { return 1 }
        if keyword.hasPrefix(typed) {
            // "гал" in "галт": strong; "г" in "гар": barely.
            return 0.55 + 0.35 * Double(typed.count) / Double(keyword.count)
        }
        // Shared stem: a suffix-inflected form of the keyword or the other
        // way round (инээж ~ инээх, төрсний ~ төрсөн). The stem must be
        // long enough to mean something and cover most of both words.
        let common = zip(typed, keyword).prefix { $0 == $1 }.count
        guard common >= 3, common >= min(typed.count, keyword.count) - 2,
              common * 2 > max(typed.count, keyword.count) else { return 0 }
        return 0.5 + 0.3 * Double(common) / Double(max(typed.count, keyword.count))
    }

    static func words(of text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .map(String.init)
    }
}
