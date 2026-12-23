import MonKeyboardKit
import SwiftUI
import UniformTypeIdentifiers

/// The Толь бичиг tab: the words the keyboard should know (names, brands,
/// slang — suggested, never autocorrected away), text shortcuts, and the
/// words banished from suggestions. Each list can be added to and shared.
struct DictionaryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var adding: DictionarySection?

    var body: some View {
        List {
            Section {
                Picker("", selection: $model.dictionarySection) {
                    ForEach(DictionarySection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            switch model.dictionarySection {
            case .words: wordsSection
            case .shortcuts: shortcutsSection
            case .removed: removedSection
            }
        }
        .navigationTitle("Толь бичиг")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Хайх")
        .toolbar {
            // The same two buttons on every list, so they never move.
            if let store = model.store {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: DictionaryFile(store: store, shortcuts: model.dictionarySection == .shortcuts),
                              preview: SharePreview(shareTitle)) {
                        Label("Хуваалцах", systemImage: "square.and.arrow.up")
                    }
                    .disabled(nothingToShare)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Нэмэх", systemImage: "plus") { adding = model.dictionarySection }
            }
        }
        .sheet(item: $adding) { section in
            Group {
                switch section {
                case .words: AddWordSheet(removing: false)
                case .shortcuts: AddShortcutSheet()
                case .removed: AddWordSheet(removing: true)
                }
            }
            .presentationDetents([.medium])
        }
        .onAppear { model.refresh() }
    }

    private var shareTitle: String {
        model.dictionarySection == .shortcuts ? "Товчлолууд" : "Нэмсэн ба хассан үгс"
    }

    /// Added and removed words are shared together, so either will do.
    private var nothingToShare: Bool {
        model.dictionarySection == .shortcuts
            ? model.shortcuts.isEmpty
            : model.words.isEmpty && model.excludedWords.isEmpty
    }

    private func matches(_ text: String) -> Bool {
        query.isEmpty || text.localizedCaseInsensitiveContains(query)
    }

    @ViewBuilder private var wordsSection: some View {
        let words = model.words.filter(matches)
        Section {
            if model.words.isEmpty {
                empty("Одоогоор үг нэмээгүй.")
            }
            ForEach(words, id: \.self) { Text($0) }
                .onDelete { indices in
                    for index in indices { model.removeWord(words[index]) }
                }
        } footer: {
            Text("Нэр, брэнд, хэллэг зэрэг үгсээ нэмбэл гар таныг засахгүй, харин санал болгоно.")
        }
    }

    @ViewBuilder private var shortcutsSection: some View {
        let shortcuts = model.shortcuts.filter { matches($0.trigger) || matches($0.expansion) }
        Section {
            if model.shortcuts.isEmpty {
                empty("Одоогоор товчлол нэмээгүй.")
            }
            ForEach(shortcuts, id: \.trigger) { shortcut in
                HStack {
                    Text(shortcut.trigger).fontWeight(.medium)
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(shortcut.expansion)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .onDelete { indices in
                for index in indices { model.removeShortcut(shortcuts[index].trigger) }
            }
        } footer: {
            Text("Товчлолоо бичээд зай дарахад бүтэн бичвэрээр солигдоно.")
        }
    }

    @ViewBuilder private var removedSection: some View {
        let removed = model.excludedWords.filter(matches)
        Section {
            if model.excludedWords.isEmpty {
                empty("Одоогоор үг хасаагүй.")
            }
            ForEach(removed, id: \.self) { word in
                Text(word)
                    .swipeActions {
                        Button("Сэргээх", systemImage: "arrow.uturn.backward") {
                            model.restoreExcludedWord(word)
                        }
                        .tint(.blue)
                    }
            }
        } footer: {
            Text("Гар эдгээр үгийг санал болгохгүй. Гар дээр саналыг удаан дарж эсвэл + товчоор "
                 + "үг хасна. Сэргээвэл дахин санал болгоно.")
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }
}

/// The shortcuts, or the added and removed words together (so the shipped
/// dictionary can learn from them), written when the share sheet asks.
struct DictionaryFile: Transferable {
    let store: UserStore
    let shortcuts: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .tabSeparatedText) { list in
            SentTransferredFile(try await list.write())
        }
    }

    @MainActor private func write() throws -> URL {
        try shortcuts ? store.writeShortcutList() : store.writeWordList()
    }
}

/// One word, to teach the keyboard or to keep it from suggesting.
private struct AddWordSheet: View {
    let removing: Bool
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var word = ""
    @FocusState private var focused: Bool

    private var trimmed: String { word.trimmingCharacters(in: .whitespaces) }
    /// Both lists hold single words; the store drops anything with a space.
    private var canAdd: Bool { !trimmed.isEmpty && !trimmed.contains(" ") }
    private var title: String { removing ? "Үг хасах" : "Шинэ үг" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(removing ? "Хасах үг" : "Шинэ үг", text: $word)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focused)
                        .onSubmit(add)
                } footer: {
                    Text(removing
                         ? "Гар энэ үгийг санал болгохгүй. Таны нэмсэн үг байвал «Үгс» жагсаалтаас хасагдана."
                         : "Нэр, брэнд, хэллэг зэрэг үгсээ нэмбэл гар таныг засахгүй, харин санал болгоно.")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Цуцлах", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(removing ? "Хасах" : "Нэмэх", systemImage: "checkmark", action: add)
                        .disabled(!canAdd)
                }
            }
            .onAppear { focused = true }
        }
    }

    private func add() {
        guard canAdd else { return }
        if removing { model.excludeWord(trimmed) } else { model.addWord(trimmed) }
        dismiss()
    }
}

private struct AddShortcutSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var trigger = ""
    @State private var expansion = ""
    @FocusState private var focused: Bool

    private var canAdd: Bool {
        !trigger.trimmingCharacters(in: .whitespaces).isEmpty
            && !expansion.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Товчлол") {
                        TextField("жиш: бб", text: $trigger)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focused)
                    }
                    LabeledContent("Бүтэн бичвэр") {
                        TextField("жиш: Баярлалаа", text: $expansion)
                            .autocorrectionDisabled()
                    }
                }
                if canAdd {
                    Section("Урьдчилан харах") {
                        HStack(spacing: 10) {
                            Text(trigger)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.fill.tertiary, in: .rect(cornerRadius: 8))
                            Text("+ зай")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").foregroundStyle(.tint)
                            Text(expansion).fontWeight(.semibold).lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("Шинэ товчлол")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Цуцлах", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Нэмэх", systemImage: "checkmark") {
                        model.setShortcut(trigger: trigger, expansion: expansion)
                        dismiss()
                    }
                    .disabled(!canAdd)
                }
            }
            .onAppear { focused = true }
        }
    }
}

#Preview {
    NavigationStack { DictionaryView() }
        .environmentObject(AppModel())
}
