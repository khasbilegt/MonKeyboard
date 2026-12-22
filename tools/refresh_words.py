#!/usr/bin/env python3
"""Apply tools/denylist.txt to the shipped word lists, in place.

    python3 tools/refresh_words.py

Takes denied words out of main.dict and next-words.tsv, puts the words of
lists/added-words.txt in, and writes swipe-words.tsv anew from main.dict. Use this after editing the denylist: a
full tools/build_dictionary.py run needs the corpus and changes everything
else too. A word taken off the denylist comes back only with a full build.
"""

import pathlib

from encode_lexicon import read_mkd1, write_mkd1

HERE = pathlib.Path(__file__).resolve().parent
DATA = HERE.parent / "Packages/MonKeyboardKit/SharedData"

# Swiping can only write words from swipe-words.tsv. Below this count they are
# mostly misspellings, which take strokes away from real words; docs/SWIPE.md
# has the measurements.
SWIPE_MIN_COUNT = 100
VOWELS = set("аэиоуөүыеёюяйь")  # ь for "нь", the most common word


def swipeable(word):
    parts = word.split("-")
    if len(parts) > 1 and word != "и-мэйл" and any(len(p) < 3 for p in parts):
        return False  # "5-р", "тв-ийн": typed, never swiped
    return len(set(word) - {"-"}) >= 2 and bool(VOWELS & set(word))


def write_swipe_words(path, words):
    """`words`: dict word -> count. Returns the number of entries."""
    swipe = [(w, c) for w, c in words.items() if c >= SWIPE_MIN_COUNT and swipeable(w)]
    swipe.sort(key=lambda e: (-e[1], e[0]))
    pathlib.Path(path).write_text("".join(f"{w}\t{c}\n" for w, c in swipe), encoding="utf-8")
    return len(swipe)


def add_words(words, denied):
    """Words people added in the app, common enough to be swiped."""
    for line in (HERE / "lists/added-words.txt").read_text(encoding="utf-8").splitlines():
        word = line.split("#")[0].strip()
        if word and word not in denied:
            words[word] = max(words.get(word, 0), SWIPE_MIN_COUNT)


def main():
    denied = set()
    for line in (HERE / "denylist.txt").read_text(encoding="utf-8").splitlines():
        word = line.split("#")[0].strip()
        if word:
            denied.add(word)

    words = read_mkd1(DATA / "main.dict")
    kept = {w: c for w, c in words.items() if w not in denied}
    add_words(kept, denied)
    write_mkd1(DATA / "main.dict", kept)
    print(f"main.dict: {len(words):,} -> {len(kept):,} words")

    lines = []
    for line in (DATA / "next-words.tsv").read_text(encoding="utf-8").splitlines():
        word, _, followers = line.partition("\t")
        followers = [f for f in followers.split(" ") if f not in denied]
        if word not in denied and followers:
            lines.append(word + "\t" + " ".join(followers))
    (DATA / "next-words.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"next-words.tsv: {len(lines):,} words")

    count = write_swipe_words(DATA / "swipe-words.tsv", kept)
    print(f"swipe-words.tsv: {count:,} words")


if __name__ == "__main__":
    main()
