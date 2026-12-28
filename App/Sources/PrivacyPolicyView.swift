import SwiftUI

/// The privacy policy, from the same files GitHub shows: docs/PRIVACY.mn.md
/// and docs/PRIVACY.md. Draws only the Markdown those two use: headings,
/// bullets, and what `AttributedString` reads inside a line.
struct PrivacyPolicyView: View {
    private enum Language: String, CaseIterable {
        case mongolian = "PRIVACY.mn"
        case english = "PRIVACY"

        var title: String { self == .mongolian ? "Монгол" : "English" }
    }

    @State private var language = Language.mongolian

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Хэл", selection: $language) {
                    ForEach(Language.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 4)
                ForEach(Array(Self.blocks(of: language.rawValue).enumerated()), id: \.offset) { _, block in
                    row(block)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Нууцлалын бодлого")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func row(_ block: String) -> some View {
        if block.hasPrefix("## ") {
            Text(block.dropFirst(3))
                .font(.headline)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
        } else if block.hasPrefix("- ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").accessibilityHidden(true)
                Text(Self.inline(String(block.dropFirst(2))))
            }
            .font(.callout)
        } else {
            Text(Self.inline(block)).font(.callout)
        }
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }

    /// Paragraphs, headings and bullets, each with its wrapped lines joined.
    /// The title and the link to the other language are left out: the screen
    /// has its own.
    private static func blocks(of file: String) -> [String] {
        guard let url = Bundle.main.url(forResource: file, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var blocks: [String] = []
        var open = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if line.isEmpty || line.hasPrefix("# ") || line.hasPrefix("[") {
                open = false
            } else if line.hasPrefix("## ") || line.hasPrefix("- ") || !open {
                blocks.append(line)
                open = !line.hasPrefix("## ")
            } else {
                blocks[blocks.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            }
        }
        return blocks
    }
}

#Preview {
    NavigationStack { PrivacyPolicyView() }
}
