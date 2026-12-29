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
    private var keyboardReports: KeyboardReports?

    /// The keyboard has said itself, since this launch, whether it has Full
    /// Access. That holds: iOS ends the app when the switch is changed.
    @Published private(set) var keyboardHasReported = false

    func refreshKeyboardStatus() {
        let answer = KeyboardReports.lastAnswer()
        keyboardStatus = KeyboardStatus.current(lastAnswer: answer)
        keyboardHasReported = keyboardStatus.isEnabled && (keyboardHasReported || answer != nil)
        if !keyboardStatus.isEnabled || answer == false {
            KeyboardStatus.forgetFullAccess(in: AppGroup.sharedDefaults)
        }
        VoicePermission.record()
    }

    /// The user has gone to Settings from here. Only the keyboard can tell
    /// what they chose (see KeyboardStatus), so the home screen opens it, once,
    /// on their return. Stored: iOS closes the app when a switch is flipped.
    @Published var checksFullAccess = UserDefaults.standard.bool(forKey: "status.checksFullAccess") {
        didSet { UserDefaults.standard.set(checksFullAccess, forKey: "status.checksFullAccess") }
    }

    /// Whether to open the keyboard now, to hear about Full Access: once, for
    /// someone back from Settings, unless it has answered already.
    func needsKeyboardCheck() -> Bool {
        refreshKeyboardStatus()
        defer { checksFullAccess = false }
        return checksFullAccess && keyboardStatus.isEnabled && !keyboardHasReported && KeyboardProbe.inputMode != nil
    }

    func openKeyboardSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        checksFullAccess = !keyboardStatus.hasFullAccess
        UIApplication.shared.open(url)
    }

    /// The keyboard opened, here or in another app, while this one runs.
    private func keyboardOpened(hasFullAccess: Bool) {
        if !hasFullAccess { KeyboardStatus.forgetFullAccess(in: AppGroup.sharedDefaults) }
        refreshKeyboardStatus()
        // The keyboard's record is written by another process and can trail
        // its announcement; the announcement itself is proof enough.
        if hasFullAccess {
            keyboardStatus = KeyboardStatus(isEnabled: true, hasFullAccess: true)
        }
        keyboardHasReported = true
    }

    func show(_ section: DictionarySection) {
        dictionarySection = section
        selectedTab = .dictionary
    }

    @Published var words: [String] = []
    @Published var shortcuts: [(trigger: String, expansion: String)] = []
    /// Words banished from suggestions, by holding them in the keyboard's
    /// suggestion bar or by adding them on the dictionary tab.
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
        keyboardReports = KeyboardReports { [weak self] in self?.keyboardOpened(hasFullAccess: $0) }
    }

    func refresh() {
        words = store?.words() ?? []
        shortcuts = store?.shortcuts() ?? []
        excludedWords = (store?.excludedWords()).map { $0.sorted() } ?? []
    }

    /// Banish a word from suggestions, as holding it in the bar does.
    func excludeWord(_ word: String) {
        store?.excludeWord(word)
        refresh()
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
