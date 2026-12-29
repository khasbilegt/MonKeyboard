import Foundation

/// A single key on the keyboard.
public struct Key: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case input(String)          // inserts text
        case shift
        case backspace
        case switchLayer(Layer)     // 123 / #+= / АБВ
        case nextKeyboard           // globe
        case emoji                  // opens the emoji panel
        case dictation              // microphone: starts and stops voice typing
        case space
        case `return`
    }

    public let action: Action
    /// The strip a held key opens, in display order and with the key's own
    /// character among them. Empty for most keys.
    public let alternates: [String]
    /// Relative width in layout units; a standard letter key is 1.0.
    public let width: CGFloat

    /// Where the key's own character is in `alternates`: the option a hold
    /// starts on.
    public var ownAlternateIndex: Int {
        guard case .input(let text) = action else { return 0 }
        return alternates.firstIndex(of: text) ?? 0
    }

    public init(_ action: Action, alternates: [String] = [], width: CGFloat = 1.0) {
        self.action = action
        self.alternates = alternates
        self.width = width
    }
}

/// Keyboard layers, matching the system keyboard's structure.
public enum Layer: Equatable, Sendable {
    case letters
    case numbers   // 123
    case symbols   // #+=
    /// Phone-style digit pad, reached by holding 123 (see `MongolianLayout.numpad`).
    case numpad
}

/// A full keyboard layer definition: rows of keys.
public struct LayerLayout: Equatable, Sendable {
    public let rows: [[Key]]
    /// The first row is a strip of characters drawn in the suggestion bar's
    /// place rather than a row of keycaps (the number pad's symbols).
    public let hasSymbolStrip: Bool

    public init(rows: [[Key]], hasSymbolStrip: Bool = false) {
        self.rows = rows
        self.hasSymbolStrip = hasSymbolStrip
    }

    /// All inputtable characters on this layer, for tests and engine key-adjacency.
    public var inputCharacters: [String] {
        rows.flatMap { $0 }.compactMap {
            if case .input(let s) = $0.action { return s }
            return nil
        }
    }
}
