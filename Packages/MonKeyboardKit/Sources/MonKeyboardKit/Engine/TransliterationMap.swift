import Foundation

/// How Latin letters spell Cyrillic ones for transliterated input. Each
/// Cyrillic letter lists its Latin spellings, the first being canonical. The
/// map is deliberately many-to-one in both directions — chat-style Latin
/// Mongolian writes у, ү and ө all as "u" — because the dictionary, not the
/// table, decides which reading a word gets (`TransliterationEngine`). The
/// table alone is only the fallback for words the dictionary does not know.
///
/// Users edit the table in the app (Тохиргоо → Оролтын хувилбар); it is
/// stored as JSON in the shared defaults.
public struct TransliterationMap: Equatable, Sendable {

    /// Cyrillic letter → Latin spellings, canonical first.
    public var spellings: [String: [String]]

    public init(spellings: [String: [String]]) {
        self.spellings = spellings
        rebuildReverse()
    }

    /// Latin spelling → Cyrillic letters that use it, in render priority.
    private var reverse: [String: [(letter: String, canonical: Bool)]] = [:]
    /// Letters chat-Latin simply leaves out (ъ, ь): the lattice may insert
    /// one anywhere the dictionary can continue, at `silentLetterCost`.
    private var silentLetters: [String] = []
    /// The spelling that marks a letter as omittable in the table.
    public static let silentMark = "-"
    /// Longest Latin spelling in the table, bounding the lattice lookahead.
    private var longestSpelling = 1

    public static let alphabet: [String] = "абвгдеёжзийклмноөпрстуүфхцчшщъыьэюя".map(String.init)

    /// Which Cyrillic letter a Latin spelling renders to when several claim
    /// it and the dictionary has no opinion: the letter whose canonical
    /// spelling it is, ties broken by this order (plainer, more frequent
    /// letters first — "u" alone reads у, not ө).
    static let renderPriority: [String] =
        "абвгдэежзийклмнопрстуфхцчшыьюяёөүщъ".map(String.init)

    public static let `default` = TransliterationMap(spellings: [
        "а": ["a"],
        "б": ["b"],
        "в": ["v", "w"],
        "г": ["g"],
        "д": ["d"],
        "е": ["ye", "e", "ie"],
        "ё": ["yo", "io", "y"],
        "ж": ["j", "zh"],
        "з": ["z"],
        "и": ["i"],
        "й": ["i", "y"],
        "к": ["k"],
        "л": ["l"],
        "м": ["m"],
        "н": ["n"],
        "о": ["o"],
        "ө": ["u", "o"],
        "п": ["p"],
        "р": ["r"],
        "с": ["s"],
        "т": ["t"],
        "у": ["u"],
        "ү": ["u"],
        "ф": ["f"],
        "х": ["h", "kh", "x"],
        "ц": ["ts", "c"],
        "ч": ["ch"],
        "ш": ["sh"],
        "щ": ["sch", "shch"],
        "ъ": ["-", "i", "\""],
        "ы": ["ii", "y", "i"],
        "ь": ["i", "-", "'"],
        "э": ["e"],
        "ю": ["yu", "iu"],
        "я": ["ya", "ia"],
    ])

    private mutating func rebuildReverse() {
        var table: [String: [(letter: String, canonical: Bool)]] = [:]
        var longest = 1
        silentLetters = Self.renderPriority.filter { spellings[$0]?.contains(Self.silentMark) == true }
        for letter in Self.renderPriority {
            guard let list = spellings[letter] else { continue }
            for (index, spelling) in list.enumerated()
            where !spelling.isEmpty && spelling != Self.silentMark {
                table[spelling, default: []].append((letter, index == 0))
                longest = max(longest, spelling.count)
            }
        }
        // Letters outside the priority list (none today) go last.
        for (letter, list) in spellings where !Self.renderPriority.contains(letter) {
            for (index, spelling) in list.enumerated()
            where !spelling.isEmpty && spelling != Self.silentMark {
                table[spelling, default: []].append((letter, index == 0))
                longest = max(longest, spelling.count)
            }
        }
        // Canonical claimants first, priority order within each group.
        for key in table.keys {
            table[key] = table[key]!.enumerated()
                .sorted { a, b in
                    if a.element.canonical != b.element.canonical { return a.element.canonical }
                    return a.offset < b.offset
                }
                .map(\.element)
        }
        reverse = table
        longestSpelling = longest
    }

    // MARK: - Deterministic rendering (Buuz-style)

    /// The Cyrillic reading the table alone gives `latin`: longest spelling
    /// first at each position ("sh" before "s"), the priority letter for it.
    /// Characters the table does not know pass through unchanged.
    public func render(_ latin: String) -> String {
        let chars = Array(latin.lowercased())
        var output = ""
        var index = 0
        while index < chars.count {
            var matched = false
            for length in stride(from: min(longestSpelling, chars.count - index), through: 1, by: -1) {
                let piece = String(chars[index..<(index + length)])
                if let first = reverse[piece]?.first {
                    output += first.letter
                    index += length
                    matched = true
                    break
                }
            }
            if !matched {
                output.append(chars[index])
                index += 1
            }
        }
        return output
    }

    // MARK: - Lattice expansion

    /// A Cyrillic reading of a Latin string, with how far it strays from
    /// canonical spellings (0 = every letter spelled the canonical way).
    public struct Reading: Equatable, Sendable {
        public let cyrillic: String
        public let cost: Double
    }

    /// Extra cost of reading a Latin spelling as a letter it spells only
    /// non-canonically (ө as "o", й as "y").
    static let alternativeSpellingCost = 0.25
    /// Cost of inserting a letter the Latin left out (болъё typed "bolyo").
    static let silentLetterCost = 0.4
    /// Visiting bound: pathological input (long strings of "i"/"u") must
    /// not stall the keyboard.
    static let maxVisits = 4000

    /// Every Cyrillic reading of `latin` whose prefixes all survive
    /// `accept` (typically "the dictionary has words starting with this"),
    /// cheapest first. The pruning is what keeps the many-to-one table
    /// tractable: "uildver" has 3·4·2 raw readings, one of them a word.
    public func readings(
        of latin: String,
        accept: (String) -> Bool
    ) -> [Reading] {
        let chars = Array(latin.lowercased())
        guard !chars.isEmpty else { return [] }
        var results: [Reading] = []
        var visits = 0

        func walk(_ index: Int, _ prefix: String, _ cost: Double, afterSilent: Bool = false) {
            visits += 1
            guard visits <= Self.maxVisits else { return }
            // A silent letter may slip in between any two spelled ones (and
            // at the end), never two in a row and never first.
            if index > 0, !afterSilent {
                for letter in silentLetters {
                    let next = prefix + letter
                    if accept(next) {
                        walk(index, next, cost + Self.silentLetterCost, afterSilent: true)
                    }
                }
            }
            if index == chars.count {
                results.append(Reading(cyrillic: prefix, cost: cost))
                return
            }
            var any = false
            for length in stride(from: min(longestSpelling, chars.count - index), through: 1, by: -1) {
                let piece = String(chars[index..<(index + length)])
                guard let letters = reverse[piece] else { continue }
                for option in letters {
                    let next = prefix + option.letter
                    guard accept(next) else { continue }
                    any = true
                    walk(index + length, next,
                         cost + (option.canonical ? 0 : Self.alternativeSpellingCost))
                }
            }
            // Unknown character (digit, apostrophe …): carry it through.
            if !any, reverse[String(chars[index])] == nil {
                let next = prefix + String(chars[index])
                if accept(next) { walk(index + 1, next, cost) }
            }
        }
        walk(0, "", 0)
        return results.sorted { $0.cost < $1.cost }
    }

    // MARK: - Persistence

    /// Only the letters the user changed are stored (a removed letter as an
    /// empty list), merged over the CURRENT default on load — so when the
    /// default table improves, everyone gets the improvement unless they
    /// edited that very letter. An early version stored the whole table and froze
    /// users on a default without silent ъ/ь; that key is ignored now.
    public static let defaultsKey = "settings.latinMapOverrides"

    /// The default table with the user's edits applied.
    public static func load(from defaults: UserDefaults?) -> TransliterationMap {
        guard let data = defaults?.data(forKey: defaultsKey),
              let overrides = try? JSONDecoder().decode([String: [String]].self, from: data),
              !overrides.isEmpty else { return .default }
        var table = TransliterationMap.default.spellings
        for (letter, list) in overrides {
            table[letter] = list.isEmpty ? nil : list
        }
        return TransliterationMap(spellings: table)
    }

    public func save(to defaults: UserDefaults?) {
        var overrides: [String: [String]] = [:]
        for letter in Set(spellings.keys).union(Self.default.spellings.keys)
        where spellings[letter] != Self.default.spellings[letter] {
            overrides[letter] = spellings[letter] ?? []
        }
        guard let data = try? JSONEncoder().encode(overrides) else { return }
        defaults?.set(data, forKey: Self.defaultsKey)
    }

    /// Replace one letter's spellings from the comma/space-separated text a
    /// settings field holds. Empty text removes the letter from the table.
    public mutating func setSpellings(_ text: String, for letter: String) {
        let parts = text.lowercased()
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty }
        if parts.isEmpty {
            spellings[letter] = nil
        } else {
            spellings[letter] = parts
        }
        rebuildReverse()
    }

    public static func == (lhs: TransliterationMap, rhs: TransliterationMap) -> Bool {
        lhs.spellings == rhs.spellings
    }
}
