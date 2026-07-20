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

    /// Long-press alternates, as on the system keyboard.
    public static let alternates: [String: [String]] = [
        "ш": ["щ"],
        "ь": ["ъ"],
    ]

    /// The 35 letters of the Mongolian Cyrillic alphabet.
    public static let alphabet: Set<String> = Set(
        "абвгдеёжзийклмноөпрстуүфхцчшщъыьэюя".map(String.init)
    )

    public static func letters(withGlobe globe: Bool = true) -> LayerLayout {
        var rows: [[Key]] = letterRows.map { row in
            row.map { Key(.input($0), alternates: alternates[$0] ?? []) }
        }
        rows[2] = [Key(.shift, width: 1.5)] + rows[2] + [Key(.backspace, width: 1.5)]
        rows.append(bottomRow(switchTo: .numbers, globe: globe))
        return LayerLayout(rows: rows)
    }

    public static func numbers(withGlobe globe: Bool = true) -> LayerLayout {
        var rows: [[Key]] = [
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { Key(.input($0)) },
            ["-", "/", ":", ";", "(", ")"].map { Key(.input($0)) }
                + [Key(.input("$"), alternates: ["₮", "€", "£", "¥"])]
                + ["&", "@", "\""].map { Key(.input($0)) },
        ]
        rows.append(punctuationRow(switchTo: .symbols))
        rows.append(bottomRow(switchTo: .letters, globe: globe))
        return LayerLayout(rows: rows)
    }

    public static func symbols(withGlobe globe: Bool = true) -> LayerLayout {
        var rows: [[Key]] = [
            ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map { Key(.input($0)) },
            ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"].map { Key(.input($0)) },
        ]
        rows.append(punctuationRow(switchTo: .numbers))
        rows.append(bottomRow(switchTo: .letters, globe: globe))
        return LayerLayout(rows: rows)
    }

    /// Third row of the number/symbol layers: wide punctuation keys filling
    /// the row, as on the system keyboard.
    private static func punctuationRow(switchTo layer: Layer) -> [Key] {
        [Key(.switchLayer(layer), width: 1.3)]
            + [".", ",", "?", "!", "'"].map { Key(.input($0), width: 1.48) }
            + [Key(.backspace, width: 1.3)]
    }

    /// On Face ID iPhones the system draws globe/mic below the keyboard, so
    /// the layout only includes a globe key when the host asks for one
    /// (`needsInputModeSwitchKey`).
    private static func bottomRow(switchTo layer: Layer, globe: Bool) -> [Key] {
        if globe {
            return [
                Key(.switchLayer(layer), width: 2.0),
                Key(.nextKeyboard, width: 1.2),
                Key(.space, width: 6.0),
                Key(.return, width: 2.4),
            ]
        }
        return [
            Key(.switchLayer(layer), width: 2.4),
            Key(.space, width: 6.7),
            Key(.return, width: 2.9),
        ]
    }

    public static func layout(for layer: Layer, withGlobe globe: Bool = true) -> LayerLayout {
        switch layer {
        case .letters: letters(withGlobe: globe)
        case .numbers: numbers(withGlobe: globe)
        case .symbols: symbols(withGlobe: globe)
        }
    }
}
