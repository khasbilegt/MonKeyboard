import SwiftUI
import MonKeyboardKit

/// The Mongolian search keywords per emoji (Тохиргоо → Эможи → Эможи
/// түлхүүр үг), like the Latin letter mapping: one row per emoji whose
/// comma-separated field starts as its Unicode keywords (the defaults) and
/// may be added to or trimmed. Saved to the shared defaults on every edit;
/// the keyboard picks them up on its next appearance.
struct EmojiKeywordsView: View {
    @State private var user = EmojiUserKeywords.load(from: AppGroup.sharedDefaults)
    @State private var drafts: [String: String] = [:]
    @State private var query = ""
    @State private var confirmingReset = false
    /// The row being edited. Cleared to put the keyboard away (owner, build
    /// 156: it was hard to dismiss).
    @FocusState private var editing: String?
    /// The emoji the user changed, taken when the screen opens. Not live: a
    /// row being typed into must not jump into this section mid-edit.
    @State private var mine: [String] = []

    private static let catalog = EmojiCatalog.bundled.drawable()
    /// Unicode keywords only: finding the row to edit shouldn't depend on
    /// the edits being made.
    private static let search = EmojiSearch.bundled(catalog: catalog)
    private static let all = catalog.sections.flatMap(\.emoji)

    private var rows: [String] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return Self.all }
        // The keyboard's own search, plus the user's keywords and the
        // emoji itself (pasting 🙏 finds 🙏).
        let lower = trimmed.lowercased()
        var found = Self.all.filter {
            $0 == trimmed || (user.overrides[$0] ?? []).contains { $0.contains(lower) }
        }
        for emoji in Self.search.search(trimmed, limit: 200) where !found.contains(emoji) {
            found.append(emoji)
        }
        return found
    }

    var body: some View {
        List {
            if query.isEmpty, !mine.isEmpty {
                Section("Өөрчилсөн") {
                    ForEach(mine, id: \.self, content: row)
                }
            }
            Section {
                ForEach(rows, id: \.self, content: row)
            } header: {
                Text(query.isEmpty ? "Бүх эможи" : "Хайлтын үр дүн")
            } footer: {
                Text("Талбар бүрт Юникодын анхны түлхүүр үгс бичигдсэн байна. "
                     + "Таслалаар тусгаарлан өөрийн үгээ нэмж (жишээ нь 🙏: баярлалаа), "
                     + "хэрэггүйг нь устгаж болно. Нэмсэн үг тань эможи хайлтад "
                     + "түрүүлж гарна. Гар эдгээрийг уншихад Full Access шаардлагатай.")
            }
            if !user.isEmpty {
                Section {
                    Button("Тохиргоог буцаах", role: .destructive) {
                        confirmingReset = true
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Эможи хайх")
        // Scrolling the list puts the keyboard away; so does return.
        .scrollDismissesKeyboard(.immediately)
        // The user's emoji first, in catalog order: the ones they come back to.
        .onAppear { mine = Self.all.filter(user.isChanged) }
        .navigationTitle("Эможи түлхүүр үг")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Бүх эможиг Юникодын анхны түлхүүр үг рүү буцаах уу?",
                            isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Тохиргоог буцаах", role: .destructive) {
                user = EmojiUserKeywords()
                drafts = [:]
                mine = []
                user.save(to: AppGroup.sharedDefaults)
            }
        }
    }

    private func row(_ emoji: String) -> some View {
        HStack(spacing: 12) {
            Text(emoji)
                .font(.system(size: 34))
                .frame(width: 44)
            TextField("түлхүүр үг", text: binding(for: emoji), axis: .vertical)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($editing, equals: emoji)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("emoji-keywords-\(emoji)")
        .swipeActions {
            if user.isChanged(emoji) {
                Button("Анхны") {
                    user.reset(emoji)
                    drafts[emoji] = nil
                    user.save(to: AppGroup.sharedDefaults)
                }
            }
        }
    }

    private func binding(for emoji: String) -> Binding<String> {
        Binding(
            get: { drafts[emoji] ?? user.text(for: emoji, defaults: Self.search.defaultKeywords(of: emoji)) },
            set: { typed in
                // The field wraps, but return means done, not a new line.
                // The field shows what it was given until the next update,
                // so the cleaned text is written back on the next turn.
                let text = typed.replacingOccurrences(of: "\n", with: "")
                if text != typed {
                    editing = nil
                    drafts[emoji] = typed
                    DispatchQueue.main.async { drafts[emoji] = text }
                } else {
                    drafts[emoji] = text
                }
                user.setText(text, for: emoji, defaults: Self.search.defaultKeywords(of: emoji))
                user.save(to: AppGroup.sharedDefaults)
            }
        )
    }
}

#Preview {
    NavigationStack { EmojiKeywordsView() }
}
