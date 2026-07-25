import SwiftUI

/// Personal dictionary: words the keyboard should know, suggest, and never
/// autocorrect away (names, brands, slang) — plus the words banished from
/// suggestions, on a separate tab so a long personal list never buries them.
struct MyWordsView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case added, removed
        var id: Self { self }
        var title: String {
            switch self {
            case .added: "Нэмсэн"
            case .removed: "Хассан"
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    @State private var newWord = ""
    @State private var tab: Tab = .added

    var body: some View {
        List {
            Section {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { option in
                        Text("\(option.title) (\(count(of: option)))").tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            switch tab {
            case .added: addedSections
            case .removed: removedSection
            }
        }
        .navigationTitle("Миний үгс")
    }

    private func count(of tab: Tab) -> Int {
        switch tab {
        case .added: model.words.count
        case .removed: model.excludedWords.count
        }
    }

    @ViewBuilder private var addedSections: some View {
        Section {
            HStack {
                TextField("Шинэ үг", text: $newWord)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(add)
                Button("Нэмэх", action: add)
                    .disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } footer: {
            Text("Нэр, брэнд, хэллэг зэрэг үгсээ нэмбэл гар таныг засахгүй, харин санал болгоно.")
        }

        Section {
            if model.words.isEmpty {
                Text("Одоогоор үг нэмээгүй.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.words, id: \.self) { word in
                Text(word)
            }
            .onDelete { indices in
                for index in indices { model.removeWord(model.words[index]) }
            }
        }
    }

    @ViewBuilder private var removedSection: some View {
        Section {
            if model.excludedWords.isEmpty {
                Text("Одоогоор үг хасаагүй.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.excludedWords, id: \.self) { word in
                Text(word)
            }
            .onDelete { indices in
                for index in indices {
                    model.restoreExcludedWord(model.excludedWords[index])
                }
            }
        } footer: {
            Text("Гар дээр саналыг удаан дарж хассан үгс. Устгавал дахин санал болгоно.")
        }
    }

    private func add() {
        model.addWord(newWord)
        newWord = ""
    }
}
