import Foundation

/// The keyboard typing into the emoji search field instead of the host's
/// text: our own small buffer (an extension can't type into its own field
/// through the system), with the layer and shift the keys show meanwhile.
public struct EmojiSearchInput: Equatable, Sendable {

    public enum Outcome: Equatable, Sendable {
        /// The query or the keys changed: redraw and search again.
        case changed
        /// ✓ (return) or the emoji key: back to the panel.
        case done
        case ignored
    }

    public private(set) var query = ""
    public private(set) var layer: Layer = .letters
    public private(set) var shift: ShiftState = .lowercase

    /// Long enough for a description, short enough to stay one line.
    static let maxLength = 60

    public init() {}

    public mutating func handle(_ action: Key.Action) -> Outcome {
        switch action {
        case .input(let text):
            guard query.count < Self.maxLength else { return .ignored }
            query += shift.isUppercased ? text.uppercased() : text
            if shift == .shifted { shift = .lowercase }
            return .changed
        case .space:
            guard !query.isEmpty, query.last != " " else { return .ignored }
            query += " "
            return .changed
        case .backspace:
            guard !query.isEmpty else { return .ignored }
            query.removeLast()
            return .changed
        case .shift:
            shift = shift == .lowercase ? .shifted : .lowercase
            return .changed
        case .switchLayer(let target):
            // The pad is for numbers in a form, not for searching emoji.
            layer = target == .numpad ? .numbers : target
            return .changed
        case .return, .emoji:
            return .done
        case .nextKeyboard, .dictation:
            return .ignored
        }
    }

    public mutating func clear() {
        query = ""
        shift = .lowercase
    }
}
