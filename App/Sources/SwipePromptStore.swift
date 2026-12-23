import Foundation
import MonKeyboardKit

/// The playground's example sentences: the built-in list until the user
/// edits it, then whatever they made of it, persisted app-locally (the
/// keyboard never needs the list, only the current target word).
@MainActor
final class SwipePromptStore: ObservableObject {
    nonisolated static let key = "swipePlayground.prompts"

    @Published private(set) var prompts: [String]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.stringArray(forKey: Self.key)
        prompts = (saved?.isEmpty == false) ? saved! : SwipePrompts.paragraphs
    }

    var isCustomized: Bool { defaults.stringArray(forKey: Self.key) != nil }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        prompts.append(trimmed)
        save()
    }

    func update(at index: Int, to text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard prompts.indices.contains(index), !trimmed.isEmpty else { return }
        prompts[index] = trimmed
        save()
    }

    func remove(at offsets: IndexSet) {
        prompts.remove(atOffsets: offsets)
        if prompts.isEmpty { prompts = SwipePrompts.paragraphs } // never leave the user with nothing
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        prompts.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func restoreDefaults() {
        prompts = SwipePrompts.paragraphs
        defaults.removeObject(forKey: Self.key)
    }

    private func save() {
        defaults.set(prompts, forKey: Self.key)
    }

    /// Words of a paragraph the swipe decoder can never produce — they are
    /// not in the 40K swipe list — so a miss on them is not the decoder's.
    /// Parses the list on first use (~190 ms), cached by GestureDecoder.
    nonisolated(unsafe) private static var vocabularyCache: Set<String>?
    static func unswipeableWords(in paragraph: String) -> [String] {
        if vocabularyCache == nil {
            vocabularyCache = Set((GestureDecoder.bundledEntries() ?? []).map(\.word))
        }
        guard let vocabulary = vocabularyCache, !vocabulary.isEmpty else { return [] }
        var seen: Set<String> = []
        return SwipeSession.words(of: paragraph).filter { word in
            guard !vocabulary.contains(word), !seen.contains(word) else { return false }
            seen.insert(word)
            return true
        }
    }
}
