# Voice typing

On by default; Тохиргоо → Хөгжүүлэгч → Яриа таних turns it off. The microphone
key sits right of the space bar and needs Full Access. Speech is recognised on
the phone; no sound leaves it and none is kept.

```sh
tools/voice/fetch.sh   # the model, 45 MB, not in the repository
```

Without the model the app builds and works as usual, with no microphone key.
A signed build needs it: `tools/release/archive.sh` stops without it, and the
Release workflow downloads it. The tests need it too, or they skip voice typing.

## How it works

Apple has no Mongolian speech recognition, and a keyboard has two problems of
its own: `AVAudioEngine` is unreliable inside one, and iOS stops it at around
60 MB. A hidden `WKWebView` answers both. WebKit holds the microphone and runs
the recogniser in **its** process; only text comes back.

| Part | Where |
|---|---|
| Microphone, resampling, recogniser worker | `Resources/voice.html` |
| Web view, private URL scheme for page and model | `Voice/VoiceRecognizer.swift` |
| Recogniser events → text | `Voice/VoiceTranscript.swift` |
| Text into the field, provisional words | `InputController.beginVoice` … `endVoice` |

The recogniser is [tinyasr](https://github.com/dkaraush/tinyasr) (Apache-2.0)
with its Mongolian model, pinned by commit and checksum in `fetch.sh`. Its
authors report 11.9% word errors on FLEURS.

- The page's content policy allows only the private scheme: it cannot reach the
  network.
- The keyboard can disappear without warning. The page turns the microphone off
  when it has not heard from the keyboard for 3 seconds.
- Any key ends voice typing and keeps what is shown.
- The keyboard cannot ask for the microphone. The app does, on its first
  screen: it is the setup card's last step, and the only one left for someone
  who has the keyboard already. iOS asks only once, so after a no the card's
  button leads to Settings. Until it is allowed there is no microphone key, and
  iOS's own stays (`VoiceRecognizer.isAvailable`, read each time the keyboard
  opens). iOS tells a loaded keyboard about the permission only once, so the app
  passes on the answer (`VoicePermission`).

## Look and feel

- While listening the key looks like shift in caps lock: filled, and lit in the
  dark keyboard.
- Start, stop and failure sound like the system's dictation (`DictationBegin`,
  `DictationConfirm`, `DictationCancel` in `/System/Library/Audio/UISounds`; the
  older numbered tones if a later iOS drops them). In silent mode it is a tap
  instead, as iOS does. No API tells about silent mode, so a tone that is
  "finished" at once counts as not played (`DictationFeedback`).
- iOS mutes tones and haptics while anything records. So the starting tone comes
  before the microphone opens, and the last one after it has closed.
- `hasDictationKey` asks iOS to leave out its own microphone key. The empty strip
  below the keyboard stays (`KEY-MEASUREMENTS.md`).

## Risks

- **Apple may close this door.** Keyboards using a web view for the microphone
  appeared in November 2026. The API is public, but App Review has not been
  tried by us.
- The space bar loses a quarter of its width while the key is shown.
