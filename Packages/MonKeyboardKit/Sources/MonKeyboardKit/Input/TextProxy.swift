import Foundation

/// Abstraction over `UITextDocumentProxy` so input logic is testable headlessly
/// and the keyboard view can run inside the app's Keyboard Lab screen.
public protocol TextProxy: AnyObject {
    var textBeforeCursor: String? { get }
    func insertText(_ text: String)
    func deleteBackward()
}

/// In-memory proxy for unit tests and the in-app Keyboard Lab.
public final class BufferTextProxy: TextProxy {
    public private(set) var buffer: String = ""

    public init() {}

    public var textBeforeCursor: String? { buffer }

    public func insertText(_ text: String) {
        buffer += text
    }

    public func deleteBackward() {
        guard !buffer.isEmpty else { return }
        buffer.removeLast()
    }
}
