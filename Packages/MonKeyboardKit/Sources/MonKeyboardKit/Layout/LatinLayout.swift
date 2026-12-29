import Foundation

/// The Latin (QWERTY) letter layer for transliterated input: the user types
/// Mongolian in Latin letters and the engine turns each finished word into
/// Cyrillic (see `TransliterationEngine`). Number/symbol layers and the pad
/// are shared with `MongolianLayout` — they carry no letters.
public enum LatinLayout {

    public static let letterRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]

    /// a–z, the characters that start or extend a transliterated composition.
    public static let alphabet: Set<String> = Set("abcdefghijklmnopqrstuvwxyz".map(String.init))
    /// Marks that spell the soft and hard signs (ид'е → идье) and so extend a
    /// composition already under way; on their own they are punctuation.
    public static let compositionMarks: Set<String> = ["'", "\""]

    public static func letters(withGlobe globe: Bool = true, emoji: Bool = false, dictation: Bool = false) -> LayerLayout {
        var rows: [[Key]] = letterRows.map { row in row.map { Key(.input($0)) } }
        rows[2] = [Key(.shift, width: 1.5)] + rows[2] + [Key(.backspace, width: 1.5)]
        rows.append(MongolianLayout.bottomRow(switchTo: .numbers, globe: globe, emoji: emoji, dictation: dictation))
        return LayerLayout(rows: rows)
    }

    public static func layout(
        for layer: Layer, withGlobe globe: Bool = true, emoji: Bool = false,
        dictation: Bool = false, numpadSymbols: [String] = []
    ) -> LayerLayout {
        switch layer {
        case .letters: letters(withGlobe: globe, emoji: emoji, dictation: dictation)
        default: MongolianLayout.layout(
            for: layer, withGlobe: globe, emoji: emoji, dictation: dictation, numpadSymbols: numpadSymbols
        )
        }
    }
}

/// Which letter layer the keyboard offers. Chosen once in the app's
/// settings, not switched from the keyboard: a user who types Mongolian in
/// Latin letters never learned the Cyrillic layout and stays on Latin.
public enum InputMode: String, Equatable, Sendable, CaseIterable {
    case cyrillic
    case latin

    /// As shown to the user (settings, the layer picker).
    public var displayName: String {
        switch self {
        case .cyrillic: "Кирилл"
        case .latin: "Латин"
        }
    }

    /// The two-letter tag over the name in the layer picker.
    public var shortCode: String {
        switch self {
        case .cyrillic: "MN"
        case .latin: "EN"
        }
    }
}
