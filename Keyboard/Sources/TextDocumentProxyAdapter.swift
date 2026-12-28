import UIKit
import MonKeyboardKit

/// Bridges `UITextDocumentProxy` to the engine's `TextProxy` abstraction.
final class TextDocumentProxyAdapter: TextProxy {
    private let controller: UIInputViewController

    init(controller: UIInputViewController) {
        self.controller = controller
    }

    var textBeforeCursor: String? {
        controller.textDocumentProxy.documentContextBeforeInput
    }

    var selectedText: String? {
        controller.textDocumentProxy.selectedText
    }

    var hasText: Bool {
        controller.textDocumentProxy.hasText
    }

    func insertText(_ text: String) {
        controller.textDocumentProxy.insertText(text)
    }

    func deleteBackward() {
        controller.textDocumentProxy.deleteBackward()
    }

    func adjustPosition(by offset: Int) {
        controller.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    func setMarkedText(_ text: String) {
        // Caret at the end of the provisional text, as when typing it.
        controller.textDocumentProxy.setMarkedText(
            text, selectedRange: NSRange(location: text.utf16.count, length: 0)
        )
    }

    func unmarkText() {
        controller.textDocumentProxy.unmarkText()
    }
}
