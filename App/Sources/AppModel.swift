import SwiftUI
import MonKeyboardKit

enum AppTab: Hashable {
    case home, dictionary, settings
}

/// The three lists on the Толь бичиг tab.
enum DictionarySection: String, CaseIterable, Identifiable {
    case words, shortcuts, removed
    var id: Self { self }
    var title: String {
        switch self {
        case .words: "Үгс"
        case .shortcuts: "Товчлол"
        case .removed: "Хассан"
        }
    }
}

/// App-wide access to the shared user store, plus the navigation state that
/// lets one tab send the user to another (the home screen's counts open the
/// matching list on the dictionary tab).
@MainActor
final class AppModel: ObservableObject {
    let store = UserStore.shared()

    @Published var selectedTab: AppTab = .home
    @Published var dictionarySection: DictionarySection = .words
    @Published var keyboardStatus = KeyboardStatus.current()

    func refreshKeyboardStatus() {
        keyboardStatus = KeyboardStatus.current()
    }

    func show(_ section: DictionarySection) {
        dictionarySection = section
        selectedTab = .dictionary
    }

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
        if ProcessInfo.processInfo.arguments.contains("-uiTestForgetLearned") {
            store?.clearLearned()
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
