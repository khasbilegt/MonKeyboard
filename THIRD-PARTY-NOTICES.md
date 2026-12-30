# Third-party notices

MonKeyboard includes or was built from the work below. Each part keeps its own
terms; the MIT licence in [LICENSE](LICENSE) covers only MonKeyboard's own code.
The app's About screen has the same credits and opens the licence texts, from
`Packages/MonKeyboardKit/SharedData/Licences` and `SharedData/Voice`.

## Code

**KenLM**, by Kenneth Heafield and others: <https://github.com/kpu/kenlm>.
A subset (`lm/`, `util/`) is in `Packages/MonKeyboardKit/Sources/CKenLM`;
`shim.cpp` and `include/` there are ours. LGPL 2.1 or later, with exceptions
listed in its [LICENSE](Packages/MonKeyboardKit/Sources/CKenLM/LICENSE); full
text in [COPYING.LGPL-2.1](Packages/MonKeyboardKit/Sources/CKenLM/COPYING.LGPL-2.1).
Parts of it under other terms:

- double-conversion, © 2006-2011 the V8 project authors, BSD:
  [LICENSE](Packages/MonKeyboardKit/Sources/CKenLM/util/double-conversion/LICENSE)
- StringPiece, © 2008 Google Inc., BSD: text in `util/string_piece.hh`
- itoa, © 2014 Milo Yip, MIT: text in `util/integer_to_string.cc`
- MurmurHash, public domain: note in `util/murmur_hash.cc`

**tinyasr**, by dkaraush: <https://github.com/dkaraush/tinyasr>. Its
WebAssembly build and Mongolian model recognise speech. They are not in the
repository: `tools/voice/fetch.sh` downloads them, unchanged, into
`SharedData/Voice` with their Apache 2.0 licence, and builds made after that
include them. The WebAssembly files contain parts of the Rust standard library,
MIT or Apache 2.0. The worker in `Resources/voice.html` follows tinyasr's web
demo and was changed for the keyboard.

**Silero VAD**, © 2020-present Silero Team: <https://github.com/snakers4/silero-vad>.
Finds where speech starts and stops. MIT; the model and the licence come with
`tools/voice/fetch.sh` and ship in the same way.

## Data

Files are in `Packages/MonKeyboardKit/SharedData` unless a path is given.

| Source | Used for | Terms |
|---|---|---|
| [Leipzig Corpora Collection](https://wortschatz.uni-leipzig.de/en/download/Mongolian): Mongolian Wikipedia 2016 and 2021, News 2020. © 2024 Universität Leipzig / Sächsische Akademie der Wissenschaften / InfAI | `main.dict`, `context.klm`, `next-words.tsv`, `swipe-words.tsv` | CC BY |
| [Mongolian Wikipedia](https://mn.wikipedia.org) | same | CC BY-SA |
| [CC-100](https://data.statmt.org/cc-100/), from Common Crawl | same | No licence; its makers claim no rights in preparing it |
| [tugstugi/mongolian-nlp](https://github.com/tugstugi/mongolian-nlp): news text, abbreviations | same, and `Resources/abbreviations.txt` | No licence stated |
| [opendata.burtgel.gov.mn](https://opendata.burtgel.gov.mn): personal and place names, through mongolian-nlp | `main.dict` | Published as open data; no licence stated |
| [UniMorph khk](https://github.com/unimorph/khk) | Checking the dictionary and the word-ending rules | CC BY-SA 3.0 |
| [FrequencyWords](https://github.com/hermitdave/FrequencyWords) 2018, from [OpenSubtitles](https://opus.nlpl.eu/OpenSubtitles2018.php) | `english.dict`, `tools/lists/english-words.tsv` (cut to lowercase a-z words, re-encoded) | CC BY-SA 4.0, and so are these two files |
| [YODAS v3](https://huggingface.co/datasets/espnet/yodas3), by ESPnet: speech from YouTube | What tinyasr's authors mainly trained the Mongolian model on. None of it is in the app | CC BY 4.0; the recordings CC BY 3.0 |
| [Unicode CLDR](https://github.com/unicode-org/cldr-json) | `emoji-keywords.tsv` in the package's `Resources` | [Unicode License v3](Packages/MonKeyboardKit/SharedData/Licences/unicode.txt) |
| Apple's emoji keyboard, read from the iOS simulator with `tools/emoji/dump-apple-order.swift` | The order of `emoji-order.txt` in the package's `Resources` | No licence stated |

The dictionary was changed from its sources: words were counted, filtered,
corrected and merged. No source endorses MonKeyboard.
