// Dumps the iOS emoji keyboard's own category order into MonKeyboardKit's
// `emoji-order.txt` resource.
//
// Apple publishes no emoji ordering. The keyboard's order lives in the private
// EmojiFoundation framework, which this asks directly: EMFEmojiCategory per
// keyboard category, then `emojiTokensForLocaleData:` for the list as the
// keyboard shows it (flags sorted by English name). It is run INSIDE the iOS
// simulator so the order is the iOS one, not the Mac's (they matched for
// iOS 26.5 / macOS 26).
//
// Re-run whenever a new iOS ships new emoji:
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
//     -target arm64-apple-ios26.0-simulator tools/emoji/dump-apple-order.swift -o /tmp/dump-emoji
//   xcrun simctl spawn booted /tmp/dump-emoji \
//     > Packages/MonKeyboardKit/Sources/MonKeyboardKit/Resources/emoji-order.txt
//
// Output format: `@<section>` lines, each followed by one line of
// space-separated emoji. `@defaultRecents` is Apple's PrepopulatedEmoji, what
// iOS shows as recents before any have been used.
import Foundation
import ObjectiveC

_ = dlopen("/System/Library/PrivateFrameworks/EmojiFoundation.framework/EmojiFoundation", RTLD_NOW)
let category = NSClassFromString("EMFEmojiCategory")! as AnyObject
let localeData = (NSClassFromString("EMFEmojiLocaleData")! as AnyObject)
    .perform(NSSelectorFromString("emojiLocaleDataWithLocaleIdentifier:"), with: "en")!
    .takeUnretainedValue()

func emit(_ name: String, _ list: [String]) {
    print("@\(name)")
    print(list.joined(separator: " "))
}

let prepopulated = category.perform(NSSelectorFromString("PrepopulatedEmoji"))?
    .takeUnretainedValue() as? [String] ?? []
emit("defaultRecents", prepopulated)

let names = [
    "EMFEmojiCategoryPeople": "people",
    "EMFEmojiCategoryNature": "nature",
    "EMFEmojiCategoryFoodAndDrink": "food",
    "EMFEmojiCategoryActivity": "activity",
    "EMFEmojiCategoryTravelAndPlaces": "travel",
    "EMFEmojiCategoryObjects": "objects",
    "EMFEmojiCategorySymbols": "symbols",
    "EMFEmojiCategoryFlags": "flags",
]
let ids = category.perform(NSSelectorFromString("categoryIdentifierList"))!
    .takeUnretainedValue() as! [String]
for id in ids {
    guard let name = names[id] else { continue } // Recents: per-user, empty here
    let section = category.perform(NSSelectorFromString("categoryWithIdentifier:"), with: id)!
        .takeUnretainedValue()
    let tokens = section.perform(NSSelectorFromString("emojiTokensForLocaleData:"), with: localeData)?
        .takeUnretainedValue() as? [AnyObject] ?? []
    emit(name, tokens.compactMap { $0.value(forKey: "string") as? String })
}
