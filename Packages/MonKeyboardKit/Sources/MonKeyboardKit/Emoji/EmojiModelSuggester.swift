import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// SPIKE (docs/EMOJI.md §5, option B): Apple's on-device model picks emoji for a
/// description. Open questions this exists to answer on the owner's phone:
/// whether a keyboard extension may use the model at all, how it copes with
/// Mongolian (not among Apple Intelligence's languages), and how slow it is.
/// Everything it returns is filtered to the catalog, so only official emoji
/// can come out of it.
public final class EmojiModelSuggester: @unchecked Sendable {

    private let allowed: Set<String>

    public init(catalog: EmojiCatalog) {
        allowed = Set(catalog.sections.flatMap(\.emoji))
    }

    /// One line for the diagnostics overlay: is the model usable here, and
    /// if not, why.
    public static var status: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = SystemLanguageModel.default
            let mongolian = model.supportedLanguages.contains { $0.languageCode?.identifier == "mn" }
            return "AI \(model.availability) mn=\(mongolian)"
        }
        #endif
        return "AI: framework missing"
    }

    public var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    /// Load the model ahead of the first question (search mode opened).
    public func prewarm() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), isAvailable {
            session().prewarm()
        }
        #endif
    }

    /// Emoji for `description`, best first, official ones only. Throws the
    /// framework's error as is: the spike wants to see it.
    public func suggest(_ description: String) async throws -> [String] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let response = try await session().respond(
                to: "Description: \(description)",
                generating: EmojiPick.self
            )
            var seen = Set<String>()
            return response.content.emoji
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .compactMap { allowed.contains($0) ? $0 : (allowed.contains($0 + "\u{FE0F}") ? $0 + "\u{FE0F}" : nil) }
                .filter { seen.insert($0).inserted }
        }
        #endif
        return []
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, macOS 26.0, *)
    private func session() -> LanguageModelSession {
        LanguageModelSession(instructions: """
            You pick emoji for a keyboard's emoji search. The user describes \
            a feeling, situation or thing, often in Mongolian (Cyrillic \
            script). Answer with the emoji that fit the description best, \
            most fitting first. Use only standard Unicode emoji.
            """)
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct EmojiPick {
    @Guide(description: "Up to 8 single emoji that best match the description, best first")
    var emoji: [String]
}
#endif
