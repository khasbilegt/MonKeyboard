# Swipe (gesture) typing — implementation plan

Status (2026-12-23): **Phases 1–3 shipped**, measured on recorded strokes, and
the keyboard learns from corrected swipes (*Lessons*, below). Phase 4 (neural)
unstarted. Research done 2026-07-25.

## Measuring the decoder (do this before tuning anything)

The decoder is judged by **replaying recorded human strokes**, never by
swiping on a phone and forming an impression. The pipeline:

1. **Record on the phone.** Тохиргоо → Хөгжүүлэгч → *Чирэлтийн тохируулга*.
   Press *Бичлэг эхлүүлэх*, swipe the highlighted paragraph word by word into
   the field, stop (or let it finish). Each committed swipe is stored with the
   word the paragraph asked for — ground truth, no alignment guesswork: the
   app publishes the current target word through shared defaults
   (`swipeRecording.sessionID` / `swipeRecording.targetWord`) on every text
   change and the keyboard labels the next swipe with it. The word lapses two
   minutes after the app last renewed it (`swipeRecording.publishedAt`): an app killed
   mid-session used to leave it standing, and every later swipe in every app
   was recorded under it. **Drop any session file whose `.json` is missing, or
   whose samples keep one label for days.** Getting a word wrong
   is fine — keep going, the label is already right; deleting and re-swiping
   just yields a second sample for the same word. Twenty example sentences (Жишээ өгүүлбэр, user-editable in the app) live in
   `App/Sources/SwipePrompts.swift`, every word inside the swipe vocabulary.

   Also opt-in: *Засварыг бичиж авах* stores a swipe passively when the user
   corrects it. Two label sources, kept apart because they are not equally
   trustworthy: `picked` (tapped a bar alternative — strong, "right word,
   wrong rank") and `retyped` (deleted the word whole and entered another —
   weak, the user may have changed their mind; written only when the
   replacement's first/last keys sit within 2 key widths of where the finger
   landed and lifted, see `GestureStroke.plausiblyEncodes`). The bench excludes
   `retyped` by default.

2. **Files.** App Group container, `Library/SwipeRecordings/` (under
   `Library` because devicectl can only reach `Library`, `Documents` and
   `tmp` in a container): `<session>.json`
   (prompt + word list) beside `<session>.jsonl` (one `SwipeSample` per line:
   `[x, y, t]` points, the key centres the stroke was drawn over, key size,
   view width, decoder candidates with scores, committed word, label, source,
   build). Passive samples go to `corrections.jsonl`. The playground's share
   button sends one zip, `MonKeyboard-swipes-<date>-<time>.zip`, holding
   everything on the phone (a session's own share button: just that session).
   Add it to the corpus with

   ```sh
   swift run -c release swipe-bench merge ../../tools/corpus/swipes ~/Downloads/MonKeyboard-swipes-*.zip
   ```

   Every export repeats the ones before it, so `merge` matches files by name
   (the session id) and the swipes inside by their own id: nothing is added
   twice, in whatever order the zips come. File names alone would do for
   sessions but not for `corrections.jsonl`, which has the same name in every
   export and on every phone; unzipping by hand overwrites it. Samples whose
   session was deleted are not exported. Or headless:

   ```sh
   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
   source ~/.config/monkeyboard/device.env
   xcrun devicectl device copy from --device "$DEVICE_ID" \
     --domain-type appGroupDataContainer --domain-identifier group.com.oneline.mongolian \
     --source Library/SwipeRecordings --destination tools/corpus/swipes/
   ```

3. **Replay.** `swipe-bench` re-decodes every recorded stroke with the
   current decoder and reports top-1 / top-3 / MRR, splits out labels the
   vocabulary cannot produce (a vocabulary problem, not a scoring one), lists
   misses, and grid-searches the score weights:

   ```sh
   cd Packages/MonKeyboardKit
   swift run -c release swipe-bench ../../tools/corpus/swipes --misses --words
   swift run -c release swipe-bench ../../tools/corpus/swipes --grid     # L, F, E
   swift run -c release swipe-bench ../../tools/corpus/swipes --grid2    # coverage, turns, bulge
   swift run -c release swipe-bench ../../tools/corpus/swipes --adapt    # as typed live: context, revision, offset
   swift run -c release swipe-bench fit ../../tools/corpus/swipes        # refit every weight, held out by sentence
   swift run -c release swipe-bench ../../tools/corpus/swipes --weights 1,4,0.5,0.8,1,0.5,0.25   # S,L,F,E,C,T,B[,W,V,N]
   swift run -c release swipe-bench synth /tmp/synth.jsonl --count 3000  # synthetic strokes
   ```

   Always `-c release`: debug is ~50x slower and the grid multiplies it. The
   "as recorded on device" line is what the keyboard actually did at the time
   (whatever build); the "replayed" line is the current code. A decoder change
   is accepted when replayed top-1 goes up on the recorded set and the goldens
   in `GestureDecoderTests` still pass. Recordings are personal data — keep
   them in the gitignored `tools/corpus/`; commit only a small curated fixture
   if one is ever needed.

### Lessons (2026-12-23): what a corrected swipe teaches

`SwipeMemory` keeps the drawn path of every swipe the user corrected, with the
word they meant: picked from the bar, or entered after pressing the button
beside the bar (`InputController.beginCorrectingGesture`), which takes the
wrong word out and maps the next word entered. A later swipe within 0.8 key
pitches (mean over 24 points) brings the word back: among the first three after
one correction, usually first after two. A lesson that turns out wrong is
weakened the same way. Stored on the phone (`swipe_lessons`), up to 500 in use;
Settings › Суралцах › *Сурсан зүйлсийг арилгах* deletes them.

Replayed over the 1,990 strokes, correcting every miss (`--adapt --teach`):

|                                     | top-1 | written or offered |
|-------------------------------------|-------|--------------------|
| without lessons                     | 83.9% | 1,818              |
| **with lessons** (reach 0.8, 2/4/6) | 87.9% | 1,879              |
| same gains, reach 1.0               | 88.2% | —                  |

Reach 0.8 fixed 91 strokes and broke 2; reach 1.0 broke 9. The same twenty
sentences were recorded five times over, so words come back far more often than
in real typing: this shows that lessons help and do little harm, not how much
they will help.

### The vocabulary (2026-12-23)

110K words instead of 40K: every dictionary word seen at least 100 times
(`tools/refresh_words.py`). Names were the complaint: төгсбилэг, seen 419 times,
fell below the old cut, and being in the dictionary it was never promoted as
the user's own word either, so nothing they did could make it swipeable. Words
the user types often now also count as more frequent than the corpus has them
(`habitualFrequency`).

| list | top-1 on 1,990 strokes | decode (Mac) |
|------|------------------------|--------------|
| 40K  | 84.1%                  | 2.3 ms       |
| 110K | 83.9%                  | 5.4 ms       |

### Swipes that did nothing

Causes found by reading the touch path, not measured, since a swipe that never
starts left no recording:

* A swipe begun slowly on ш or ь was taken for a long press after 0.4 s and
  locked. Moving a third of a key now cancels the hold.
* A finger still on shift blocked the swipe. It no longer does.
* A swipe the system cut short (edge gestures near ф and й) was thrown away.
  From 2.5 key widths on it is now read as a word.
* The first swipe waited for the word list. It is now mapped from the file and
  read ahead when the keyboard appears.

A swipe that reads as no word is now recorded too (empty `committed`), in the
playground and, with *Засварыг бичиж авах* on, labelled by the word typed next.

### Third fit (2026-12-22): 1,990 owner strokes, three new terms

All five recorded builds (111, 116, 129, 130 eyes-free, 131), replayed the way
the keyboard types: context rerank, post-correction and the learned touch
offset on. `swipe-bench fit` replaces the grids: a softmax over each stroke's
shortlist, fitted for every weight at once, so a score difference reads as
log-odds. Folds are held out **by sentence**, not by session: the same twenty
sentences were recorded on every build, so session folds leak the words.

| decoder (1,990 strokes)                               | top-1     |
|-------------------------------------------------------|-----------|
| as recorded on the phone, builds 111–131              | 69.3%     |
| September weights + context, revision, offset         | 79.5%     |
| **third fit, on sentences it never saw**              | **84.1%** |

By build, with the shipped weights (fitted on all of it, so slightly
flattering): 87.0, 85.1, 85.6, 83.1, 79.9%.

What each term is worth, held out, without post-correction:

| terms                                                  | top-1 |
|--------------------------------------------------------|-------|
| September weights                                      | 75.3% |
| same terms, refitted                                   | 76.3% |
| + `warped` (location under time warping)               | 79.0% |
| + `visits` (keys passed in order)                      | 79.5% |
| + `length` (path length ratio), − coverage, − turns    | 79.9% |

* **Warping does help — beside the index-aligned distance, not instead of it.**
  The September test swapped one for the other and saw no gain. It costs more
  than all other terms together, so only the first pass's top 60 pay for it.
* Coverage and turn matching are off: `visits` and `length` say the same better.
* Tried and worth nothing: dwell time, pauses at letters, letter count,
  squared location, other loop bulges, a rerank deeper than 8.
* Limits: one person, one phone, twenty sentences. The held-out number says
  the weights carry to new *sentences*, not to new people.

### First real replay (2026-09-27): 384 owner strokes, 20 sentences

The owner recorded all twenty sentences on 0.1.0 (111). Replayed top-1 on
in-vocabulary samples (all 384 were in vocabulary):

| decoder                                                    | top-1 | top-3 |
|------------------------------------------------------------|-------|-------|
| shipped 0.1.0 (F 0.40, E 1.6)                              | 65.1% | 81.8% |
| synthetic retune, 0.1.1 (110) (F 0.15, coverage, bulge)    | 61.5% | 79.9% |
| refit on real strokes (L 4, F 0.5, E 0.8, C 1, T 0.5, B .25)| 70.8% | 85.7% |
| + trigram context rerank, λ 0.5, depth 8                   | 79.7% | 89.1% |

Held out by session (fit on ten, score the other ten, both directions):
66→74 and 64→69 for the refit alone, so the weights generalise.

What the strokes taught us, against the day-before assumptions:

* **Real fingers are much sloppier than the synthetic noise model**, so the
  frequency prior matters *more*, not less. The synthetic optimum (F 0.15)
  cost 3.6 points on real data. Never ship a synthetic fit.
* **Endpoints are off by 0.4–0.5 key widths on average**, p95 ≈ 1.2, only
  2% beyond the 1.9 prefilter radius. The prefilter is not the problem; the
  endpoint *weight* was, halved to 0.8.
* **No single channel to blame.** `--explain` on the 134 misses: frequency
  sinks 52, location 41, endpoints 41.
* **DTW alignment** for the location channel: no gain at 3x the cost. Kept
  behind `Weights.dtw`, off. (Superseded: see the third fit above.)
* **Context is the lever.** Swapping the unigram prior for the trigram's
  conditional probability on the shortlist (the same swap the typed-word
  ranking makes) fixed 38 misses and broke 3. `GestureContext.rerank`, wired
  into commit and preview. Caveat: the bench takes the previous words from
  the prompt; on the phone they are whatever was really typed, so expect a
  little less live.
* **What is left** (≈20%): identical-path twins (уулс/улс, зуны/зууны,
  зун/зуун) where even context often cannot help, short words with big
  endpoint misses (ус, цай, аав, уух), and long strokes whose middle wanders
  far from every template. The last class is where template matching ends
  and a learned decoder starts; the recordings are its training data.

### The ахад → ахмад report (2026-09-24), and what the data must decide

Reproduced synthetically before any recording existed. Facts:

* ахад is in the swipe vocabulary (rank 24,590, corpus count 1,679); ахмад is
  rank 1,227 (104,891) — a **62x** frequency gap, worth ln 62 × 0.40 ≈ **1.65**
  score points to ахмад before geometry is consulted.
* On a **perfect** ахад trace the decoder answers **ард** (641K) first, ахад
  second, ахмад fourth. The reversal а→х→а lies along one row: after
  arc-length resampling it is a flat line from а to д that passes over х and р
  anyway, so ахад, ард and аад have near-identical location *and* shape
  channels and frequency decides. Same-row reversals are close to invisible to
  SHARK2 on this layout.
* A human does not draw a reversal as a zero-area line: the finger loops. м
  sits directly under the а/х boundary. Synthetically dipping the loop 20 pt
  (half a row) already puts ахмад above ахад; at 40 pt ахмад wins outright.
  That is almost certainly the owner's stroke.

### Synthetic first pass (2026-09-24) — what changed and why it is provisional

Before any recording existed, `swipe-bench synth` generated strokes with a
human-ish noise model (per-key landing scatter with a downward bias, point
jitter, a loop at same-row reversals, mostly downward) over four sets:
3,000 frequency-sampled words, 1,255 prompt words, a sloppier 3,000
(jitter ×2, landing ×2, bigger loops), and 1,200 of the known hard pairs.
Grid results, top-1 on in-vocabulary samples:

| weights                                   | base  | prompts | sloppy | hard  |
|-------------------------------------------|-------|---------|--------|-------|
| shipped until 109: F 0.40                 | 86.0% | 88.9%   | 71.8%  | 41%   |
| F 0.15                                    | 93.0% | 93.6%   | 79.7%  | 62%   |
| F 0.15 + coverage 1.0 + loop bulge 0.25   | 94.0% | 94.6%   | 79.7%  | 68.5% |

So the **frequency prior was the problem**: 0.40 → 0.15 is worth 7 points
everywhere and holds on the sloppy set (F 0.10–0.30 are all within a point
there). Coverage and the loop bulge add about a point each. The turn term
separates эхэд from ард-like flat paths but trades эхэнд for it; left at 0.
Defaults set that day: F 0.15, coverage 1.0, loop bulge 0.25, turns 0 —
**superseded by the real-data refit above**; kept here as the record of a
synthetic fit that did not transfer.

Caveats, in order of seriousness. (1) The loop bulge was tuned on strokes
whose loops I invented; that result is circular until real strokes replay.
(2) The noise model may be optimistic; on real fingers the best F may sit
higher — the sloppy set says the penalty for guessing 0.15 is small either
way. (3) What is left in the hard set is now the irreducible class:
байнаа/байна, уулс/улс, зун/зуун, уусан/усан are identical paths and only
context can pick the rarer one; тэнд/тэд and өндөг/өгдөг have the extra
letter *on* the path (dwell time might help, geometry cannot). ахад went
50/50 → 13/50 missed.

Candidate fixes still open, in the order to test against recordings:

1. **Re-fit F, coverage, bulge on real strokes** (`--grid`, `--grid2`), split
   by session. Expect F to move; accept whatever the held-out half says.
2. **Turn features** (`turns` weight, implemented, default 0): retest on real
   data — the synthetic trade-off may not exist with real loops.
3. **Dwell time.** Recordings carry timing; the finger slows on intended
   letters. A dwell-weighted location channel is the only geometric lever
   left for the letter-on-the-path class (тэнд/тэд).
4. **Context LM rerank** (Phase 2). "миний ахад" vs "миний ахмад" is exactly a
   trigram call, and it is already on device; also the only fix for the
   identical-path twins.

Background reading and the evidence behind every number here: see the research
notes in this file's *Sources* section. The two load-bearing measurements we
made ourselves are in `tools/gesture_clarity.py` (currently untracked).

## What we already know (don't re-derive)

* **Feasibility: green.** Our layout's gesture clarity at a 40K lexicon is
  2.343 mm, versus 2.390 mm for English QWERTY in the CHI 2015 paper — parity.
  At 100K it degrades 18% to 1.914 mm. On recorded strokes that costs almost
  nothing (*The vocabulary*, below), so the list now holds 110K.
* **Long vowels are not the blocker we feared.** Repeated-letter collisions
  (бол/боол, байна/байнаа) are 4.83 of our 6.89% identical-gesture rate and
  carry 13.8% of typing frequency mass, but 94% of that mass belongs to the
  more frequent member, so frequency alone decodes it. Irreducible residual is
  ~1% of typed words. Geometry *provably* cannot do better — shape plus both
  endpoints still leaves repetition variants confusable (Kristensson Table 4.1).
* **The shape channel costs us less than it costs English.** Measured on our
  layout at a 40K lexicon: shape-only collisions 7.84%, shape plus both
  endpoints 6.92%, location-only 6.86%. On a length-matched English Qwerty
  lexicon the shape channel collides 1.37x as often as location; on Mongolian
  only 1.14x, because our words are much longer (mean 7.8 letters vs 5.7) and
  long paths keep their shape distinctive under scale normalisation. Practical
  consequence: constraining shape matches by both endpoints — which is what
  SHARK2's pruning does anyway — lands at essentially the same ambiguity as the
  location channel, so the two-channel scorer adds no ambiguity of its own.
  Reproduce with `tools/gesture_clarity.py --table`.
* **A neural decoder eventually beats template matching**, by a lot, and more
  so on Cyrillic (FUTO 2026: 85.90% vs 59.31% top-1 on held-out JCUKEN). It
  also fits: 635K params, 2.5 MB fp16, 2.78 ms end-to-end. So SHARK2 is the
  baseline, not the target.
* **щ and ъ have no base-layer key** (long-press only on ш/ь), so words with
  them are swiped over ш and ь (`GestureDecoder.collapse`); a hyphen is passed
  over without a stop.

## Phase 0 — Measure before building

No UI work. Both items are tooling and answer questions that change later phases.

1. ~~**Extend `tools/gesture_clarity.py` to the shape channel.**~~ **DONE** —
   see the shape-channel bullet above. `--table` prints the Kristensson Table
   4.1 grid for either layout. Validated against the paper on a length-matched
   English lexicon: 1,352 words on shape vs its published 1,461, and 458
   colliding sets on shape+both vs its 537 "pairs" — the two published figures
   use different conventions (words vs pairs), which the tool now reports
   separately. Fixed a real bug while doing it: the collision test used exact
   float equality, which undercounted because a repeated letter adds a
   zero-length segment that perturbs arc-length interpolation in the last bits.
   Identical-gesture rate at 40K was 5.91%, corrected to 6.89% (the extra
   collisions were mostly the geometry class, 1.05% → 2.05%). No conclusion
   changed.
2. **Build a trace-replay harness.** Acquire Yandex Cup 2023 NeuroSwipe
   (Cyrillic JCUKEN) and How We Swipe (MIT, `osf.io/sj67f`). Caveats: How We
   Swipe logs carry **no key-center coordinates**, so geometry must be
   reconstructed from `github.com/luileito/swipetest`; filtering is mandatory
   (21,133 of 109,275 gestures are flagged errors); use raw `swipelogs.zip`,
   not the aggregate TSVs.

   **Calibration trick:** NeuroSwipe is Russian words on a JCUKEN layout, so it
   can't score Mongolian accuracy — but it *can* validate our decoder
   mechanics. Configure the decoder with JCUKEN + a Russian lexicon and check
   we land near FUTO's published 59.31% tuned-SHARK2 figure. If we're far off,
   the bug is ours, and we find that out before blaming Mongolian.

## Phase 1 — Gesture capture and a naive decoder (first device batch)

Goal: something the owner can swipe on their iPhone, opt-in, to judge feel.
Accuracy is explicitly *not* the goal of this phase.

**Capture.** `KeyboardView` already owns raw `touchesBegan/Moved/Ended` with a
`keyView(at:)` hit test (`KeyboardView.swift:263-420`) — that's the insertion
point. On a touch starting on a letter key, arm swipe mode once movement
exceeds ~one key width; below that it stays a normal tap. Record
`(point, timestamp)`. Add a fading trail (`CAShapeLayer`). Emit via a new
`onGesture: (([GesturePoint]) -> Void)?` closure, matching the existing
`onKey` / `onCursorMove` style.

Interaction guards — swipe mode must **not** arm on: the space-bar cursor drag,
long-press alternates, shift, backspace, or the globe key.

**Decoder v0.** Templates precomputed at dictionary-build time
(`tools/build_dictionary.py`): top ~40K words, key sequence with consecutive
duplicates collapsed, bucketed by (first key, last key). Score with the
**linear** weighted sum (Kristensson Eq. 4.20), not the Gaussian product — it
grid-searches more easily and blends additively with a log-probability LM term
later. Starting weights from FUTO's tuned baseline: **shape 1.0, location 2.99,
frequency prior 0.40, endpoint prune θ = 0.20**. Resample to 40 points.

Endpoint pruning is a **heuristic, not lossless** — sloppy endpoints can drop
the right word. Implement a widened second pass when the first yields nothing
confident.

**Commit semantics.** On finger-up: insert top candidate + auto-space, put
alternatives in the existing suggestion bar, and make backspace-immediately-
after revert to alternatives (same pattern as backspace-undo-autocorrect).
Handle mixed tap-then-swipe composition and swipe-cancel (finger ends on
backspace).

Ship behind a Settings/Lab toggle, default off.

## Phase 2 — Language model integration

Reuses what we already own (`ContextModel`, `InputController.precedingWords`).

1. **Rerank** the top-N shortlist with the KenLM trigram. Extend
   `SuggestionEngine` with a gesture entry point alongside
   `suggestions(forCurrentWord:context:)`.
2. **Repetition equivalence classes.** Never generate distinct templates per
   repetition count (they're identical after resampling anyway). Collapse
   repetition variants into one class ranked by KenLM + frequency, and add a
   `build_dictionary.py` pass that drops junk repetition variants from the 40K
   swipe list — this is Gboard's documented approach (optional repeated key in
   the lexicon transducer plus a curated vocabulary).
3. **LM-aware pruning** (more invasive, do after 1–2 land). Push KenLM *prefix*
   scores into trie/template pruning so low-probability branches die early.
   Gboard prunes on combined LM + spatial score *during* input rather than
   reranking at the end; this is the cheap approximation of that.

## Phase 3 — Post-correction

Highest measured return of anything in the literature: revising an
already-committed word once the *next* word arrives cut gesture WER 11.51% →
9.20% (~20% relative), versus 11.90% → 11.51% for an entire FST decoder
rewrite. We already own the LM this needs.

Don't hard-commit on space; keep the previous gesture-word revisable until the
following word is decoded. Care needed around the proxy shadow state
(corrections are `deleteBackward` × n + `insertText`) and the existing
backspace-undo path.

**Built (2026-10-04).** `GestureContext.revise`: when a swipe directly
follows another swipe (nothing typed, tapped or deleted in between, same
sentence), each of the previous swipe's top 4 candidates is paired with the
new swipe reranked behind it, and pairs compete on summed scores. The
previous word is rewritten only if the best pair beats the kept one by 0.5.
`InputController.revisableGesture` / `reviseGesture(to:)` do the text edit
(case and leading space kept, still deletes whole); a revision is recorded on
the next sample as `revisedPrevious`.

Live baseline first: 0.1.1 (129), same decoder as 117, recorded **78.3%**
as-recorded top-1 on 396 fresh strokes (116 was 69.2% before the context
fix). The bench's `--post` replays sessions in order with the simulation's
own text as context (off ≈ live: 78.0%):

| Strokes | Off | On (breadth 4, margin 0.5) | Revisions | Fixed | Broken |
|---|---|---|---|---|---|
| 759 (111+116, tuned on) | 77.1% | 80.6% | 32 | 25 | 2 |
| 396 (129, held out) | 78.0% | 81.8% | 19 | 14 | 1 |

`--post-grid` sweeps breadth × margin: margin 0 adds about a point more but
breaks several correct words; 1.0+ gives most of the gain back. Typical
fixes: зүүн→зүг, ортой→орой, тогтоох→тоглох, цэцэн→цэцэг, байтал→байвал.
Not yet: revising after an explicit space or a typed next word.

### Eyes-free strokes and the learned touch offset (2026-10-04)

20 sessions on 0.1.1 (130) swiped mostly without looking (tagged in the
corpus's `conditions.tsv`): 62.1% as first written, 64.6% after
post-correction (`--post` reproduces 64.6% exactly). The strokes drift
**down**: start/end points sit 0.39 key heights below the intended keys
(0.14 when watching), median endpoint miss 0.61 vs 0.40 keys, little
sideways change. A fixed upward shift of 0.35 heights lifts eyes-free to
78.3% but costs watched swiping 1.5 points, so the shift is learned instead.

`TouchOffset`: after each committed swipe, `dy` moves 10% of the way towards
how far that stroke's first and last points sat below the written word's
first and last keys (outliers a key or more off are ignored; ±0.5 bound);
every stroke is shifted by it before decoding. **Vertical only**: learning
sideways too ran away (shifting sideways makes the decoder pick words that
confirm the shift; dx climbed to +0.3–0.5 against a measured +0.1, and
watched accuracy dropped). Stored in the extension's own defaults (no Full
Access needed); samples record raw points plus the offset used. `--adapt`
replays with it, sessions in recording order:

| Strokes (post-correction on) | Without offset | With offset |
|---|---|---|
| 111 (384) | 82.3% | 82.3% |
| 116 (415) | 79.8% | 80.2% |
| 129 watched (396) | 81.8% | 82.6% |
| 130 eyes-free (396) | 64.6% | 77.5% |
| All 80 sessions in order (1,454) | 76.7% | 80.5% |

**Live on 0.1.1 (131), 2026-10-06**, 20 sessions / 399 strokes, eyes-free
(assumed; tagged in `conditions.tsv`): **75.4%** after revisions (71.7% as
first written; 24 revisions, 17 fixed, 2 broken), against 64.6% eyes-free on
130. Replaying with the recorded offsets gives 74.9%, so bench and phone
agree. This round's raw drift was only 0.19 key heights (130: 0.39), and the
learned offset sat at about 0.2 — a fixed 0.2 scores the same 75.4%, 0.3 or
0.4 worse — so the learner tracked the habit rather than undershooting. What
remains is scatter, not bias: 18% of stroke ends still land more than a key
from the intended key, and 55 of the 98 misses never reach the decoder's 8
candidates.

## Phase 4 — Decision gate: neural or not

Run **the ablation nobody has published**: our SHARK2 + trigram rerank versus a
neural decoder, on replayed traces. Every published SHARK2 baseline has either
no LM or only a unigram, so our configuration is genuinely unmeasured — the gap
may be much smaller than the headline numbers suggest.

If the gap justifies it, evaluate FUTO's 635K layout-agnostic encoder. **Two
blockers to resolve first:** the model's license was never verified (the corpus
is MIT; FUTO's *app* code is source-available under FUTO's own licence, which
is not the same thing), and it ships for ExecuTorch, not Core ML. Fallback is
training our own small bidirectional encoder on synthetic traces plus
NeuroSwipe — Google's 2015 work trained on synthetic traces successfully.

## Cross-cutting

* **Memory.** Templates go in a mmap'd binary resource, not the heap; the
  extension jetsam cap is ~66-70 MB and bundled resources are already ~41 MB.
* **Tests.** Golden path→word cases in the style of the existing correction
  goldens; latency bench alongside the current release bench (load ~24 ms,
  suggestions 0.2–3.9 ms/keystroke); real traces come from the playground and
  are replayed with `swipe-bench` (see *Measuring the decoder* above).
* **Device rounds.** Swipe feel cannot be judged in the simulator. Follow the
  owner-reporting protocol in `docs/RELEASING.md`.
* **Concurrent sessions.** Multiple Claude sessions work this repo and a commit
  race has already swallowed staged files once — see `CLAUDE.md`. Commit in one
  atomic step and verify HEAD afterwards.

## Sources

* Smith, Bi & Zhai, *Optimizing Touchscreen Keyboards for Gesture Typing*,
  CHI 2015 — the gesture-clarity metric `tools/gesture_clarity.py` implements.
  Layout-optimization advice does **not** apply to us (we mirror the iOS system
  Mongolian layout 1:1, and the paper's own data shows novel layouts more than
  double initial entry time).
* Kristensson & Zhai, *SHARK2*, UIST 2004; Kristensson doctoral dissertation
  2007 (`pokristensson.com/pubs/`) — decoder specification, channel fusion
  (Eqs. 4.11-4.13), the linear alternative (Eq. 4.20), Table 4.1 ambiguity
  ceiling.
* Ouyang, Rybach, Beaufays & Riley, arXiv:1704.03987, and *Neural Search Space
  in Gboard Decoder*, arXiv:2410.15575 — production C∘L∘G FST architecture,
  optional-repeated-key handling, post-correction WER numbers, 30k LM
  vocabulary against a 170k lexicon.
* FUTO Swipe, arXiv:2606.25247 — tuned SHARK2 baseline weights, neural-vs-
  template numbers incl. held-out Cyrillic, model size and latency. One month
  old, not peer reviewed, unreplicated.
* CHI 2025, PMC12723528 — 32-point resampling, short-word accuracy collapse,
  why the LLM route doesn't fit (293 MB, 59 ms).
* Data: `swipe.futo.org` (MIT), How We Swipe `osf.io/sj67f` (MIT),
  Yandex Cup 2023 NeuroSwipe (Kaggle, Cyrillic JCUKEN).

**Transfer risk:** every accuracy number in the literature is English QWERTY or
Russian JCUKEN. None is Mongolian, none uses a 40K lexicon with trigram
reranking, none is iOS. Do not quote FUTO's 59.31% as a MonKeyboard prediction.
