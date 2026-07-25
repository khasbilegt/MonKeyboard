import Foundation

/// Abstraction over `UITextDocumentProxy` so input logic is testable headlessly
/// and the keyboard view can run inside the app's Keyboard Lab screen.
public protocol TextProxy: AnyObject {
    var textBeforeCursor: String? { get }
    /// Context after the insertion point (needed to move the cursor down).
    var textAfterCursor: String? { get }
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

    public var buffer: String { String(characters) }

    public var textBeforeCursor: String? { String(characters.prefix(cursor)) }

    public var textAfterCursor: String? { String(characters.suffix(characters.count - cursor)) }

    public func insertText(_ text: String) {
        characters.insert(contentsOf: text, at: cursor)
        cursor += text.count
    }

    public func deleteBackward() {
        guard cursor > 0 else { return }
        characters.remove(at: cursor - 1)
        cursor -= 1
    }

    public func adjustPosition(by offset: Int) {
        cursor = min(max(cursor + offset, 0), characters.count)
    }
}
