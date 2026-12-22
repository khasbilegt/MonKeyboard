import MonKeyboardKit
import SwiftUI
import UniformTypeIdentifiers

/// The Толь бичиг tab: the words the keyboard should know (names, brands,
/// slang — suggested, never autocorrected away), text shortcuts, and the
/// words banished from suggestions, so an accidental removal can be undone.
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
            if model.dictionarySection != .shortcuts, let store = model.store,
               !(model.words.isEmpty && model.excludedWords.isEmpty) {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: WordListFile(store: store),
                              preview: SharePreview("Нэмсэн ба хассан үгс")) {
                        Label("Хуваалцах", systemImage: "square.and.arrow.up")
                    }
                }
            }
            if model.dictionarySection != .removed {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Нэмэх", systemImage: "plus") { adding = model.dictionarySection }
                }
            }
        }
        .sheet(item: $adding) { section in
            Group {
                if section == .shortcuts { AddShortcutSheet() } else { AddWordSheet() }
            }
            .presentationDetents([.medium])
        }
        .onAppear { model.refresh() }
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
            Text("Гар дээр саналыг удаан дарж хассан үгс. Сэргээвэл дахин санал болгоно.")
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }
}

/// Added and removed words in one file, written when the share sheet asks for
/// it. Shared so the shipped dictionary can learn from them.
struct WordListFile: Transferable {
    let store: UserStore

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .tabSeparatedText) { list in
            SentTransferredFile(try await list.write())
        }
    }

    @MainActor private func write() throws -> URL { try store.writeWordList() }
}

private struct AddWordSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var word = ""
    @FocusState private var focused: Bool

    private var trimmed: String { word.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Шинэ үг", text: $word)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focused)
                        .onSubmit(add)
                } footer: {
                    Text("Нэр, брэнд, хэллэг зэрэг үгсээ нэмбэл гар таныг засахгүй, харин санал болгоно.")
                }
            }
            .navigationTitle("Шинэ үг")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Цуцлах", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Нэмэх", systemImage: "checkmark", action: add)
                        .disabled(trimmed.isEmpty)
                }
            }
            .onAppear { focused = true }
        }
    }

    private func add() {
        guard !trimmed.isEmpty else { return }
        model.addWord(trimmed)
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
