import SwiftUI
import MonKeyboardKit

/// App-wide access to the shared user store.
@MainActor
final class AppModel: ObservableObject {
    let store = UserStore.shared()

    @Published var words: [String] = []
    @Published var shortcuts: [(trigger: String, expansion: String)] = []
    /// Dictionary words banished from suggestions by holding them in the
    /// keyboard's suggestion bar. Surfaced here purely so an accidental
    /// removal can be undone.
    @Published var excludedWords: [String] = []

    init() {
        // UI-test hook: deterministic fixtures instead of typing into fields
        // with the system (English) keyboard.
        if ProcessInfo.processInfo.arguments.contains("-uiTestSeedUserData") {
            store?.addWord("монкейборд")
            store?.setShortcut(trigger: "бб", expansion: "Баярлалаа")
        }
        refresh()
    }

    func refresh() {
        words = store?.words() ?? []
        shortcuts = store?.shortcuts() ?? []
        excludedWords = (store?.excludedWords()).map { $0.sorted() } ?? []
    }

    /// Put a banished word back into circulation.
    func restoreExcludedWord(_ word: String) {
        store?.unexcludeWord(word)
        refresh()
    }

    func addWord(_ word: String) {
        store?.addWord(word)
        refresh()
    }

    func removeWord(_ word: String) {
        store?.removeWord(word)
        refresh()
    }

    func setShortcut(trigger: String, expansion: String) {
        store?.setShortcut(trigger: trigger, expansion: expansion)
        refresh()
    }

    func removeShortcut(_ trigger: String) {
        store?.removeShortcut(trigger: trigger)
        refresh()
    }
}
