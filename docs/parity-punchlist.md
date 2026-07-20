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
