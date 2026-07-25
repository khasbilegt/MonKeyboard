import SwiftUI

/// Personal dictionary: words the keyboard should know, suggest, and never
/// autocorrect away (names, brands, slang).
struct MyWordsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var newWord = ""

    var body: some View {
        List {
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
                ForEach(model.words, id: \.self) { word in
                    Text(word)
                }
                .onDelete { indices in
                    for index in indices { model.removeWord(model.words[index]) }
                }
            } header: {
                if !model.words.isEmpty {
                    Text("\(model.words.count) үг")
                }
            }

            // Only appears once something has been banished, so the screen
            // stays as simple as before for everyone else.
            if !model.excludedWords.isEmpty {
                Section {
                    ForEach(model.excludedWords, id: \.self) { word in
                        Text(word)
                    }
                    .onDelete { indices in
                        for index in indices {
                            model.restoreExcludedWord(model.excludedWords[index])
                        }
                    }
                } header: {
                    Text("Хассан үгс")
                } footer: {
                    Text("Гар дээр саналыг удаан дарж хассан үгс. Устгавал дахин санал болгоно.")
                }
            }
        }
        .navigationTitle("Миний үгс")
    }

    private func add() {
        model.addWord(newWord)
        newWord = ""
    }
}
