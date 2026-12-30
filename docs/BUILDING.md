# Building MonKeyboard

## In the simulator

Open `MonKeyboard.xcodeproj` in Xcode 26 or later and run the `MonKeyboard`
scheme. Nothing needs signing. From a terminal:

```sh
xcodebuild build -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

The quickest way to try the keys is inside the app: Тохиргоо → Хөгжүүлэгч →
Keyboard Lab. [TESTING-THE-EXTENSION.md](TESTING-THE-EXTENSION.md) covers the
real keyboard extension.

## On a device

1. Set your team as `DEVELOPMENT_TEAM` in `project.yml`.
2. Replace `com.oneline.mongolian` with your own identifier everywhere it
   appears (`git grep com.oneline`): the bundle IDs, the App Group, the iCloud
   container, the tips and the backup file type.
3. Run `xcodegen generate` ([XcodeGen](https://github.com/yonaskolb/XcodeGen))
   and build from Xcode, or without it: [RELEASING.md](RELEASING.md).

Never start a bundle ID with a language code such as `mn.`: iOS silently leaves
such keyboards out of Settings. `ExtensionRegistrationUITests` guards this.

Signing needs the App Group on both the app and the extension. Without it the
keyboard still types, but cannot read the user's words. The iCloud container is
needed only for backups.

Deleting the app deletes the user's words, shortcuts and learning with it, so
install new builds over the old one.

## Tests

```sh
# Engine, layout and input logic, on the Mac
cd Packages/MonKeyboardKit && swift test

# The same package with its UIKit tests, in a simulator, one at a time: some
# measure speed
xcodebuild test -scheme MonKeyboardKit-Package -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# UI tests of the app and the keyboard, from the repository root
xcodebuild test -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO

# A Release build for a device
xcodebuild build -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
```

Run all of them before pushing: CI runs none of them, only SwiftLint
(`brew install swiftlint`, then `swiftlint lint --strict`) and checks that need
no Mac. The voice typing tests are skipped without the speech model
([VOICE.md](VOICE.md)), so fetch it first.

If `swift test` finds no Xcode, set
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

A few tests are time limits (`suggestionLatencyUnderBudget`,
`fastEnoughPerKeystroke`). They can fail in a debug build on a simulator or on a
busy Mac; run them alone before looking for a bug.

## Worth knowing before changing the keyboard

- **Never make the keyboard's background fully transparent.** iOS does not pass
  on touches that land on fully transparent pixels of an extension, so taps
  between the keys would be lost. The view keeps a 1% tint for that reason
  (`KeyboardView.usesHostMaterial`).
- **Touches go to the key whose tile contains them.** The tiles leave no gaps.
  Picking the nearest key centre instead gives the wrong key near the edges of
  wide ones.
- **Memory is tight.** iOS stops an extension that uses too much, somewhere
  around 60 MB. Dictionaries and models are read in place from disk
  (`SharedData`), and ship once, inside the app.
- **Some things show only on a phone**: delayed touches at the screen's edges,
  haptics, and how swiping feels.
