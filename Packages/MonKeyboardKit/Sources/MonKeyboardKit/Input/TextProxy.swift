import Foundation

/// Abstraction over `UITextDocumentProxy` so input logic is testable headlessly
/// and the keyboard view can run inside the app's Keyboard Lab screen.
public protocol TextProxy: AnyObject {
    var textBeforeCursor: String? { get }
    /// The current selection, if any. Nil or empty means a plain caret.
    /// Anything that deletes more than one character must check this first: with
    /// a selection, a single `deleteBackward` already removes the whole thing, so
    /// a second call starts eating the surrounding text.
    var selectedText: String? { get }
    /// Whether the field holds any text, marked text included.
    var hasText: Bool { get }
    func insertText(_ text: String)
    func deleteBackward()
    /// Move the insertion point by ±offset characters (space-bar cursor mode).
    func adjustPosition(by offset: Int)
    /// Show `text` as provisional (marked) text at the caret, replacing any
    /// marked text already there. A later `insertText` replaces it with final
    /// text; `unmarkText` keeps it as typed. Transliteration composes in it.
    func setMarkedText(_ text: String)
    /// Turn the marked text into ordinary text.
    func unmarkText()
}

/// In-memory proxy with a movable cursor, for unit tests and the Keyboard Lab.
public final class BufferTextProxy: TextProxy {
    private var characters: [Character] = []
    private var cursor = 0
    /// Provisional text shown at the caret, kept apart from the committed
    /// characters the way a host field keeps marked text apart from its
    /// document: `textBeforeCursor` does not include it.
    public private(set) var markedText: String?

    public init() {}

    /// What the user sees: the committed text with any marked text at the caret.
    public var buffer: String {
        var text = characters
        if let markedText { text.insert(contentsOf: markedText, at: cursor) }
        return String(text)
    }

    /// As UIKit reports it: with a selection, the text before the selection.
    public var textBeforeCursor: String? {
        String(characters.prefix(selectedText == nil ? cursor : selection!.lowerBound))
    }

    public var hasText: Bool { !buffer.isEmpty }

    /// Empty the field the way a host's clear button does.
    public func clear() {
        characters = []
        cursor = 0
        markedText = nil
        selection = nil
    }

    /// Selected range, for exercising selection-sensitive paths in tests. A
    /// non-empty selection is deleted whole by one `deleteBackward`, matching
    /// `UITextDocumentProxy`.
    public var selection: Range<Int>?

    public var selectedText: String? {
        guard let selection, !selection.isEmpty,
              selection.upperBound <= characters.count else { return nil }
        return String(characters[selection])
    }

    /// Select `word`'s last occurrence, as a double-tap would.
    public func select(_ word: String) {
        guard let range = buffer.range(of: word, options: .backwards) else { return }
        let start = buffer.distance(from: buffer.startIndex, to: range.lowerBound)
        selection = start..<(start + word.count)
        cursor = start + word.count
    }

    public func insertText(_ text: String) {
        markedText = nil // final text replaces the provisional text
        if selectedText != nil { deleteBackward() } // or the selection
        characters.insert(contentsOf: text, at: cursor)
        cursor += text.count
    }

    public func setMarkedText(_ text: String) {
        markedText = text
    }

    public func unmarkText() {
        guard let text = markedText else { return }
        markedText = nil
        insertText(text)
    }

    public func deleteBackward() {
        if markedText != nil {
            // UIKit deletes inside the marked text first.
            if markedText?.isEmpty == false { markedText?.removeLast() }
            return
        }
        // A selection is removed whole by a single call, as UIKit does.
        if let selection, !selection.isEmpty, selection.upperBound <= characters.count {
            characters.removeSubrange(selection)
            cursor = selection.lowerBound
            self.selection = nil
            return
        }
        guard cursor > 0 else { return }
        characters.remove(at: cursor - 1)
        cursor -= 1
    }

    public func adjustPosition(by offset: Int) {
        selection = nil
        cursor = min(max(cursor + offset, 0), characters.count)
    }
}
