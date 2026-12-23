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
    func insertText(_ text: String)
    func deleteBackward()
    /// Move the insertion point by ±offset characters (space-bar cursor mode).
    func adjustPosition(by offset: Int)
}

/// In-memory proxy with a movable cursor, for unit tests and the Keyboard Lab.
public final class BufferTextProxy: TextProxy {
    private var characters: [Character] = []
    private var cursor = 0

    public init() {}

    /// What the user sees.
    public var buffer: String {
        String(characters)
    }

    /// As UIKit reports it: with a selection, the text before the selection.
    public var textBeforeCursor: String? {
        String(characters.prefix(selectedText == nil ? cursor : selection!.lowerBound))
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
        if selectedText != nil { deleteBackward() } // the text replaces it
        characters.insert(contentsOf: text, at: cursor)
        cursor += text.count
    }

    public func deleteBackward() {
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
