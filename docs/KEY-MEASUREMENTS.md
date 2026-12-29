# How the keys were measured

MonKeyboard's keys are matched to the iOS 27 system Mongolian keyboard. Both were
compared in the simulator, dark and light separately, and checked against iPhone
screenshots. Points are for a 393 pt wide iPhone; heights are from the keycap's
centre, and up is negative.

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

A hold starts on the key's own character, as on the system keyboard: щ, ъ and $
need a slide to the side.

## What a third-party keyboard cannot match

- It cannot draw above its own window, so bubbles and strips on the top row are
  squeezed into the suggestion bar. The system's rise above the keyboard.
- Callouts are drawn, not real glass: a gradient with the colours glass takes
  over the keys.
- The suggestion bar adds height that the system Mongolian keyboard does not have.
- The strip above the bar's top edge belongs to iOS and cannot be painted.
- `% ^ < >` are other cuts of the glyph on the system keyboard, about 1 pt
  different in width.

## Where the rows sit on each phone

Measured in the iOS 27.2 simulator. On phones without a home button iOS ends a
third-party keyboard's window 75 pt above the bottom of the screen. Nothing below
that line can be drawn or touched (`hasDictationKey`, clipping and the globe key
do not change it). The system's own last row ends below that line on most
phones, and its space bar takes touches about 13 pt further down still. The tops
of the system's keycaps, and what ours do about it
(`KeyboardMetrics.portraitKeys`):

| Phone (width) | System rows | Key + gap | System's last row ends | Ours |
|---|---|---|---|---|
| 13 mini (375) | 527.7 … 695.7 | 45 + 11 | 3.7 pt below our edge | same place, last row cut to 41 |
| 11 Pro (375) | 536 … 698 | 43 + 11 | 4 pt below our edge | same place, last row cut to 39 |
| 14 / 15 Pro / 17 (390–402) | 568 / 576 / 598 … 730 / 738 / 760 | 43 + 11 | 4 pt below our edge | same place, last row cut to 39 |
| 11 / Air / Plus / Pro Max (414–440) | 601 / 617 / 637 / 661 … 769 / 785 / 805 / 829 | 45 + 11 | 7 pt above our edge | same place, whole |
| SE (375 × 667) | 54 pt pitch, no dead strip | 43 + 11 | — | 43 + 11 |

- Every keycap is drawn where the system's is, and a tap is read where the key
  is drawn. Where the system's last row runs past our window, ours ends at the
  edge (`lastRowCut`): 123, emoji, space and return are 4 pt shorter than the
  keys above them, and the keyboard is 4 pt shorter (239 pt on a 393 pt iPhone).
  Emoji search keeps the keys in the same place.
- What is left cannot be closed: the lowest 4 pt of the system's space bar and
  the 13 pt under it. A space tapped there never reaches us and is lost without
  a trace. The engine puts it back when the word before it reads better as two
  (`missedSpaceCost`, measured by `swipe-bench split`); backspace undoes it like
  any correction.
- A joined pair that is in the dictionary cannot be put right, as a known word is
  never corrected: `swipe-bench runons` finds them.
- Тохиргоо → Хөгжүүлэгч → Зайн товч counts where space taps land.
