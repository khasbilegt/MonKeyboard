import Foundation
#if canImport(CoreText)
import CoreText
#endif

/// The emoji keyboard's sections, in the native iOS keyboard's own order.
///
/// Apple publishes no ordering, so `emoji-order.txt` is dumped from iOS's
/// private EmojiFoundation framework by `tools/emoji/dump-apple-order.swift`
/// (run inside the simulator) and checked against device recordings. Every
/// entry is an official Unicode emoji, spelled the way Apple spells it.
public struct EmojiCatalog: Sendable {

    public enum Category: String, CaseIterable, Sendable {
        case recents, people, nature, food, activity, travel, objects, symbols, flags
    }

    public struct Section: Sendable, Equatable {
        public let category: Category
        public let emoji: [String]
    }

    /// Category sections in keyboard order, recents excluded: those are the
    /// user's (`EmojiRecents`).
    public let sections: [Section]
    /// What iOS shows as recents before anything has been used.
    public let defaultRecents: [String]

    public init(sections: [Section], defaultRecents: [String]) {
        self.sections = sections
        self.defaultRecents = defaultRecents
    }

    /// Parse the resource format: `@name` lines, each followed by one line of
    /// space-separated emoji. Unknown section names are skipped, so a newer
    /// dump with an extra section does not break an older reader.
    public init(parsing text: String) {
        var sections: [Section] = []
        var defaults: [String] = []
        var pending: String?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("@") {
                pending = String(line.dropFirst())
                continue
            }
            guard let name = pending else { continue }
            pending = nil
            let list = line.split(separator: " ").map(String.init)
            if name == "defaultRecents" {
                defaults = list
            } else if let category = Category(rawValue: name), category != .recents {
                sections.append(Section(category: category, emoji: list))
            }
        }
        self.init(sections: sections, defaultRecents: defaults)
    }

    /// The bundled catalog, parsed once.
    public static let bundled: EmojiCatalog = {
        guard let url = Bundle.module.url(forResource: "emoji-order", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return EmojiCatalog(sections: [], defaultRecents: [])
        }
        return EmojiCatalog(parsing: text)
    }()

    /// The same catalog without the emoji this OS cannot draw. The resource
    /// follows the newest iOS; an older one would show tofu for the latest
    /// emoji, so those are dropped (iOS itself simply doesn't offer them).
    public func drawable() -> EmojiCatalog {
        let keep: (String) -> Bool = { Self.isDrawable($0) }
        return EmojiCatalog(
            sections: sections.map { Section(category: $0.category, emoji: $0.emoji.filter(keep)) },
            defaultRecents: defaultRecents.filter(keep)
        )
    }

    /// Whether the system emoji font renders `emoji` as one glyph. An unknown
    /// single emoji falls back to another font; an unknown ZWJ sequence
    /// splits into its parts (several glyphs).
    public static func isDrawable(_ emoji: String) -> Bool {
        #if canImport(CoreText)
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 32, nil)
        let attributed = NSAttributedString(
            string: emoji, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], runs.count == 1 else { return false }
        let run = runs[0]
        guard CTRunGetGlyphCount(run) == 1 else { return false }
        let attributes = CTRunGetAttributes(run) as NSDictionary
        let runFont = attributes[kCTFontAttributeName as String] as! CTFont // swiftlint:disable:this force_cast
        let name = CTFontCopyPostScriptName(runFont) as String
        var glyph = CGGlyph(0)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &glyph)
        return name == "AppleColorEmoji" && glyph != 0
        #else
        return true
        #endif
    }
}
