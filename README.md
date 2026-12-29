<p align="center">
  <img src="App/Resources/Assets.xcassets/BrandIcon.imageset/brand-icon.png" width="112" alt="MonKeyboard icon">
</p>

<h1 align="center">MonKeyboard</h1>

<p align="center">
  The keyboard for iPhone and iPad that understands Mongolian.<br>
  <a href="README.mn.md">Монголоор</a>
</p>

<p align="center">
  <a href="https://testflight.apple.com/join/V69GUR4q"><b>Try it on TestFlight</b></a>
</p>

<p align="center">
  <img src="docs/images/typing.png" width="240" alt="Suggestions for a half-typed word: Монгол and Монголын">
  <img src="docs/images/swipe.png" width="240" alt="Writing үйлдвэрлэгч in one swipe across the keys">
  <img src="docs/images/latin.png" width="240" alt="Latin letters turning into Cyrillic">
</p>

iOS has a Mongolian keyboard, but no Mongolian autocorrect or suggestions.
MonKeyboard adds them, along with swipe typing and Latin input. It is free,
works entirely offline, and never sends what you type to anyone.

## Main features

### Suggestions that understand Mongolian

Mongolian builds words by adding endings, so no list can hold every form.
MonKeyboard has a dictionary of about 677,000 words, and also knows how the
language is put together:

- **Case endings.** It recognises correct forms that are not in the dictionary,
  such as `чатботоос`.
- **Vowel harmony and spelling.** `гэраас` becomes `гэрээс`, `найзтэй` becomes
  `найзтай`, and `багшын` becomes `багшийн`.
- **Context.** After `би чамд`, typing `ха` offers `хайртай`. It also suggests
  the next word before you type it.

### Swipe typing that learns

Slide your finger across the letters to write a Mongolian word. When a swipe
comes out wrong, correct it, and the keyboard remembers how you draw that word.
The words you use often move up too.

### Cyrillic from a Latin layout

Type `sain baina uu` on a Latin layout and get `сайн байна уу`. Everyday
spellings work: `unuudur` becomes `өнөөдөр`. English words such as `meeting`
stay as they are.

## Also

- **Looks like the iOS keyboard.** Keys, emoji panel, and light and dark modes
  are closely matched to Apple's.
- **Yours to customise.** Add words, block unwanted suggestions, and make
  shortcuts, so that `бб` writes `Баярлалаа`. Choose how each letter is spelled
  in Latin, how the swipe trail looks, and whether to use autocorrect, sounds
  and vibration.
- **Emoji search in Mongolian.** Type `гал` to find 🔥, and add your own search
  words.
- **Backup.** If you switch it on, your words and settings are saved to your own
  iCloud.

<p align="center">
  <img src="docs/images/dark.png" width="240" alt="The keyboard in dark mode">
  <img src="docs/images/dictionary.png" width="240" alt="Shortcuts in the app that expand into phrases">
  <img src="docs/images/emoji.png" width="240" alt="Searching emoji in Mongolian">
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

Suggestions, swiping, Latin input and learning all run on your phone. What you
type is not sent to anyone: there is no server, no analytics and no tracking.
The optional backup goes to your own iCloud, which the developer cannot open. The
full [privacy policy](docs/PRIVACY.md) is also in the app.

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
| `tools/` | Scripts for the dictionary, language model and emoji data, and for releases and phone installs |
| `docs/` | How each part works and what it was measured against |

Open `MonKeyboard.xcodeproj` in Xcode 26 or later and run it on a simulator,
which needs no signing. [docs/BUILDING.md](docs/BUILDING.md) covers devices and
tests.

Engine tests:

```sh
cd Packages/MonKeyboardKit && swift test
```

Changes go through pull requests: [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence and credits

Made by Khasbilegt Tserenbyambaa. The code is under the [MIT licence](LICENSE).

The bundled KenLM library and the word data come from others and keep their own
terms: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
