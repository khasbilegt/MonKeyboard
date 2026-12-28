<p align="center">
  <img src="App/Resources/Assets.xcassets/BrandIcon.imageset/brand-icon.png" width="112" alt="MonKeyboard icon">
</p>

<h1 align="center">MonKeyboard</h1>

<p align="center">
  A Mongolian Cyrillic keyboard for iPhone and iPad that corrects, suggests and swipes.<br>
  <a href="README.mn.md">Монголоор</a>
</p>

<p align="center">
  <a href="https://testflight.apple.com/join/V69GUR4q"><b>Try it on TestFlight</b></a>
</p>

<p align="center">
  <img src="docs/images/typing.png" width="240" alt="Typing with suggestions above the keys">
  <img src="docs/images/swipe.png" width="240" alt="Writing a word by swiping across the keys">
  <img src="docs/images/emoji.png" width="240" alt="Searching emoji in Mongolian">
</p>

iOS has a Mongolian keyboard, but no Mongolian autocorrect or suggestions.
MonKeyboard adds them, with keys placed and sized like the system keyboard's.
It is free and works offline.

## Features

- **Autocorrect that knows Mongolian.** It understands word endings and vowel
  harmony, not just a fixed list of words, and picks suggestions that fit the
  sentence.
- **Swipe typing.** Slide across the letters to write a word. Correct a swipe
  once and the keyboard remembers it.
- **Learns from you.** Words you use often come first, and the next word is
  suggested before you type it.
- **Latin input.** Type `sain baina uu`, get `сайн байна уу`. English words stay
  as they are.
- **Your words and shortcuts.** Add names and phrases, or have `бб` write
  `Баярлалаа`.
- **Emoji search in Mongolian.** Type `гал` to find 🔥, and add your own search
  words.
- **Backup** of your words and settings to your own iCloud, if you switch it on.

<p align="center">
  <img src="docs/images/latin.png" width="240" alt="Latin letters turning into Cyrillic">
  <img src="docs/images/dictionary.png" width="240" alt="Shortcuts in the app that expand into phrases">
  <img src="docs/images/dark.png" width="240" alt="The keyboard in dark mode">
</p>

## Install

MonKeyboard is not on the App Store yet. It needs iOS 26 or later.

1. Join the test on [TestFlight](https://testflight.apple.com/join/V69GUR4q) and
   install the app.
2. In Settings → General → Keyboard → Keyboards → Add New Keyboard, choose
   MonKeyboard.
3. Optional: open MonKeyboard in that list and turn on Allow Full Access. The
   keyboard needs it to use your own words and shortcuts, learn, and vibrate.
4. While typing, hold 🌐 and choose MonKeyboard.

## Privacy

What you type is not sent to anyone. There is no server, no analytics and no
tracking. The full [privacy policy](docs/PRIVACY.md) is also in the app.

## Feedback

In the app: Тохиргоо → Санал хүсэлт. Or open an
[issue](https://github.com/khasbilegt/MonKeyboard/issues), or write to
khasbilegt.ts@gmail.com. Wrongly corrected and missing words are as useful as
bugs.

## For developers

Native Swift. The one bundled library is [KenLM](https://github.com/kpu/kenlm),
which reads the language model. iOS stops a keyboard that uses too much memory,
so the dictionary and the model are read in place from disk.

| Folder | What is in it |
|---|---|
| `App/` | The SwiftUI app: setup, words, shortcuts, settings, backup |
| `Keyboard/` | The keyboard extension (UIKit) |
| `Packages/MonKeyboardKit/` | Engine, layout and keyboard UI, testable without a device |
| `UITests/` | UI tests of the app and the keyboard |
| `tools/` | Dictionary, language model and release scripts |
| `docs/` | How each part works and what it was measured against |

Open `MonKeyboard.xcodeproj` in Xcode 26 or later and run it on a simulator,
which needs no signing. For a device, set your own team and bundle IDs in
`project.yml` and run `xcodegen generate`. Bundle IDs must not start with `mn.`:
iOS silently hides such keyboards.

Engine tests:

```sh
cd Packages/MonKeyboardKit && swift test
```

## Licence and credits

Made by Khasbilegt Tserenbyambaa. The code is under the [MIT licence](LICENSE).

The bundled KenLM library and the word data come from others and keep their own
terms: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
