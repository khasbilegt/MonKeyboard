# Typed-word suggestions — what was measured

How `CorrectionEngine` picks the bar's two candidates and what the space bar
replaces, with the numbers behind the rules. Swiping has its own file
(`SWIPE.md`).

## The benchmark

```sh
# Reference text: Tatoeba's Mongolian sentences (CC BY 2.0 FR), 2,801 of them on
# 2026-12-24. Kept out of git: tools/corpus/ is ignored.
mkdir -p tools/corpus/text
curl -fsS https://downloads.tatoeba.org/exports/per_language/mon/mon_sentences.tsv.bz2 \
  | bunzip2 > tools/corpus/text/tatoeba-mn.tsv

cd Packages/MonKeyboardKit
swift run -c release swipe-bench predict ../../tools/corpus/text/tatoeba-mn.tsv   # about a minute
```

`--dump` lists the correct words that were changed. `--forms` measures only the
words the case grammar alone accepts; they are rare, so give it more text (OPUS
`TED2020` and `QED`, `mono/mn.txt.gz`, 596,000 words together).

The sentences are tidier than chat, and the slips are made up: read the numbers
as a comparison between two versions, not as what a person would get.

| 2026-12-24                                    | Before | After |
|-----------------------------------------------|--------|-------|
| Key presses saved by completions              | 30.5%  | 36.2% |
| Slips fixed by the space bar                  | 73.5%  | 79.3% |
| Slips whose word is in the bar                | 90.7%  | 90.7% |
| Correct words changed by the space bar        | 0.40%  | 0.45% |
| Right word among the three next words         | 17.8%  | 17.8% |
| One keystroke on a Mac, median / worst        | 0.5 / 13 ms | 0.8 / 13 ms |

## The rules

* **A long list of completions, then context.** The lookup returns the most
  common words with that beginning; the trigram then ranks them. With 6 to
  choose from, "би чамд ха" offered хамгийн and хамт. With 100 it offers
  хайртай.
* **One slot for a completion.** Close corrections used to take both slots in
  mid-word. The runner-up now gives way to the best completion, unless that
  scores more than 4 nats below it.
* **Weakly known words give way.** A word that only the case grammar vouches
  for, or a registry name never seen in text (count 30: 198,723 words, against
  some 3,600 at each count beside it), is replaced when another word is one slip
  away and 4 nats likelier. This narrows the older rule that a valid form is
  never corrected; the owner agreed to it on 2026-12-24.
  * Why: the grammar accepted 6% of made-up slips, and is needed for 0.3 to 0.5%
    of real words, many of them misspelled themselves (америкын, болхоор).
  * What stands: words the user added, finished three times or kept by tapping
    the quoted word; anything capitalized in mid-sentence; registry names at
    the start of a sentence; everything without Full Access, where no word can
    be taught.
  * What it costs: 18% of the grammar-only words in TED and QED were changed.
    Most looked like misspellings (read from a sample); real words among them
    were слайд → сайд, теоремд →
    теорем, тэнцүүг → тэнцүү. Of rare registry names in mid-sentence without a
    capital, 2.8%.
  * One slip, not any distance: without that limit 22% were changed, and twice
    as many slips became another wrong word (слотууд → сайтууд).
* **The Latin layer** keeps the old ranking (`repairsLatin`). Its weights were
  set on it, and it has not been measured.

## Tried, not worth it

* **More words.** The dictionary already has 98.2% of the words in the
  everyday sentences, and 96.3% of those in TED and QED talks.
* **All rare words (count under 100) as weakly known.** Two more slips in a
  hundred fixed, for 1.7 to 2.6 times as many correct words changed.
* **Weighing a form by how common its stem is.** Changes fewer real forms (13.6%
  against 18.4%) but fixes fewer slips, and has to try every stem on each
  keystroke.
* **The trigram for the first word of a sentence.** Right 7.8% of the time; the
  fixed list of starters 23.7%. The corpus starts its sentences like news.

## Next

* **Next words from the trigram at run time.** With two words before, 21.9%
  against the table's 18.0%; with one, 12.8% against 11.0%.
* **Learn how the user starts sentences.** `PersonalModel` records no pair for a
  first word.
* **Everyday text.** 7,300 words of similar text on top of the trigram took the
  next word from 17.4% to 25.6%. A rebuild needs the raw corpus, `words.tsv`
  and the KenLM tools again, and `corpus/tugstugi`, without which
  `build_dictionary.py` silently leaves out names and abbreviations.
* **Where the finger landed.** Every neighbouring key costs the same today. No
  tap positions are recorded to test anything else on.
