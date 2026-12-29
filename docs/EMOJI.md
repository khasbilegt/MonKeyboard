# Emoji

The emoji key, panel and search are laid out like the iOS 26 emoji keyboard.
Figures were measured from iPhone 15 Pro screenshots, 393 pt wide.

## The key

Left of the space bar on all three layers. The row is `123 · ☺ · space · return`
at 42 · 42 · 186.7 · 90.3 pt. With a home button the globe comes first. Fields
that take no emoji (URLs, email addresses, ASCII only) leave the key out, as iOS
does.

## The panel

`EmojiPanelView`, 317 pt high: 74 more than four whole rows of letters, and the
same in search, so the height changes once on the way in and once on the way
out. (The letters stand 239 where their last row is cut:
[KEY-MEASUREMENTS.md](KEY-MEASUREMENTS.md).)

- Search field: y 10, 40 high, full width.
- Grid: 4 rows, pitch 54.2 pt, filled column by column, in one horizontal scroll
  through every section with a gap between them.
- Category bar: line icons. A tap jumps to the section. Dragging along it scrubs
  through the list and ticks once per icon.
- Scrolling the grid never vibrates: every swipe starts on some emoji. A tap ticks
  when the finger lifts.
- `АБВ` returns to the letters. Delete removes a whole emoji.

**Recents** come first: the 30 used most, where recent use counts more
(`EmojiRecents`). They work without Full Access. A new user sees Apple's starter
set.

Not there: skin tones, Genmoji, and emoji in the suggestion bar.

## Which emoji, in which order

Apple publishes no order, so `tools/emoji/dump-apple-order.swift` asks the
simulator's private EmojiFoundation framework for each category. The keyboard
itself uses no private API: the result is a text file, `emoji-order.txt`. The
iOS 26.5 list has 1,873 emoji, all official Unicode ones in Apple's spelling, and
matches the system keyboard position by position.

Emoji the phone's iOS cannot draw are left out (`EmojiCatalog.drawable`). Run the
dump again when an iOS version brings new ones.

## Search

An extension cannot type into its own text field, so the field is a buffer of our
own (`EmojiSearchInput`) that the letter keys write to. Results appear in a strip
above it and go into the app's text; the query stays, so several can be picked.
With no match the strip shows recents.

`EmojiSearch` works offline, over the Unicode CLDR keywords in Mongolian and
English (`tools/emoji/gen-emoji-keywords.py`):

- Every word of the query is matched against every keyword, and the best matches
  are added up. A description works too: «маргааш төрсөн өдөр чинь» finds 🎂.
- Words that share a long enough stem match: `инээж` finds `инээх`.
- Latin input is read as Cyrillic: `gal` finds 🔥.
- Recently used emoji rank higher.

CLDR is thin on everyday Mongolian: 🙏 has no «баярлалаа». Users can edit the
keywords of any emoji in Тохиргоо → Эможи түлхүүр үг (`EmojiUserKeywords`).

## Tried and dropped: Apple's on-device model

A keyboard extension can use the Foundation Models framework, and on an iPhone 15
Pro it answered in 475–834 ms. Mongolian is not among its languages, though, and
the answers were mostly wrong:

- «маргааш төрсөн өдөр чинь баяр хүргэе» → 😮😢
- «ядарч байна унтмаар байна» → 😢
- «хоол идмээр байна» → 😟

The keyword search did better on the same descriptions. A cloud model was ruled
out: nothing typed leaves the phone.
