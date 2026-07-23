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

    var textAfterCursor: String? {
        controller.textDocumentProxy.documentContextAfterInput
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
}
