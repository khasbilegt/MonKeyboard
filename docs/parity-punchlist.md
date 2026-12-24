# Parity punch list (device feedback round 4)

Collected from owner's device screenshots. STATUS: all 9 items landed in
the batch commit (M4h); verify on device.

1. **Font weights slightly too thin** (IMG_2384 system vs IMG_2385 ours):
   keycap letters — system reads a touch bolder than our SF light 20pt;
   likely regular (or light→regular between 19–20pt). SF Symbols icons
   (shift, backspace, return, globe) also slightly bolder on system —
   try `.medium` symbol weight or larger point size.

2. **Shift engaged state (dark mode)**: system keeps the key background
   unchanged (special gray) and only fills the icon (shift → shift.fill,
   white). Ours inverts the whole key to white with a black icon — that's
   the light-mode behavior only. Make the white-key inversion light-mode
   specific; dark mode fills the symbol only.

3. **Special-key pressed highlight must persist for the whole press**
   (IMG_2388-2391: system return/shift/backspace/space all stay lightened
   until finger lifts). Ours has the pressed fill but it gets wiped
   mid-press: key actions fired on touch-down (backspace, repeats) trigger
   onStateChange → renderKeys() → render() resets the background to the
   unpressed color while the finger is still down. Fix: KeyView keeps an
   isPressedVisual flag and render() honors it (keyColor(pressed:
   isPressedVisual)); space/return/shift same path.

4. **Space-bar cursor mode dims the whole keyboard** (IMG_2392): when the
   space long-press engages cursor mode, the system hides all key glyphs
   (blank keycaps, special keys included; globe/mic strip untouched) until
   the finger lifts. Ours currently keeps labels visible. Add a
   "cursor mode" render state on KeyboardView that hides all key
   labels/icons for the duration, restores on touch end.

5. **Suggestion pill lingers after tap** (IMG_2393: "тэр" keeps its pill
   after being tapped once; no autocorrect candidate is active, so no pill
   should be shown at rest). Press-highlight pill must appear only while
   the finger is down and clear on release — likely our restyle() bakes
   isHighlighted state during the tap window and never refreshes after.
   Also: haptic on suggestion tap (at press end), same tick as letters.

6. **Suggestion bar too tall** (IMG_2394 ours vs IMG_2395 system US): ours
   is 48pt with 17pt text; system bar is visibly shorter with smaller text
   sitting closer to the key rows. At implementation time: scan the
   full-size US-keyboard screenshot (IMG_2389) for exact bar height
   (keyboard top → row-1 top) and text size; expect ~40-42pt bar,
   ~16pt text. Adjust keyboardHeight accordingly.

7. **All key fills slightly too light in dark mode** (IMG_2398 ours vs
   IMG_2399 system) — letters AND specials (shift, backspace, space,
   return, 123). Measured from matched pair: system letter ≈ rgb(81) over
   bg 40 → alpha ≈ 0.19; ours renders ≈ rgb(99) → effective 0.28. Batch
   fix: letters → ~0.20, specials → ~0.16, pressed ~0.32; verify by
   re-sampling a Lab screenshot against IMG_2399 before shipping.

8. **Space-bar "МО" watermark mismatch** (IMG_2400 system vs IMG_2401
   ours): system's is smaller, dimmer, and anchored to the bottom-right
   corner; ours is larger, brighter, vertically centered. Fix: ~10pt,
   lower opacity (~0.28), bottom-right anchor with ~7pt inset.

9. **Light mode: ALL keys are white in iOS 26** (IMG_2402/2405/2406/2407,
   sampled): letters AND specials (shift/backspace/123/return/space) are
   rgb(255) at rest — the classic white/gray two-tone split is gone.
   Pressed state: gray ≈ rgb(205,206,207). Background blur ≈ rgb(230,231,232)
   (use for Lab light background). Cursor mode blanks glyphs in light too
   (IMG_2410). Fix keyColor(): light = white for everything, pressed →
   0.80-gray; drop the special-gray in light mode.

# Round 5: iOS 27 Liquid Glass, measured

Compared with the system Mongolian keyboard on the iOS 27 simulator, dark and
light measured separately, and checked against the owner's iPhone screenshots.
Rows 1-4, every key, all three layers. Points on a 393 pt wide iPhone;
heights are from the keycap's centre, up is negative.

| | System | Where it lives |
|---|---|---|
| Small letters | 24.5 pt, x-height -6.0 to 6.7 | `KeycapGlyph` |
| Capitals, digits, signs | 22 pt; signs use SF's raised (case-sensitive) forms | `KeycapGlyph` |
| `/ \ \| : ; . , # % * = _ ~ < > ₽ •` | own size and height each | `KeycapGlyph.marks` |
| Shift, delete, return | regular weight, 19-19.5 pt | `KeyView.render` |
| 123 / АБВ in the bottom row; 123 / #+= beside the punctuation | 18 pt; 15 / 13.5 pt | `KeyView.render` |
| Dark: letter pressed, special pressed or shift on | white at 0.327, 0.44 over the panel | `KeyView.keyColor` |
| Light: letter pressed, special pressed | grey 227; 197,197,201 | `KeyView.keyColor` |
| Emoji key | grinning face, solid in dark, outlined in light | `EmojiKeyIcon` |
| Bubble | key + 24.2 wide, 65.7 high, 3 above the key, radius 14.5, character x1.52 | `KeyCalloutView` |
| Held-key strip | 67.3 high, options key + 4.1 apart, 10 padding, radius 20 (lit option 10) | `KeyCalloutView` |
| Held-key options | ш ь - / & " . ? ! ' % =, in the system's order; ₮ has a strip only here | `MongolianLayout.alternates` |

A hold now starts on the key's own character, as on the system keyboard:
щ, ъ and $ need a slide to the side.

What a third-party keyboard cannot match:

- It cannot draw above its own window, so bubbles and strips on the top row
  are squeezed into the suggestion bar. The system's rise above the keyboard.
- Callouts are drawn, not real glass: a gradient with the colours glass takes
  over the keys.
- The suggestion bar adds height that the system Mongolian keyboard has not.
- The strip above the bar's top edge belongs to iOS and cannot be painted.
- `% ^ < >` are other cuts of the glyph on the system keyboard, about 1 pt
  different in width.

## Where the rows sit, per phone (iOS 27.2 simulator, 2026-12-23)

On phones without a home button iOS ends a third-party keyboard's window
75 pt above the bottom of the screen. Nothing below that line can be drawn or
touched by us (`hasDictationKey`, clipping and the globe key do not change
it), while the system's space bar takes touches about 13 pt further down.
Keycap tops of the system Mongolian keyboard, and what ours do about it
(`KeyboardMetrics.portraitKeys`):

| Phone (width) | System rows | Key + gap | Ours |
|---|---|---|---|
| 13 mini (375) | 527.7 … 695.7 | 45 + 11 | same keys, drawn 4 high |
| 11 Pro (375) | 536 … 698 | 43 + 11 | same keys, drawn 4 high |
| 14 / 15 Pro / 17 (390–402) | 568 / 576 / 598 … 730 / 738 / 760 | 43 + 11 | same keys, drawn 4 high |
| 11 / Air / Plus / Pro Max (414–440) | 601 / 617 / 637 / 661 … 769 / 785 / 805 / 829 | 45 + 11 | same keys, same place (7 pt under the last row) |
| SE (375 × 667) | 54 pt pitch, no dead strip | 43 + 11 | unchanged |

- Where ours are drawn 4 pt high, taps are read 4 pt lower
  (`rowTouchShift`), so a tap lands in the row it would on the system
  keyboard. Swipes read the drawn keys and learn their own offset.
- A space tapped below the line is lost without a trace. The engine puts it
  back when the word before it reads better as two (`missedSpaceCost`,
  measured by `swipe-bench split`); backspace undoes it like any correction.
- A joined pair in the dictionary cannot be put right, as a known word is
  never corrected: `swipe-bench runons` finds them.
- The last row is drawn higher than it is touched (`SpaceBarLift`,
  2026-12-24, at the owner's request): the keycaps' tops rise 4 pt and a gap of
  8 pt (Өндөр, the default) or 12 pt (Илүү өндөр) is left below, which still
  types a space. On the 15 Pro the bar's centre is then 10 or 12 pt above the
  system's, to make the eye aim higher. Touch tiles, letters and swipes do not
  change. Whether thumbs follow is not known yet: compare the average heights
  in the counts below.
- Settings → Хөгжүүлэгч → Зайн товч counts where space taps land, separately
  for each height of the bar.
