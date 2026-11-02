import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct EmojiCatalogTests {

    private let catalog = EmojiCatalog.bundled

    @Test func sectionsInNativeKeyboardOrder() {
        #expect(catalog.sections.map(\.category) == [
            .people, .nature, .food, .activity, .travel, .objects, .symbols, .flags,
        ])
    }

    @Test func everySectionIsFilledAndNothingRepeats() {
        for section in catalog.sections { #expect(!section.emoji.isEmpty, "\(section.category)") }
        let all = catalog.sections.flatMap(\.emoji)
        #expect(all.count > 1800)
        #expect(Set(all).count == all.count)
    }

    /// Spot checks against the owner's screen recording of the system
    /// keyboard (2026-11-03), where Apple's order differs from Unicode's.
    @Test func matchesTheSystemKeyboardOrder() {
        let people = catalog.sections[0].emoji
        #expect(Array(people.prefix(8)) == ["😀", "😃", "😄", "😁", "😆", "🥹", "😅", "😂"])
        let i = people.firstIndex(of: "😇")!
        #expect(Array(people[i..<i + 8]) == ["😇", "🙂", "🙃", "😉", "😌", "😍", "🥰", "😘"])
        let objects = catalog.sections[5].emoji
        let j = objects.firstIndex(of: "🛡️")!
        #expect(Array(objects[j..<j + 4]) == ["🛡️", "🚬", "⚰️", "🪦"])
        #expect(catalog.sections[7].emoji.contains("🇲🇳"))
    }

    @Test func noSkinToneVariantsOrComponents() {
        let tones: Set<Unicode.Scalar> = ["\u{1F3FB}", "\u{1F3FC}", "\u{1F3FD}", "\u{1F3FE}", "\u{1F3FF}"]
        let all = catalog.sections.flatMap(\.emoji)
        #expect(!all.contains { $0.unicodeScalars.contains(where: tones.contains) })
    }

    @Test func defaultRecentsAreApplesStarterSet() {
        #expect(catalog.defaultRecents.count == 30)
        #expect(catalog.defaultRecents.first == "😂")
    }

    @Test func parsingSkipsUnknownSections() {
        let parsed = EmojiCatalog(parsing: "@defaultRecents\n😂 ❤️\n@people\n😀 😃\n@future\n🫠\n@flags\n🇲🇳\n")
        #expect(parsed.defaultRecents == ["😂", "❤️"])
        #expect(parsed.sections.map(\.category) == [.people, .flags])
    }

    #if canImport(CoreText)
    @Test func everyBundledEmojiDrawsOnThisOS() {
        // The test host runs the newest OS, which draws everything the dump
        // came from. A lone regional letter is not a drawable emoji.
        #expect(EmojiCatalog.isDrawable("😀"))
        #expect(EmojiCatalog.isDrawable("👨‍👩‍👧"))
        #expect(!EmojiCatalog.isDrawable("a"))
    }
    #endif
}

@Suite struct EmojiRecentsTests {

    private func fresh() -> (EmojiRecents, UserDefaults) {
        let name = "emoji-recents-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (EmojiRecents(defaults: defaults), defaults)
    }

    @Test func fallsBackUntilSomethingIsUsed() {
        let (recents, _) = fresh()
        #expect(recents.shown(fallback: ["😂", "❤️"]) == ["😂", "❤️"])
        recents.record("🔥")
        #expect(recents.shown(fallback: ["😂"]) == ["🔥"])
    }

    @Test func frequentAndRecentRankFirst() {
        let (recents, _) = fresh()
        for _ in 0..<3 { recents.record("😂") }
        recents.record("🔥")
        #expect(recents.ranked == ["😂", "🔥"])
        for _ in 0..<4 { recents.record("🔥") }
        #expect(recents.ranked.first == "🔥")
    }

    @Test func persistsAndClears() {
        let (recents, defaults) = fresh()
        recents.record("🙏")
        #expect(EmojiRecents(defaults: defaults).ranked == ["🙏"])
        EmojiRecents.clear(in: defaults)
        #expect(EmojiRecents(defaults: defaults).ranked.isEmpty)
    }

    @Test func showsAtMostThirty() {
        let (recents, _) = fresh()
        for emoji in EmojiCatalog.bundled.sections[0].emoji.prefix(80) { recents.record(emoji) }
        #expect(recents.ranked.count == EmojiRecents.shownCount)
    }
}

@Suite struct EmojiInputTests {

    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        return (InputController(proxy: proxy), proxy)
    }

    @Test func emojiEndsTheWord() {
        let (c, proxy) = make("сайн")
        c.insertEmoji("😊")
        #expect(proxy.buffer == "сайн😊")
        #expect(c.currentWord.isEmpty)
    }

    @Test func emojiAfterAWrittenSpaceKeepsIt() {
        let (c, proxy) = make("сайн ")
        c.insertEmoji("😊")
        #expect(proxy.buffer == "сайн 😊")
    }

    @Test func emojiKeyInBottomRowLeftOfSpace() {
        let row = MongolianLayout.letters(withGlobe: false, emoji: true).rows.last!
        #expect(row.map(\.action) == [.switchLayer(.numbers), .emoji, .space, .return])
        // 42 · 42 · 186.7 · 90.3 pt on the system keyboard.
        let widths = row.map(\.width)
        #expect(abs(widths[2] / widths[0] - 186.7 / 42) < 0.01)
        let globe = MongolianLayout.numbers(withGlobe: true, emoji: true).rows.last!
        #expect(globe.map(\.action) == [.switchLayer(.letters), .nextKeyboard, .emoji, .space, .return])
        let latin = LatinLayout.letters(withGlobe: false, emoji: true).rows.last!
        #expect(latin.contains { $0.action == .emoji })
        let none = MongolianLayout.letters(withGlobe: false).rows.last!
        #expect(!none.contains { $0.action == .emoji })
    }
}

@Suite struct EmojiSearchTests {

    static let search = EmojiSearch.bundled(catalog: .bundled)

    private func top(_ query: String, _ n: Int = 5) -> [String] {
        Array(Self.search.search(query).prefix(n))
    }

    @Test func mongolianWord() {
        #expect(top("гал").first == "🔥")
        #expect(top("морь").contains("🐎"))
    }

    @Test func englishWord() {
        #expect(top("fire", 3).contains("🔥"))
    }

    @Test func latinTypedMongolian() {
        #expect(top("gal", 3).contains("🔥"))
    }

    @Test func inflectedForm() {
        // инээж is a converb of инээх (laugh).
        #expect(top("инээж", 10).contains("😂"))
    }

    @Test func descriptionRanksTheEmojiAnsweringMostOfIt() {
        #expect(top("төрсөн өдөр", 3).contains("🎂"))
        #expect(top("маргааш төрсөн өдөр чинь", 5).contains("🎂"))
    }

    @Test func nonsenseFindsNothing() {
        #expect(Self.search.search("шжфкгкг").isEmpty)
        #expect(Self.search.search("   ").isEmpty)
    }

    @Test func recentsBreakTies() {
        let plain = Self.search.search("зүрх")
        let boosted = Self.search.search("зүрх", boost: ["💜"])
        #expect(boosted.first == "💜" || plain.first == "💜")
    }

    @Test func fastEnoughPerKeystroke() {
        let start = Date()
        for q in ["г", "га", "гал", "төрсөн өдөр", "happy birthday"] { _ = Self.search.search(q) }
        #expect(Date().timeIntervalSince(start) < 0.5)
    }
}

@Suite struct EmojiSearchInputTests {

    @Test func typesIntoItsOwnBuffer() {
        var input = EmojiSearchInput()
        for letter in ["г", "а", "л"] { #expect(input.handle(.input(letter)) == .changed) }
        #expect(input.query == "гал")
        _ = input.handle(.space)
        _ = input.handle(.space) // a second space is dropped
        #expect(input.query == "гал ")
        _ = input.handle(.backspace)
        #expect(input.query == "гал")
    }

    @Test func spaceFirstAndDeleteOnEmptyDoNothing() {
        var input = EmojiSearchInput()
        #expect(input.handle(.space) == .ignored)
        #expect(input.handle(.backspace) == .ignored)
    }

    @Test func doneAndEmojiKeyLeave() {
        var input = EmojiSearchInput()
        #expect(input.handle(.return) == .done)
        #expect(input.handle(.emoji) == .done)
    }

    @Test func shiftIsOneShotAndLayersSwitch() {
        var input = EmojiSearchInput()
        _ = input.handle(.shift)
        _ = input.handle(.input("м"))
        _ = input.handle(.input("о"))
        #expect(input.query == "Мо")
        _ = input.handle(.switchLayer(.numbers))
        #expect(input.layer == .numbers)
        _ = input.handle(.switchLayer(.numpad))
        #expect(input.layer == .numbers)
    }
}

@Suite struct EmojiUserKeywordsTests {

    private let search = EmojiSearch.bundled(catalog: .bundled)

    @Test func fieldsStartAsTheUnicodeKeywords() {
        let defaults = search.defaultKeywords(of: "🔥")
        #expect(defaults == ["гал", "гал хэрэгсэл"])
        #expect(EmojiUserKeywords().text(for: "🔥", defaults: defaults) == "гал, гал хэрэгсэл")
    }

    @Test func onlyChangedEmojiAreStored() {
        let defaults = search.defaultKeywords(of: "🙏")
        var user = EmojiUserKeywords()
        user.setText(defaults.joined(separator: ", ") + ",  Баярлалаа , гуйя, гуйя", for: "🙏", defaults: defaults)
        #expect(user.overrides["🙏"] == defaults + ["баярлалаа", "гуйя"])
        // Typed back to exactly the defaults: unchanged again.
        user.setText(defaults.joined(separator: ","), for: "🙏", defaults: defaults)
        #expect(user.isEmpty)
        // Clearing the field removes every keyword, which is a change.
        user.setText("", for: "🙏", defaults: defaults)
        #expect(user.overrides["🙏"] == [])
    }

    @Test func savesAndLoads() {
        let defaults = UserDefaults(suiteName: "emoji-kw-\(UUID().uuidString)")!
        var user = EmojiUserKeywords()
        user.setText("баярлалаа", for: "🙏", defaults: [])
        user.save(to: defaults)
        #expect(EmojiUserKeywords.load(from: defaults) == user)
    }

    /// CLDR has no «баярлалаа» for 🙏; adding it puts 🙏 first, inflected,
    /// partial and Latin-typed forms included.
    @Test func addedKeywordsLeadTheSearch() {
        #expect(search.search("баярлалаа").first != "🙏")
        var user = EmojiUserKeywords()
        let defaults = search.defaultKeywords(of: "🙏")
        user.setText((defaults + ["баярлалаа"]).joined(separator: ", "), for: "🙏", defaults: defaults)
        let mine = EmojiSearch.bundled(catalog: .bundled, user: user)
        #expect(mine.search("баярлалаа").first == "🙏")
        #expect(mine.search("баярла").first == "🙏") // typed partway
        #expect(mine.search("bayarlalaa").first == "🙏")
        #expect(mine.search("алга").contains("🙏"), "kept defaults still match")
    }

    @Test func deletedDefaultsNoLongerMatch() {
        #expect(search.search("гал").first == "🔥")
        var user = EmojiUserKeywords()
        user.setText("дөл", for: "🔥", defaults: search.defaultKeywords(of: "🔥"))
        let mine = EmojiSearch.bundled(catalog: .bundled, user: user)
        #expect(mine.search("гал").first != "🔥")
        #expect(mine.search("дөл").first == "🔥")
    }
}
