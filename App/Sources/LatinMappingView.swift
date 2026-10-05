import SwiftUI
import MonKeyboardKit

/// The user's own Latin spellings for each Cyrillic letter (Тохиргоо →
/// Оролтын хувилбар → Латин үсгийн харгалзаа). Several spellings per letter,
/// comma-separated, the first being the one the keyboard renders unknown
/// words with. Saved to the shared defaults on every edit; the extension
/// picks the table up on its next appearance.
struct LatinMappingView: View {
    @State private var map = TransliterationMap.load(from: AppGroup.sharedDefaults)
    @State private var drafts: [String: String] = [:]

    var body: some View {
        List {
            Section {
                ForEach(TransliterationMap.alphabet, id: \.self) { letter in
                    HStack {
                        Text(letter.uppercased() + letter)
                            .font(.title3.monospaced())
                            .frame(width: 52, alignment: .leading)
                        TextField("latin", text: binding(for: letter))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Нэг үсгийг хэд хэдэн байдлаар бичиж болно (таслалаар тусгаарлана). "
                     + "Эхнийх нь толь бичигт байхгүй үгийг хувиргахад хэрэглэгдэнэ. "
                     + "Ижил латин үсгийг хэд хэдэн кирилл үсэгт өгч болно — аль нь "
                     + "болохыг толь бичиг шийднэ. «-» гэвэл тэр үсгийг латинаар "
                     + "бичихгүй орхиж болно гэсэн үг (болъё → bolyo).")
            }
            Section {
                Button("Анхны байдалд оруулах", role: .destructive) {
                    map = .default
                    drafts = [:]
                    map.save(to: AppGroup.sharedDefaults)
                }
            }
        }
        .navigationTitle("Латин үсгийн харгалзаа")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(for letter: String) -> Binding<String> {
        Binding(
            get: { drafts[letter] ?? (map.spellings[letter] ?? []).joined(separator: ", ") },
            set: { text in
                drafts[letter] = text
                map.setSpellings(text, for: letter)
                map.save(to: AppGroup.sharedDefaults)
            }
        )
    }
}

#Preview {
    NavigationStack { LatinMappingView() }
}
