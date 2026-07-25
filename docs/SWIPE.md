# Swipe (gesture) typing — implementation plan

Status: **not started.** Research done 2026-07-25; nothing in the shipping code
yet. Device and TestFlight are both on 0.1.0 (82).

Background reading and the evidence behind every number here: see the research
notes in this file's *Sources* section. The two load-bearing measurements we
made ourselves are in `tools/gesture_clarity.py` (currently untracked).

## What we already know (don't re-derive)

* **Feasibility: green.** Our layout's gesture clarity at a 40K lexicon is
  2.343 mm, versus 2.390 mm for English QWERTY in the CHI 2015 paper — parity.
  At 100K it degrades 18% to 1.914 mm, which is why the vocabulary is capped.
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
* **щ and ъ have no base-layer key** (long-press only on ш/ь), so words
  containing them are unswipeable: 102 of the top 40K. Needs a tap fallback.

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
  suggestions 0.2–3.9 ms/keystroke); the Lab app is the natural trace-recording
  harness.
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
