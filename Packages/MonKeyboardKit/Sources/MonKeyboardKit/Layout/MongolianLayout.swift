import Foundation

/// The Mongolian Cyrillic layout, mirroring the iOS system Mongolian keyboard
/// 1:1 (verified against device screenshots of the iOS 26 system keyboard):
/// 12/12/9 letter rows, ъ via long-press on ь, щ via long-press on ш.
public enum MongolianLayout {

    public static let letterRows: [[String]] = [
        ["ф", "ц", "у", "ж", "э", "н", "г", "ш", "ү", "з", "к", "е"],
        ["й", "ы", "б", "ө", "а", "х", "р", "о", "л", "д", "п", "ю"],
        ["я", "ч", "ё", "с", "м", "и", "т", "ь", "в"],
    ]

    /// What each held key offers, in the system keyboard's order (iOS 27).
    /// The key's own character is among them, and is the one a hold starts on.
    public static let alternates: [String: [String]] = [
        "ш": ["ш", "щ"],
        "ь": ["ъ", "ь"],
        "-": ["-", "–", "—", "•"],
        "/": ["/", "\\"],
        // The system has none here. Ordered so that ₮ stays over its key and
        // the likeliest two, € and $, are one step away.
        "₮": ["₽", "₩", "¥", "£", "€", "₮", "$", "¢"],
        "&": ["&", "§"],
        "\"": ["«", "»", "„", "“", "”", "\""],
        ".": [".", "…"],
        "?": ["?", "¿"],
        "!": ["!", "¡"],
        "'": ["`", "‘", "’", "'"],
        "%": ["%", "‰"],
        "=": ["≈", "≠", "="],
    ]

    private static func key(_ text: String, width: CGFloat = 1) -> Key {
        Key(.input(text), alternates: alternates[text] ?? [], width: width)
    }

    /// The 35 letters of the Mongolian Cyrillic alphabet.
    public static let alphabet: Set<String> = Set(
        "абвгдеёжзийклмноөпрстуүфхцчшщъыьэюя".map(String.init)
    )

    public static func letters(withGlobe globe: Bool = true, emoji: Bool = false, dictation: Bool = false) -> LayerLayout {
        var rows: [[Key]] = letterRows.map { row in
            row.map { key($0) }
        }
        // 1.37 letter widths: the system Mongolian keyboard's shift and
        // delete (35.8 pt beside 26.2 pt letters on a 393 pt iPhone).
        rows[2] = [Key(.shift, width: 1.37)] + rows[2] + [Key(.backspace, width: 1.37)]
        rows.append(bottomRow(switchTo: .numbers, globe: globe, emoji: emoji, dictation: dictation))
        return LayerLayout(rows: rows)
    }

    public static func numbers(withGlobe globe: Bool = true, emoji: Bool = false, dictation: Bool = false) -> LayerLayout {
        var rows: [[Key]] = [
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { key($0) },
            ["-", "/", ":", ";", "(", ")", "₮", "&", "@", "\""].map { key($0) },
        ]
        rows.append(punctuationRow(switchTo: .symbols))
        rows.append(bottomRow(switchTo: .letters, globe: globe, emoji: emoji, dictation: dictation))
        return LayerLayout(rows: rows)
    }

    public static func symbols(withGlobe globe: Bool = true, emoji: Bool = false, dictation: Bool = false) -> LayerLayout {
        var rows: [[Key]] = [
            ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map { key($0) },
            ["_", "\\", "|", "~", "<", ">", "$", "¥", "₽", "•"].map { key($0) },
        ]
        rows.append(punctuationRow(switchTo: .numbers))
        rows.append(bottomRow(switchTo: .letters, globe: globe, emoji: emoji, dictation: dictation))
        return LayerLayout(rows: rows)
    }

    /// The iOS number pad, 1:1: three columns of big digit keys with the
    /// phone letters under them, 0 bottom-centre, delete bottom-right. The
    /// system pad leaves its bottom-left slot empty; ours holds АБВ, the only
    /// way back to letters. There is no globe: on the devices that need one it
    /// is a tap away on the letter layer.
    ///
    /// `symbols` (at most four, see `FieldKind.numpadSymbols`) become a strip
    /// above the digits, where the suggestion bar sits on the other layers.
    public static func numpad(symbols: [String] = []) -> LayerLayout {
        let digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9"].map { Key(.input($0)) }
        let pad: [[Key]] = [
            Array(digits[0..<3]),
            Array(digits[3..<6]),
            Array(digits[6..<9]),
            [Key(.switchLayer(.letters)), Key(.input("0")), Key(.backspace)],
        ]
        let strip = symbols.prefix(4).map { Key(.input($0)) }
        guard !strip.isEmpty else { return LayerLayout(rows: pad) }
        return LayerLayout(rows: [strip] + pad, hasSymbolStrip: true)
    }

    /// The letters printed under each pad digit, as on the system pad.
    public static let numpadLetters: [String: String] = [
        "2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL",
        "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ",
    ]

    /// Third row of the number/symbol layers, in digit-key widths: 44 pt side
    /// keys at the margins and five 48 pt punctuation keys between them.
    private static func punctuationRow(switchTo layer: Layer) -> [Key] {
        [Key(.switchLayer(layer), width: 1.35)]
            + [".", ",", "?", "!", "'"].map { key($0, width: 1.4725) }
            + [Key(.backspace, width: 1.35)]
    }

    /// On Face ID iPhones the system draws globe/mic below the keyboard, so
    /// the layout only includes a globe key when the host asks for one
    /// (`needsInputModeSwitchKey`).
    ///
    /// With `emoji` the row is the system keyboard's, measured on an iPhone
    /// 15 Pro: 123 · emoji · space · return at 42 · 42 · 186.7 ·
    /// 90.3 pt, widths here in pt/21. Fields that don't take emoji (URL,
    /// email, ASCII-only) leave it out, as iOS does.
    ///
    /// `dictation` puts a microphone at the space bar's right. The space bar
    /// pays for it. Only beside the emoji key: the fields without one hold addresses,
    /// not speech.
    static func bottomRow(
        switchTo layer: Layer, globe: Bool, emoji: Bool = false, dictation: Bool = false
    ) -> [Key] {
        if emoji, dictation {
            let left = [Key(.switchLayer(layer), width: 2.0)]
                + (globe ? [Key(.nextKeyboard, width: 2.0)] : [])
                + [Key(.emoji, width: 2.0)]
            return left + [
                Key(.space, width: globe ? 4.9 : 6.9),
                Key(.dictation, width: 2.0),
                Key(.return, width: 4.3),
            ]
        }
        switch (globe, emoji) {
        case (true, true):
            return [
                Key(.switchLayer(layer), width: 2.0),
                Key(.nextKeyboard, width: 2.0),
                Key(.emoji, width: 2.0),
                Key(.space, width: 6.9),
                Key(.return, width: 4.3),
            ]
        case (false, true):
            return [
                Key(.switchLayer(layer), width: 2.0),
                Key(.emoji, width: 2.0),
                Key(.space, width: 8.89),
                Key(.return, width: 4.3),
            ]
        case (true, false):
            return [
                Key(.switchLayer(layer), width: 2.0),
                Key(.nextKeyboard, width: 1.2),
                Key(.space, width: 6.0),
                Key(.return, width: 2.4),
            ]
        case (false, false):
            return [
                Key(.switchLayer(layer), width: 2.4),
                Key(.space, width: 6.7),
                Key(.return, width: 2.9),
            ]
        }
    }

    public static func layout(
        for layer: Layer, withGlobe globe: Bool = true, emoji: Bool = false,
        dictation: Bool = false, numpadSymbols: [String] = []
    ) -> LayerLayout {
        switch layer {
        case .letters: letters(withGlobe: globe, emoji: emoji, dictation: dictation)
        case .numbers: numbers(withGlobe: globe, emoji: emoji, dictation: dictation)
        case .symbols: symbols(withGlobe: globe, emoji: emoji, dictation: dictation)
        case .numpad: numpad(symbols: numpadSymbols)
        }
    }
}
