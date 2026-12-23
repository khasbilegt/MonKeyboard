#!/usr/bin/env python3
"""Find misspellings that got into main.dict from the corpus.

A candidate is a word one slip (neighbouring key, wrong vowel, ь/ъ, ш/щ,
dropped, doubled, extra or swapped letter) from a word at least --ratio times
more common, that Mongolian grammar cannot build from a common stem and that
is not a known name, clan, place or word form.

    python3 tools/find_typos.py --known DIR > candidates.tsv

DIR holds plain-text files, one known word per line (personal names, clan
names, districts, UniMorph forms); without it real names show up as
candidates. The output is a reading list, not a verdict: confirmed rows go to
tools/denylist.txt, real words to tools/lists/keep-words.txt (which this
script then leaves out), doubtful ones to tools/review-words.tsv. Then run
tools/refresh_words.py. About a minute on 8 cores.
"""

import argparse
import functools
import pathlib
from multiprocessing import Pool

import morphology_prototype as morphology
from encode_lexicon import read_mkd1

HERE = pathlib.Path(__file__).resolve().parent
MAIN = HERE.parent / "Packages/MonKeyboardKit/SharedData/main.dict"
ROWS = ["фцужэнгшүзке", "йыбөахролдпю", "ячёсмитьв"]
LETTERS = "абвгдеёжзийклмнопрстуфхцчшщъыьэюяөү"
VOWELS = "аэоөуүиыйяеёюь"
_at = {c: (r, i + (1.5 if r == 2 else 0)) for r, row in enumerate(ROWS) for i, c in enumerate(row)}
NEAR = {a: {b for b, (rb, xb) in _at.items() if b != a and abs(ra - rb) <= 1 and abs(xa - xb) <= 1}
        for a, (ra, xa) in _at.items()}
FREQ = {}


def slips(word):
    """Every word `word` could be a slip of, with the kind of slip."""
    for i, c in enumerate(word):
        left, right = word[:i], word[i + 1:]
        for d in NEAR.get(c, ()):
            yield left + d + right, "near"
        if c in VOWELS:
            for d in VOWELS:
                if d != c and d not in NEAR.get(c, ()):
                    yield left + d + right, "vowel"
        if c in "ьъ":
            yield left + ("ъ" if c == "ь" else "ь") + right, "sign"
        if c in "шщ":
            yield left + ("щ" if c == "ш" else "ш") + right, "sign"
        yield left + right, "double" if i and word[i - 1] == c else "extra"
        if i + 1 < len(word) and word[i + 1] != c:
            yield left + word[i + 1] + c + word[i + 2:], "swap"
    for i in range(len(word) + 1):
        for c in LETTERS:
            yield word[:i] + c + word[i:], "omitted"


@functools.lru_cache(20000)
def noun_forms(stem):
    try:
        return frozenset(morphology.full_set(stem))
    except Exception:
        return frozenset()


@functools.lru_cache(20000)
def verb_forms(infinitive):
    try:
        return frozenset(morphology.verb_full_set(infinitive))
    except Exception:
        return frozenset()


def is_form(word):
    """Whether grammar builds `word` from a stem far more common than it."""
    need = max(300, 20 * FREQ[word])
    for cut in range(len(word) - 1, 1, -1):
        if FREQ.get(word[:cut], 0) >= need and word in noun_forms(word[:cut]):
            return True
    for cut in range(len(word), 1, -1):
        for link in ("", "а", "э", "о", "ө", "и"):
            verb = word[:cut] + link + "х"
            if verb != word and FREQ.get(verb, 0) >= need and word in verb_forms(verb):
                return True
    return False


def load(ratio):
    FREQ.update(read_mkd1(MAIN))
    globals()["RATIO"] = ratio


def check(chunk):
    found = []
    for word in chunk:
        count, best = FREQ[word], (0, "", "")
        for other, kind in slips(word):
            other_count = FREQ.get(other, 0)
            if other_count >= RATIO * count and other_count > best[0]:
                best = (other_count, other, kind)
        if best[0] and not is_form(word):
            found.append((word, count, best[1], best[0], best[2]))
    return found


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--known", type=pathlib.Path)
    ap.add_argument("--ratio", type=int, default=300)
    args = ap.parse_args()

    known = set((HERE / "lists/keep-words.txt").read_text(encoding="utf-8").split())
    for path in args.known.iterdir() if args.known else ():
        known |= {line.strip().lower() for line in path.read_text(encoding="utf-8").splitlines()}
    words = [w for w in read_mkd1(MAIN) if len(w) >= 4 and "-" not in w and w not in known]
    with Pool(8, load, (args.ratio,)) as pool:
        rows = [r for part in pool.imap(check, [words[i:i + 2000] for i in range(0, len(words), 2000)]) for r in part]
    print("word\tcount\tsuggested_correction\tcorrection_count\tslip")
    for row in sorted(rows, key=lambda r: -r[3] / r[1]):
        print(*row, sep="\t")
