import Foundation

/// The Mongolian Cyrillic layout, mirroring the iOS system Mongolian keyboard 1:1.
///
/// M0 note: key arrangement below is the standard Mongolian layout; exact
/// long-press alternates and the number/symbol layers must be verified
/// key-by-key against the system keyboard during M1 (parity milestone).
public enum MongolianLayout {

    public static let letterRows: [[String]] = [
        ["ф", "ц", "у", "ж", "э", "н", "г", "ш", "ү", "з", "к", "ъ"],
        ["й", "ы", "б", "ө", "а", "х", "р", "о", "л", "д", "п", "е"],
        ["я", "ч", "ё", "с", "м", "и", "т", "ь", "в", "ю"],
    ]

    /// The 35 letters of the Mongolian Cyrillic alphabet.
    public static let alphabet: Set<String> = Set(
        "абвгдеёжзийклмноөпрстуүфхцчшщъыьэюя".map(String.init)
    )

    public static func letters() -> LayerLayout {
        var rows: [[Key]] = letterRows.map { row in
            row.map { Key(.input($0)) }
        }
        // Third row gets shift and backspace flanking the letters, system-style.
        rows[2] = [Key(.shift, width: 1.4)] + rows[2] + [Key(.backspace, width: 1.4)]
        rows.append([
            Key(.switchLayer(.numbers), width: 2.0),
            Key(.nextKeyboard, width: 1.2),
            Key(.space, width: 6.0),
            Key(.return, width: 2.4),
        ])
        return LayerLayout(rows: rows)
    }

    public static func numbers() -> LayerLayout {
        var rows: [[Key]] = [
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { Key(.input($0)) },
            ["-", "/", ":", ";", "(", ")", "₮", "&", "@", "\""].map { Key(.input($0)) },
        ]
        rows.append(
            [Key(.switchLayer(.symbols), width: 1.4)]
                + [".", ",", "?", "!", "'"].map { Key(.input($0)) }
                + [Key(.backspace, width: 1.4)]
        )
        rows.append([
            Key(.switchLayer(.letters), width: 2.0),
            Key(.nextKeyboard, width: 1.2),
            Key(.space, width: 6.0),
            Key(.return, width: 2.4),
        ])
        return LayerLayout(rows: rows)
    }

    public static func symbols() -> LayerLayout {
        var rows: [[Key]] = [
            ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map { Key(.input($0)) },
            ["_", "\\", "|", "~", "<", ">", "$", "€", "¥", "·"].map { Key(.input($0)) },
        ]
        rows.append(
            [Key(.switchLayer(.numbers), width: 1.4)]
                + [".", ",", "?", "!", "'"].map { Key(.input($0)) }
                + [Key(.backspace, width: 1.4)]
        )
        rows.append([
            Key(.switchLayer(.letters), width: 2.0),
            Key(.nextKeyboard, width: 1.2),
            Key(.space, width: 6.0),
            Key(.return, width: 2.4),
        ])
        return LayerLayout(rows: rows)
    }

    public static func layout(for layer: Layer) -> LayerLayout {
        switch layer {
        case .letters: letters()
        case .numbers: numbers()
        case .symbols: symbols()
        }
    }
}
