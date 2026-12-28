# Swipe typing

How a swipe becomes a word, how that is measured, and what was learned along the
way. The numbers come from replaying recorded swipes, not from impressions.

## How it works

`GestureDecoder` is a template matcher in the style of SHARK2 (Kristensson &
Zhai, 2004).

1. **Templates.** A word's template is the line through the centres of its keys.
   Stroke and template are both resampled to 40 evenly spaced points. Doubled
   letters collapse, so бол and боол share a template. щ and ъ have no key of
   their own and are swiped over ш and ь.
2. **Vocabulary.** The 110,000 dictionary words seen at least 100 times
   (`swipe-words.tsv`), plus the user's own words. Only words that start and end
   near the stroke's ends are scored.
3. **Score.** A weighted sum: location (point by point, and again under time
   warping), shape, the two endpoints, keys passed in order, path length, and how
   common the word is. The weights were fitted on recorded strokes
   (`GestureDecoder.Weights`).
4. **Context.** The trigram language model reranks the best 8 by the words before
   them (`GestureContext.rerank`).
5. **Second look.** When a swipe directly follows another, the earlier word may
   still change if the pair reads clearly better (`GestureContext.revise`:
   4 candidates, margin 0.5).

Two things are learned on the phone and stay there:

- **Touch offset** (`TouchOffset`). People land a little below the keys they aim
  at, more so when not looking. After each swipe the offset moves 10% towards that
  stroke's miss. Vertical only: learning sideways too ran away, because a shift
  makes the decoder pick words that confirm it.
- **Corrected swipes** (`SwipeMemory`). When the user corrects a swipe, its path is
  kept with the word they meant. A later swipe within 0.8 key widths of it brings
  that word back. A wrong lesson is weakened the same way. Up to 500 are kept, and
  Тохиргоо → Сурсан зүйлсийг арилгах deletes them.

## Results

1,990 strokes, recorded by one person on one phone from twenty sentences. The
score is how often the first word is right.

| Decoder | First word right |
|---|---|
| As first written on the phone, over the versions that recorded them | 69.3% |
| Hand-tuned weights + context, second look and touch offset | 79.5% |
| **Fitted weights, on sentences the fit never saw** | **84.1%** |
| The same with corrections taught (*below*) | 87.9% |

These show that one version beats another. They are not a promise for other
people, phones or sentences.

What each term adds, on sentences the fit never saw, without the second look:

| Terms | First word right |
|---|---|
| Hand-tuned: location, shape, endpoints, coverage, turns, frequency | 75.3% |
| The same terms, fitted | 76.3% |
| + location under time warping | 79.0% |
| + keys passed in order | 79.5% |
| + path length, − coverage, − turns | 79.9% |

**Corrected swipes**, correcting every miss: 83.9% becomes 87.9%. A reach of 0.8
fixed 91 strokes and broke 2; a reach of 1.0 broke 9. The sentences were repeated,
so words come back far more often than in real typing.

**Vocabulary.** Going from 40,000 to 110,000 words cost 0.2 points (84.1% to
83.9%) and made less common names swipeable. Decoding takes 5.4 ms instead of 2.3
on a Mac.

**Second look**, on 396 strokes it was not tuned on: 78.0% becomes 81.8%, with 14
words fixed and 1 broken.

**Touch offset**, swiping without looking: 64.6% becomes 77.5%. When looking, it
changes little (81.8% to 82.6%).

## What the recordings taught

- **Never ship weights fitted on made-up strokes.** Synthetic strokes said word
  frequency should count for much less. On real ones that cost 3.6 points: fingers
  are far sloppier than the noise model was.
- **Context matters most.** Reranking with the trigram fixed 38 misses and broke 3
  in the first set of 384 strokes.
- **Time warping helps beside plain location, not instead of it.** It costs more
  than all the other terms together, so only the best 60 candidates pay for it.
- **Split the data by sentence, not by session.** The same sentences were recorded
  many times, so splitting by session leaks the answers.
- **What is left** is mostly words with the same path (уулс / улс, зуны / зууны),
  short words with badly missed ends (ус, цай), and long strokes that wander.
- **No gain from** dwell time, pauses at letters, letter count, squared location, or
  reranking more than 8 candidates.

Swipes that did nothing at all had other causes, now fixed: a slow start on ш or ь
was taken for a long press, a finger still on shift blocked the swipe, and swipes
cut short by an iOS edge gesture were thrown away.

## Measuring a change

1. **Record.** Тохиргоо → Хөгжүүлэгч → *Чирэлтийн тохируулга*. Press *Бичлэг
   эхлүүлэх* and swipe the highlighted sentence word by word. Every swipe is stored
   with the word the sentence asked for, so a wrong result still has the right
   label: just carry on. The sentences are in `App/Sources/SwipePrompts.swift` and
   can be edited in the app.

   With *Засварыг бичиж авах* on, a swipe the user corrects is stored as well:
   `picked` when they tapped another word, `retyped` when they deleted the word and
   wrote another. `retyped` is weaker evidence, and the bench leaves it out unless
   asked.

2. **Collect.** The share button writes one zip with everything recorded. Add it to
   a folder of recordings; what is already there is not added twice:

   ```sh
   cd Packages/MonKeyboardKit
   swift run -c release swipe-bench merge ../../tools/corpus/swipes ~/Downloads/MonKeyboard-swipes-*.zip
   ```

   Recordings are personal data. `tools/corpus/` is ignored by git; keep them there.

3. **Replay.** Always with `-c release`; a debug build is about 50 times slower.

   ```sh
   swift run -c release swipe-bench ../../tools/corpus/swipes --misses --words
   swift run -c release swipe-bench ../../tools/corpus/swipes --adapt    # as typed live
   swift run -c release swipe-bench fit ../../tools/corpus/swipes        # refit every weight
   ```

   `swipe-bench` without arguments lists the rest, and the top of its `main.swift`
   explains them. Accept a change when "replayed" goes up on the recordings and
   `GestureDecoderTests` still pass.

## Does the layout suit swiping?

Yes. `tools/gesture_clarity.py` measures how far apart the paths of different words
are (Smith, Bi & Zhai, 2015). With 40,000 words this layout scores 2.343 mm, against
2.390 mm published for English on QWERTY.

6.9% of the words share their whole path with another word, mostly long and short
vowels (бол / боол). Their more common twin makes up 94% of such typing, so
frequency and context settle most of them, and about 1% of typed words stay
ambiguous. No layout or decoder can tell those apart by shape.

## What could come next

A small neural decoder. FUTO reports 85.9% against 59.3% for a tuned SHARK2 on
Russian. That SHARK2 had no context model, so the gap to this one is unknown. The
recordings above are too few to train on.

## Sources

- Kristensson & Zhai, *SHARK2*, UIST 2004, and Kristensson's 2007 dissertation: the
  decoder and its linear score.
- Smith, Bi & Zhai, *Optimizing Touchscreen Keyboards for Gesture Typing*, CHI 2015:
  gesture clarity.
- Ouyang, Rybach, Beaufays & Riley, arXiv:1704.03987, and *Neural Search Space in
  Gboard Decoder*, arXiv:2410.15575: revising the previous word, repeated letters.
- FUTO Swipe, arXiv:2606.25247: starting weights, neural against template decoding.
