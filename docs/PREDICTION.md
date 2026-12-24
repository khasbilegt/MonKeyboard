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

`--dump` lists the correct words that were changed. The sentences are tidier
than chat, and the slips are made up: read the numbers as a comparison between
two versions, not as what a person would get.

| 2026-12-24                                    | Before | After |
|-----------------------------------------------|--------|-------|
| Key presses saved by completions              | 30.5%  | 36.3% |
| Slips fixed by the space bar                  | 73.5%  | 78.9% |
| Slips whose word is in the bar                | 90.7%  | 90.6% |
| Correct words changed by the space bar        | 0.40%  | 0.48% |
| Right word among the three next words         | 17.8%  | 17.8% |
| One keystroke on a Mac, median / worst        | 0.5 / 13 ms | 0.9 / 12 ms |

## The rules

* **A long list of completions, then context.** The lookup returns the most
  common words with that beginning; the trigram then ranks them. With 6 to
  choose from, "би чамд ха" offered хамгийн and хамт. With 100 it offers
  хайртай.
* **One slot for a completion.** Close corrections used to take both slots in
  mid-word. The runner-up now gives way to the best completion, unless that
  scores more than 4 nats below it.
* **Weakly known words give way.** A word that only the case grammar vouches
  for, or a registry name never seen in text, is replaced when another word is
  4 nats likelier. The grammar accepted 6.8% of made-up slips and was needed
  for 0.3% of real words. This narrows the older rule that a valid form is
  never corrected; the owner agreed to it on 2026-12-24.
  * What stands: words the user added, finished three times or kept by tapping
    the quoted word; anything capitalized in mid-sentence; registry names at
    the start of a sentence.
  * What it costs: 10% of rare registry names typed in mid-sentence without a
    capital are changed the first time, and a few real words the dictionary
    lacks (болзсон, дурд, харина).
* **The Latin layer** keeps the old ranking (`repairsLatin`). Its weights were
  set on it, and it has not been measured.

## Tried, not worth it

* **More words.** The dictionary already has 98.2% of the words in the text.
* **All rare words (count under 100) as weakly known.** Two more slips in a
  hundred fixed, for 1.7 to 2.6 times as many correct words changed.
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
