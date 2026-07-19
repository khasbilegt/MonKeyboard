# MonKeyboard

Mongolian Cyrillic keyboard for iOS with autocorrect, suggestions, dictionary,
and user words & shortcuts. 100% native Swift. See [PLAN.md](PLAN.md).

## Structure

- `project.yml` — XcodeGen spec (run `xcodegen generate` to produce the `.xcodeproj`)
- `App/` — SwiftUI container app (onboarding, words, shortcuts, settings, tip jar)
- `Keyboard/` — the keyboard extension (UIKit, `UIInputViewController`)
- `Packages/MonKeyboardKit/` — shared engine & layout package (headless-testable)
- `tools/` — dictionary build pipeline (M2)

## Develop

```sh
xcodegen generate                       # regenerate project after target changes
cd Packages/MonKeyboardKit && swift test  # engine tests, no Xcode UI needed
```
