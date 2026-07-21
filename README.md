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

## Deploy to device (headless)

Signing lives in the GUI session's keychain, so the build runs through a
LaunchAgent; install then goes over `devicectl`:

```sh
cp tools/device-build.sh /tmp/mkb-build.sh   # LaunchAgent expects this path
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.oneline.monkeyboard.devicebuild.plist
launchctl kickstart gui/$(id -u)/com.oneline.monkeyboard.devicebuild  # RunAtLoad can race; kickstart is reliable
# verify /tmp/mkb-device-build.log appears within seconds, wait for "exit: 0", then:
launchctl bootout gui/$(id -u)/com.oneline.monkeyboard.devicebuild
xcrun devicectl device install app --device <UDID> \
  ~/Library/Developer/Xcode/DerivedData/MonKeyboard-*/Build/Products/Release-iphoneos/MonKeyboard.app
```

Bundle IDs must never start with a language-code-like prefix (`mn.*`) — iOS
silently hides such keyboard extensions (Apple forums thread 121542).
