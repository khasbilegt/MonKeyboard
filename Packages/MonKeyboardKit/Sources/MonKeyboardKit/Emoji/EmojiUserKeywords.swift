import Foundation

/// The user's edits to the Mongolian search keywords per emoji (Тохиргоо →
/// Эможи → Эможи түлхүүр үг), like the Latin letter mapping: each emoji's
/// field starts as its Unicode (CLDR) keywords, the defaults, and the user
/// may add to them or delete from them. Only emoji whose list differs from
/// the defaults are stored. CLDR is thin on everyday Mongolian (no
/// «баярлалаа» for 🙏). The keyboard reads them on appearance (Full Access).
public struct EmojiUserKeywords: Equatable, Sendable {

    public static let defaultsKey = "emoji.userKeywords"

    /// Emoji → its whole Mongolian keyword list (phrases allowed), for emoji
    /// the user changed. An empty list means they removed every keyword.
    public private(set) var overrides: [String: [String]]

    public init(overrides: [String: [String]] = [:]) {
        self.overrides = overrides
    }

    public static func load(from defaults: UserDefaults?) -> EmojiUserKeywords {
        guard let data = defaults?.data(forKey: defaultsKey),
              let table = try? JSONDecoder().decode([String: [String]].self, from: data)
        else { return EmojiUserKeywords() }
        return EmojiUserKeywords(overrides: table)
    }

    public func save(to defaults: UserDefaults?) {
        guard let data = try? JSONEncoder().encode(overrides) else { return }
        defaults?.set(data, forKey: Self.defaultsKey)
    }

    /// The list in effect for `emoji`: the user's, else the defaults.
    public func keywords(for emoji: String, defaults: [String]) -> [String] {
        overrides[emoji] ?? defaults
    }

    /// The comma-separated text a settings field shows for `emoji`.
    public func text(for emoji: String, defaults: [String]) -> String {
        keywords(for: emoji, defaults: defaults).joined(separator: ", ")
    }

    public func isChanged(_ emoji: String) -> Bool { overrides[emoji] != nil }

    /// Set `emoji`'s list from a settings field: comma-separated, so a
    /// keyword may be a phrase («төрсөн өдөр»). Back to exactly the defaults
    /// means unchanged, so nothing is stored for it.
    public mutating func setText(_ text: String, for emoji: String, defaults: [String]) {
        let list = Self.parse(text)
        overrides[emoji] = list == defaults ? nil : list
    }

    public mutating func reset(_ emoji: String) {
        overrides[emoji] = nil
    }

    public var isEmpty: Bool { overrides.isEmpty }

    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.lowercased()
            .split(separator: ",")
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
