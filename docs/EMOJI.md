# Emoji — plan (decisions agreed 2026-11-03; design v2 measured, awaiting approval)

Branch `emoji`, worktree `~/Developer/MonKeyboard-emoji`. Nothing goes to
TestFlight until the MVP below is agreed and tested on a local device build.
Design mock: `docs/emoji-mock.html`.

## 1. Entry point — the emoji key

Same place as the iOS keyboard: **left of the space bar**.

| Device | Bottom row today | Bottom row with emoji |
|---|---|---|
| Face ID (globe drawn by iOS below the keys) | `123 · space · return` | `123 · 😊 · space · return` |
| Home-button (`needsInputModeSwitchKey`) | `123 · 🌐 · space · return` | `123 · 🌐 · 😊 · space · return` |

- On all three layers (letters, 123, #+=), not on the numpad.
- Widths measured against the system keyboard from screenshots, the same
  way the key geometry was done (`4338bc4`). They shouldn't be eyeballed.
- Icon: a **line smiley icon, not an emoji** (owner). iOS draws it 19 pt, centred. We use the SF Symbol closest to it, matched on the simulator.
- Widths measured from iOS: `123 · ☺ · space · return` = 42 · 42 · 186.7 · 90.3 pt, gap 6.3, side 6.7. Our 6.5 side inset already matches.
- Fields where emoji make no sense (`.numberPad`, `.decimalPad`, `.URL`,
  `.emailAddress`, `.asciiCapable*`) hide the key, as iOS does.

## 2. The emoji panel

Tapping ☺ swaps the keys for the panel. Measured: iOS makes the emoji panel 60 pt **taller** than its letter keyboard (316.7 pt). We use **317 pt** for both the panel and search mode, which is +74 over our 243 pt keyboard (corrected 2026-11-03: an earlier draft said +38 over 279, a miscount of our own height). The height changes once on entering emoji and once on leaving; there is no jump between the panel and search.

Measured geometry, also in the mock:
- search field: y 10, h 40, full width (no Genmoji)
- grid: 7 × 4, pitch 54.2, glyph ~35 pt, first centre (34.2, 85.3)
- category bar: centre y 292.8, selected = 30 pt circle
- no section titles (iOS 26 shows none)

```
┌──────────────────────────────────────────┐
│ 🔍 Эможи хайх эсвэл тайлбарлах           │  search field (tap → search mode)
│ СҮҮЛД АШИГЛАСАН                          │  section title
│ 😂 ❤️ 🙏 😭 🔥 👍 😊 🥰 …  ← scrolls →   │  grid: 5 rows, horizontal scroll
│ …                                        │
│ АБВ  (clock face dog apple ball car bulb heart flag)  ⌫ │  line icons
└──────────────────────────────────────────┘
```

- Behaviour seen in the owner's screen recording (2026-11-03):
  - **One continuous horizontal scroll** through every section: recents, then smileys and so on. There is a small gap between sections.
  - **The grid fills by column**: top to bottom, then the next column (😇🙂🙃😉 make up the first column).
  - Tapping a category icon jumps to its section.
  - While you scroll, the category highlight is a capsule that stretches from icon to icon.
  - **Haptic tick only when scrubbing the category bar**, once per section (owner, build 143: grid scrolling never vibrates; emoji taps tick on lift). Scrolling across a section
    boundary, in either direction, plays one light tap, at the same moment
    the category highlight moves to the next icon. It fires once per crossing
    and doesn't repeat while you hover near a boundary. Taps on a category
    icon don't tick (to confirm on device). It reuses `KeyboardView`'s
    existing impact generator and `playsHaptics` switch, so it follows the
    keyboard's haptics setting and Full Access, like key taps do.
- **Recents** come first: the 30 most used, ranked by use count and how
  recent the use was. Stored in the extension's own defaults, so they work
  **without Full Access**.
- Skin tones: **not in the MVP**. Default yellow only. Long-press tones come later.
- ⌫ deletes a whole emoji, not half a surrogate pair. `deleteBackward` on
  the proxy already does this, but it needs a test.
- `АБВ` returns to the layer you came from.

## 3. "Official emoji only"

- The table is **generated at build time** from Unicode's `emoji-test.txt`.
  It keeps only *fully-qualified* sequences and drops components (lone skin
  tones, hair pieces, lone regional letters).
- It is capped at the Emoji version iOS 26 renders (16.0). A one-time
  runtime check against Apple Color Emoji then hides anything the OS on the
  phone can't draw, so you never see tofu boxes. The check result is cached.
- **Order and placement match the native iOS keyboard** (owner). Apple
  publishes no official ordering, so we use Apple's own ordering, **SOLVED
  2026-11-03**.
  - `tools/emoji/dump-apple-order.swift` asks the private EmojiFoundation
    framework (`EMFEmojiCategory categoryWithIdentifier:` +
    `emojiTokensForLocaleData:`) for each keyboard category.
  - Run inside the iOS 26.5 simulator (`simctl spawn`), it returns exactly
    the macOS 26 result.
  - Output: `tools/emoji/apple-order-ios26.5.txt` (1,873 emoji). Recents 0,
    People 482, Nature 218, Food 130, Activity 123, Travel 131, Objects 227,
    Symbols 302, Flags 260. Flags are sorted by English country name.
  - **Verified against the owner's screen recording**: the smileys, activity,
    objects ×2 and symbols frames match emoji for emoji, including column
    positions. Each section starts at a new column, and the grid fills
    column-major in 4 rows.
  - All 1,873 are official Unicode emoji (emoji-test.txt, latest = 17.0).
    1,827 match exactly. 46 are Apple's spelling with an extra U+FE0F on a
    character that is already an emoji (⭐️ ⚡️ ☕️ …), so we keep Apple's
    spelling.
  - Apple's `PrepopulatedEmoji` list (30 emoji: 😂❤️😍😒👌☺️😊…) is what
    iOS shows as recents for a new user. We use it the same way.
  - Re-run the dump when a new iOS ships new emoji. Emoji 17.0 items (🫩 🫪 …)
    are hidden at runtime on iOS versions that can't draw them.

  Categories: Smileys & People, Animals & Nature, Food & Drink, Activity,
  Travel & Places, Objects, Symbols, Flags.
- Flags include 🇲🇳.

## 4. Search

Tapping the search field turns on **search mode**, the iOS 26 layout:

```
┌──────────────────────────────────────────┐
│ 🔥 🚒 🧯 ❤️‍🔥 🌶 🕯 …    ← results strip →  │  updates on every key
│ 🔍 гал█                            ✕     │  our own text buffer
│  ф ц у ж э н г ш ү з к е                 │  our letter keys type into
│  …                                       │  the field, NOT the host app
│ 123      space                   ⌫/↵     │
└──────────────────────────────────────────┘
```

- A keyboard extension can't use itself to type into its own text field, so
  the field is our own buffer. Keys are routed to the buffer instead of the
  `textDocumentProxy`. Tapping a result inserts it into the host app, and
  the query stays so you can pick more. ✕ returns to the panel.
- **No match → the strip shows recents** (owner). iOS shows "Create New Emoji" there; we have no Genmoji.
- Search-mode geometry from iOS: field y 17 · strip centre y 82.7, pitch 56, glyph ~38 · keys start at y 112. Our 4 rows end exactly at 317.
- The return key becomes a blue ✓, which goes back to the panel, as does ✕.
- The keyboard uses the current input mode. In Latin mode, the existing
  Latin→Cyrillic transliteration means `gal` finds 🔥.

### Search index (offline, private, no Full Access)

1. **Unicode CLDR Mongolian keywords.** Verified to exist: 1,975 entries,
   e.g. 🔥 «гал», 🐎 «морь, уралдаан», 😂 «инээх, нулимс…».
2. **CLDR English keywords**, so `fire` and `love` also work.
3. **Our Mongolian stemmer.** It reuses the CaseGrammar / stem+suffix code,
   so inflected forms match (`инээж`, `инээсэн` → `инээх`).
4. **Enriched Mongolian keywords and phrases.** CLDR is thin on everyday
   words (🙏 has no «баярлалаа», 🎂 has no «төрсөн өдөр»). We generate 10–20
   colloquial Mongolian keywords per emoji **once, offline**, with an LLM,
   then review them and ship them as a resource file (~300 KB).

Ranking = match quality (exact > stem > prefix) × emoji popularity (Unicode
frequency data) × your personal recents boost.

## 5. "Describe it and get suggestions" — options

You type a description, e.g. «маргааш төрсөн өдөр чинь баяр хүргэе», and get
🎂 🎉 🥳 🎁.

| Option | How | Quality | Cost / risk |
|---|---|---|---|
| **A. Enriched keyword search** (recommended for MVP) | Every word of the description is stemmed and scored against the index in §4.4. The best total score wins. | Good for everyday phrases | Offline, instant, private, works without Full Access |
| **B. Apple on-device model** (Foundation Models, iOS 26) | The model picks from our candidate list | Potentially better | **Unknown** whether it runs inside a keyboard extension. Only on Apple Intelligence phones (your 15 Pro qualifies). Apple Intelligence doesn't officially support Mongolian. Needs a ~1-day spike to find out. |
| **C. Cloud model** (Claude via our own backend) | Only the search query is sent | Best | Needs Full Access and network, a privacy policy change, a backend, per-query cost, and a keyboard that sends text off-device (sensitive for trust) |

**Outcome of the B spike (builds 153–154, 2026-11-03): rejected, removed.**
On the owner's iPhone 15 Pro, a keyboard extension *can* use the on-device
model: it was available and answered in 475–834 ms. But the quality for
Mongolian descriptions was poor. The model has 23 languages and Mongolian
is not one of them, and it returned one or two mostly wrong emoji:
- «маргааш төрсөн өдөр чинь баяр хүргэе» → 😮😢
- «ядарч байна унтмаар байна» → 😢
- «хоол идмээр байна» → 😟

The offline search (A) gave the useful results (🎂, 🍲 🍱). The owner
said "AI is not helpful here". Don't re-propose it unless Apple adds
Mongolian. The spike is commit "SPIKE: on-device model suggestions"
(reverted), if it's ever needed again.

**Recommendation (original):** ship **A** in the MVP and run **B** as a parallel spike.
If B works inside the extension, it becomes a re-ranker for long
descriptions in a later version. **C** is deferred, and could at most be an
explicit opt-in.

## 6. Engineering notes

- **Memory:** the extension has been seen at ~80 MB, and Apple Color Emoji
  glyphs are expensive. To stay under it:
  - the grid is a `UICollectionView` that reuses cells
  - the index loads lazily when the panel opens and is released when it closes
  - glyph caches are trimmed when the panel closes
  - memory is measured on device before and after.
- **Code layout:**
  - `MonKeyboardKit/Emoji/` holds `EmojiCatalog` (generated table),
    `EmojiSearch` (index and ranking), `EmojiRecents`.
  - `UI/EmojiPanelView`, `UI/EmojiSearchView`.
  - New `Key.Action.emoji` and `KeyboardView` mode `.emoji` / `.emojiSearch`.
- **Generator:** `tools/gen-emoji.*` turns emoji-test.txt and CLDR mn/en
  into a compact binary or TSV resource. Its inputs are pinned by version.

## 7. Testing (after plan approval)

1. Unit tests:
   - catalog (no components, no unqualified sequences, 🇲🇳 present)
   - search (stems, Latin input, multi-word descriptions)
   - recents (ordering, cap, persistence)
   - delete-a-whole-emoji
2. Keyboard Lab in the app for quick visual checks, plus simulator UI tests.
3. Golden description set: ~50 real Mongolian phrases → expected top 3.
   This measures option A, and B if the spike works.
4. **Local device build only** (LaunchAgent pipeline), announced as usual.
   TestFlight only after the MVP is agreed and you say ship.

## 8. Proposed MVP

- [x] Emoji key left of space, panel with categories and recents
- [x] Search mode with Mongolian, English and Latin-typed queries, and inflection matching
- [x] Description search via enriched keywords (option A)
- [ ] Skin-tone long-press (decided: yellow only in the MVP)
- [ ] Emoji suggestions in the suggestion bar while typing normally (agreed, the first thing after the MVP)
- [x] Settings: "clear recent emoji"
- [x] Apple on-device model: spiked and **rejected** (poor Mongolian quality) · Cloud: **ruled out**

## Decisions (owner, 2026-11-03)

1. Skin tones: yellow only in the MVP.
2. Emoji in the suggestion bar while typing: yes, after the MVP; DEFERRED by the owner (2026-11-03).
3. Search: offline only (option A) plus the Apple on-device model spike (B). No cloud.
4. Settings gets "clear recent emoji".
5. (screenshot review) The emoji key and the category bar use line icons, not emoji.
6. No Genmoji: no button, no "Create New Emoji".
7. Empty search results show recents.
8. Height 317 pt approved.
9. Order and placement must match native iOS, with continuous horizontal scroll between sections.
10. A haptic tick at the start of each section while scrolling.

Next: the owner sends screenshots of the iOS emoji keyboard. The panel,
search mode and emoji-key geometry get measured from them, and the mock is
updated before implementation starts.
