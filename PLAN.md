# MonKeyboard — Project Plan

Mongolian Cyrillic keyboard for iOS with what Apple's built-in one lacks:
**autocorrect, suggestions, dictionary, user words & text shortcuts.**
100% native Swift, zero third-party dependencies, zero networking.

## Decisions at a glance

| Topic | Decision |
|---|---|
| Name / bundle ID | MonKeyboard · `com.oneline.monkeyboard` (+ `.keyboard`, App Group `group.com.oneline.monkeyboard`). NOT `mn.*` — iOS silently hides keyboard extensions whose bundle ID starts with a language-code-like prefix (mn = Mongolian); see Apple forums thread 121542 |
| Min iOS | **iOS 26** (Xcode 26, Swift 6.x) — native Liquid Glass keyboard look, newest APIs |
| Keyboard UI | UIKit (`UIInputViewController`) — matches system feel & launch speed |
| Container app | SwiftUI |
| Shared engine | Local Swift Package `MonKeyboardKit`, unit-tested |
| Bundled dictionary | Custom mmap'd binary, ~200–300k word forms, built offline |
| User data | SQLite in App Group container (words, shortcuts, learned freq) |
| Script | Cyrillic only — no traditional script, no English layer (globe key is the answer) |
| iPad | Width-driven layout engine from M0; iPad key map & polish in v1.1; app ships Universal |
| Pricing | Free + tip jar (StoreKit 2 consumables), no paywalled features |
| Privacy | No network code at all; Full Access needed only for user words/shortcuts sync |

## Why a custom engine

- `UITextChecker` has **no Mongolian** — no system spelling/prediction to lean on.
- Mongolian is agglutinative → need a large surface-form list (200–300k) for coverage.
- Keyboard extensions are killed at ~60–70 MB resident → everything mmap'd, no Core Data.
- Full Access constraint: without it the keyboard can't read the App Group container.
  Bundled dictionary + autocorrect work regardless; personal words need Full Access.
  Trust story: zero networking code, stated plainly in onboarding.

## Layout & native-feel checklist

Standard Mongolian Cyrillic layout, verified 1:1 against the iOS system keyboard:

```
ф ц у ж э н г ш ү з к ъ
й ы б ө а х р о л д п е
⇧ я ч ё с м и т ь в ю ⌫
123 🌐 [space] буцах
```

- [ ] Layout engine driven by **container width** (Split View / floating / landscape / iPad)
- [ ] Key popups + long-press alternates (suppressed on iPad, like system)
- [ ] iOS 26 Liquid Glass appearance, light/dark from `keyboardAppearance`
- [ ] Shift / caps-lock (double-tap) / auto-shift at sentence start
- [ ] Backspace accelerating repeat → word delete
- [ ] Double-space period; space-bar cursor mode (v1.1)
- [ ] `123` and `#+=` layers matching iOS
- [ ] Return key follows host field's `UIReturnKeyType`; globe via `handleInputModeList`
- [ ] `playInputClick()` sounds; haptics where permitted
- [ ] Suggestion bar: 3 candidates, center = autocorrect default, iOS-style

## Engine

**Data:**
- `main.dict` — words + frequencies, sorted binary block, mmap'd (≤15 MB).
- `deletes.idx` — SymSpell delete index (edit distance ≤2 for top ~80k words) for O(1) fuzzy lookup.
- User SQLite — personal words, shortcuts, learned words (after 2 uses, toggleable).

**Correction:** candidates = prefix completions + SymSpell matches.
`score = log(freq) − α·editDist − β·keyAdjacency + userBoost`, with cheap substitution
cost for real Mongolian confusions: **ө↔о, ү↔у, й↔и, ь↔ъ, е↔э**.
Autocorrect on space/punct with confidence margin; left candidate = keep typed text;
backspace reverts — identical to iOS behavior.

**Prediction:** v1 = current-word completion. v1.1 = pruned bigram next-word model (~5–8 MB, mmap'd).

**Dictionary build pipeline** (`tools/dictbuild`, macOS-only, never ships):
mn Wikipedia + Leipzig Corpora + CC-100 → tokenize/normalize → frequency-rank →
manual review of top 5k (profanity flags, misspellings) → emit binaries.
Golden tests: known typo → expected correction. Corpus attribution in About screen.

## Container app

Onboarding (enable keyboard + honest Full Access pitch) · My Words · Shortcuts
(`бб` → `Баярлалаа`, expands on space like iOS Text Replacement) · Settings
(autocorrect, auto-cap, double-space, sounds, learning, clear learned) ·
Tip jar (3 tiers) · About (privacy + attribution).

## MVP (v1.0)

1. Full layout + native-feel checklist (minus space-bar cursor)
2. Suggestion bar: completion + autocorrect + revert
3. Bundled dictionary via build pipeline
4. User words + shortcuts app with App Group sync
5. Onboarding, settings, dark mode, iPhone portrait + landscape
6. Engine unit tests + golden correction tests

**v1.1:** iPad key map & polish (first), bigram prediction, space-bar cursor, emoji search.
**Never:** English layer, traditional script, analytics.

## Milestones

| # | Milestone | Exit criterion |
|---|---|---|
| M0 | Scaffold | Project generates & builds; empty keyboard appears in Settings |
| M1 | Typing parity | Side-by-side video vs. system keyboard near-indistinguishable |
| M2 | Engine | Golden correction tests pass; suggestions live in the bar |
| M3 | App | Words/shortcuts round-trip from app to keyboard |
| M4 | Ship | <45 MB resident, <300 ms launch, TestFlight build out |

## Development workflow (remote-first)

Owner reviews from phone; machine interaction is minimized to ~zero until MVP.

1. **Engine loop:** `swift test` on `MonKeyboardKit` — headless, runs every change.
2. **Visual loop:** `xcodebuild` + `simctl` — build, install to simulator, XCUITests
   (incl. automated keyboard enablement in Settings), screenshots into
   `docs/screenshots/` for phone review. Keyboard view also embeddable in the app's
   debug "Keyboard Lab" screen + Xcode Previews.
3. **Delivery:** headless archive + TestFlight upload via App Store Connect API key
   (`xcodebuild -allowProvisioningUpdates` cloud signing). Owner installs from
   TestFlight on iPhone — first and only physical test at MVP.

One-time setup: Xcode 26 (via `mas` if App Store signed in; license acceptance may
need one 5-min Mac touchpoint), Apple Developer Program before M4.

## Risks

- **Memory ceiling** — mmap everything; measure `os_proc_available_memory()` from M2.
- **Corpus quality** — Mongolian web text is noisy (Latin-typed Mongolian, Russian mixed in); budget cleaning time.
- **Native-feel gap** — users compare pixel-for-pixel; M1 exit criterion guards this.
- **Full Access friction** — keyboard must stay fully useful without it (minus personal words).
