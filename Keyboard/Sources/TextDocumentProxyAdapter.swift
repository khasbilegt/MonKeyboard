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

    /// The proxy republishes documentContextBefore/AfterInput asynchronously
    /// after adjustTextPosition, with no notification tied to it — a short
    /// main-run-loop delay is the standard read-after-write barrier.
    func whenContextSettles(_ block: @escaping () -> Void) {
        Timer.scheduledTimer(withTimeInterval: 0.04, repeats: false) { _ in block() }
    }
}
