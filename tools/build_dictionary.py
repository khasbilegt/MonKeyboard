#!/usr/bin/env python3
"""Build MonKeyboard's main.dict from Leipzig corpus sentence files.

Pipeline: tokenize → count → filter → drop confusion-typo shadows → encode.

Usage:
    python3 build_dictionary.py corpus/*/**-sentences.txt
    (writes words.tsv for inspection and main.dict for the app)

Binary format must match BinaryLexicon.swift (MKD1, little-endian).
"""

import re
import struct
import sys
from collections import Counter
from pathlib import Path

MONGOLIAN = re.compile(r"^[а-яёөү]+(?:-[а-яёөү]+)?$")
TOKEN = re.compile(r"[а-яёөүА-ЯЁӨҮ]+(?:-[а-яёөүА-ЯЁӨҮ]+)?")

MIN_FREQ = 3
MIN_LEN = 2
MAX_LEN = 24
MAX_WORDS = 300_000

# Pairs users habitually mistype; corpus text contains these typos too, and a
# typo present in the dictionary can never be autocorrected.
CONFUSIONS = [("ө", "о"), ("ү", "у"), ("й", "и"), ("ь", "ъ"), ("е", "э")]
SHADOW_RATIO = 30  # variant must be 30× rarer than canonical to be dropped
SHADOW_MAX_FREQ = 200  # never drop words more frequent than this


def confusion_variants(word: str):
    """All single-substitution confusion variants of `word`."""
    for a, b in CONFUSIONS:
        for x, y in ((a, b), (b, a)):
            start = 0
            while (i := word.find(x, start)) != -1:
                yield word[:i] + y + word[i + 1:]
                start = i + 1


def main(paths):
    counts = Counter()
    lines = 0
    for path in paths:
        with open(path, encoding="utf-8") as f:
            for line in f:
                # Leipzig format: "<id>\t<sentence>"
                sentence = line.split("\t", 1)[-1]
                for token in TOKEN.findall(sentence):
                    counts[token.lower()] += 1
                lines += 1
    print(f"tokenized {lines:,} sentences, {len(counts):,} raw forms")

    words = {
        w: c for w, c in counts.items()
        if c >= MIN_FREQ and MIN_LEN <= len(w) <= MAX_LEN and MONGOLIAN.match(w)
    }
    print(f"after basic filters: {len(words):,}")

    # Drop rare words that are confusion-variants of much more frequent ones —
    # they're almost certainly typos in the corpus (саин shadowing сайн).
    shadows = set()
    for w, c in words.items():
        if c > SHADOW_MAX_FREQ:
            continue
        for v in confusion_variants(w):
            canonical = words.get(v)
            if canonical and canonical >= c * SHADOW_RATIO:
                shadows.add(w)
                break
    for w in shadows:
        del words[w]
    print(f"dropped {len(shadows):,} confusion shadows → {len(words):,}")

    top = dict(sorted(words.items(), key=lambda kv: -kv[1])[:MAX_WORDS])

    out_dir = Path(__file__).parent
    with open(out_dir / "words.tsv", "w", encoding="utf-8") as f:
        for w, c in sorted(top.items(), key=lambda kv: -kv[1]):
            f.write(f"{w}\t{c}\n")

    # Encode MKD1 (sort by UTF-8 bytes to match Swift's binary search).
    entries = sorted(top.items(), key=lambda kv: kv[0].encode("utf-8"))
    blob = b""
    offsets = [0]
    freqs = []
    for w, c in entries:
        blob += w.encode("utf-8")
        offsets.append(len(blob))
        freqs.append(min(c, 0xFFFFFFFF))

    dict_path = out_dir.parent / "Packages/MonKeyboardKit/Sources/MonKeyboardKit/Resources/main.dict"
    with open(dict_path, "wb") as f:
        f.write(b"MKD1")
        f.write(struct.pack("<III", len(entries), len(blob), 0))
        f.write(struct.pack(f"<{len(offsets)}I", *offsets))
        f.write(struct.pack(f"<{len(freqs)}I", *freqs))
        f.write(blob)

    size_mb = dict_path.stat().st_size / 1e6
    print(f"wrote {dict_path.name}: {len(entries):,} words, {size_mb:.1f} MB")


if __name__ == "__main__":
    main(sys.argv[1:])
