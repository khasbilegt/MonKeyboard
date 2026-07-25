#!/usr/bin/env python3
"""Second stage: drop morphologically valid words from the suspicious list.

`audit_dictionary.py` finds entries that sit one edit from a much more frequent
word. On its own that is far too blunt for Mongolian, because inflection makes
REAL words systematically one edit apart — тухай/тухайд, олон/олонд/олонх,
нутгийн/нутгийг, монголын/монголыг all differ by a single character, so a
frequency ratio flags valid case forms as typos. Measured: nearly every
high-frequency tier-C row from stage one is a real word.

This stage asks the question the ratio cannot: **is the suspect a form the
Mongolian grammar actually generates from a known stem?** It reuses the
validated generators in `morphology_prototype.py` (nominal template
STEM(+PL)(+CASE)(+REFL) at 97% UniMorph recall / 0.5% harmony-fake acceptance,
and the verb layer at 89%). A suspect that the grammar can produce from a
dictionary stem is treated as real and removed from review.

Stems are found by trying every prefix of the suspect that is itself a
dictionary word; verb lemmas by trying prefix + linking vowel + х. Suspects are
processed in sorted order so neighbouring words share prefixes and a small LRU
cache stays hot.

Outputs two files:
  * `--out-all`    every row plus a `morph_valid` column (full record)
  * `--out-review` only rows the grammar could NOT explain, ordered by the
                   suspect's own corpus count so the words the owner actually
                   sees in the suggestion bar come first
"""

from __future__ import annotations

import argparse
import csv
import functools
import sys

sys.path.insert(0, "tools")
import morphology_prototype as mp  # noqa: E402

LINKING = ("", "а", "э", "о", "ө", "и")


@functools.lru_cache(maxsize=8192)
def nominal_forms(stem: str) -> frozenset[str]:
    try:
        return frozenset(mp.full_set(stem))
    except Exception:
        return frozenset()


@functools.lru_cache(maxsize=8192)
def verb_forms(lemma: str) -> frozenset[str]:
    try:
        return frozenset(mp.verb_full_set(lemma))
    except Exception:
        return frozenset()


def load_dict(path: str) -> dict[str, int]:
    freq: dict[str, int] = {}
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            parts = line.rstrip("\n").split("\t")
            if len(parts) == 2:
                freq[parts[0]] = int(parts[1])
    return freq


def morphologically_valid(word: str, indict: set[str]) -> str | None:
    """Return the stem/lemma that generates `word`, or None."""
    # Nominal: any dictionary-word prefix whose paradigm contains `word`.
    for cut in range(len(word) - 1, 2, -1):
        stem = word[:cut]
        if stem in indict and word in nominal_forms(stem):
            return stem
    # Verb: prefix + linking vowel + х as a candidate lemma.
    for cut in range(len(word), 1, -1):
        body = word[:cut]
        for link in LINKING:
            lemma = body + link + "х"
            if lemma in indict and word in verb_forms(lemma):
                return lemma
    return None


REVIEW_HEADER = ["tier", "word", "count", "rank", "suggested_correction",
                 "correction_count", "ratio", "signals", "n_signals",
                 "generated_from"]


def write_review(rows, args) -> tuple[int, int]:
    """Select and write the human-review file.

    Ordering is by RATIO descending, not by the suspect's own frequency. Those
    pull in opposite directions and ratio is the one that tracks precision: a
    suspect only reaches a high ratio by being rare, and rarity is what
    separates corpus noise (бөйна, 30 occurrences) from real vocabulary (дээл,
    27,392). Sorting by own-frequency puts the most-likely-real words on top.
    """
    tiers = set(args.review_tiers.upper())
    picked = [r for r in rows
              if not r[-1] and r[0] in tiers
              and (not args.max_count or int(r[2]) <= args.max_count)]
    picked.sort(key=lambda r: -float(r[6]))
    total = len(picked)
    if args.review_cap:
        picked = picked[:args.review_cap]
    with open(args.out_review, "w", encoding="utf-8", newline="") as fh:
        out = csv.writer(fh, delimiter="\t", lineterminator="\n")
        out.writerow(REVIEW_HEADER)
        out.writerows(picked)
    return len(picked), total


def rebuild_review(args) -> int:
    """Re-select the review file from an existing checked TSV (instant)."""
    with open(args.out_all, encoding="utf-8") as fh:
        reader = csv.reader(fh, delimiter="\t")
        next(reader)
        rows = list(reader)
    written, total = write_review(rows, args)
    print(f"reused {args.out_all} ({len(rows):,} rows)")
    print(f"wrote {args.out_review}: {written:,} rows"
          + (f" (capped from {total:,})" if written < total else ""))
    for r in rows:
        if r[1] in ("бөйна", "болхоор"):
            print(f"  probe {r[1]}: tier {r[0]}, ratio {r[6]}x, "
                  + (f"treated REAL (generated from {r[-1]})" if r[-1]
                     else f"SUSPECT -> {r[4]}"))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--suspicious", default="tools/suspicious-words.tsv")
    ap.add_argument("--words", default="tools/words.tsv")
    ap.add_argument("--out-all", default="tools/suspicious-words-checked.tsv")
    ap.add_argument("--out-review", default="tools/review-words.tsv")
    ap.add_argument("--review-cap", type=int, default=0,
                    help="max rows in the review file (0 = no cap)")
    ap.add_argument("--review-tiers", default="A",
                    help="tiers to put in the review file. Default A only: "
                         "tiers B/C are dominated by real words, because a "
                         "20-100x ratio against a million-count word means the "
                         "suspect itself has tens of thousands of occurrences, "
                         "which real vocabulary does and typos do not.")
    ap.add_argument("--max-count", type=int, default=0,
                    help="drop suspects with more than this many corpus "
                         "occurrences (0 = no ceiling). A high absolute count "
                         "is the strongest evidence a word is real.")
    ap.add_argument("--from-checked", action="store_true",
                    help="reuse an existing --out-all instead of re-running "
                         "the morphology pass (which takes minutes)")
    args = ap.parse_args()

    if args.from_checked:
        return rebuild_review(args)

    freq = load_dict(args.words)
    indict = set(freq)
    print(f"dictionary: {len(indict):,} words")

    with open(args.suspicious, encoding="utf-8") as fh:
        reader = csv.reader(fh, delimiter="\t")
        header = next(reader)
        rows = list(reader)
    print(f"stage-one suspects: {len(rows):,}")

    # Sorted so shared prefixes cluster and the LRU cache stays hot.
    rows.sort(key=lambda r: r[1])

    checked = []
    for i, row in enumerate(rows):
        if i and i % 20000 == 0:
            print(f"  {i:,}/{len(rows):,}…", flush=True)
        word = row[1]
        stem = morphologically_valid(word, indict)
        checked.append(row + [stem or ""])

    with open(args.out_all, "w", encoding="utf-8", newline="") as fh:
        out = csv.writer(fh, delimiter="\t", lineterminator="\n")
        out.writerow(header + ["generated_from"])
        out.writerows(checked)

    written, review_total = write_review(checked, args)

    by_tier = {"A": [0, 0], "B": [0, 0], "C": [0, 0]}
    for r in checked:
        t = r[0]
        by_tier[t][0] += 1
        if not r[-1]:
            by_tier[t][1] += 1
    print(f"\nmorphology check removed "
          f"{len(checked) - len(review):,} of {len(checked):,} suspects "
          f"({100 * (len(checked) - len(review)) / len(checked):.1f}%) "
          f"as valid generated forms")
    for t in ("A", "B", "C"):
        total, kept = by_tier[t]
        if total:
            print(f"  tier {t}: {total:>6,} -> {kept:>6,} survive "
                  f"({100 * (total - kept) / total:.1f}% explained by grammar)")
    print(f"\nwrote {args.out_all} ({len(checked):,} rows, full record)")
    print(f"wrote {args.out_review} ({written:,} rows for manual review, "
          f"tiers {args.review_tiers}"
          + (f", capped from {review_total:,}" if written < review_total else "")
          + ")")

    with open(args.out_review, encoding="utf-8") as fh:
        head = list(csv.reader(fh, delimiter="\t"))[1:21]
    print("\ntop of the review list:")
    for r in head:
        print(f"  [{r[0]}] {r[1]:<18}{r[2]:>7}  -> {r[4]:<18}{r[6]:>7}x  [{r[7]}]")
    for probe in ("бөйна", "болхоор", "озон", "цайх", "тухайд", "олонд"):
        hit = next((r for r in checked if r[1] == probe), None)
        if hit:
            verdict = (f"REAL (generated from {hit[-1]})" if hit[-1]
                       else f"suspect, tier {hit[0]} -> {hit[4]}")
            print(f"  probe {probe}: {verdict}")
        else:
            print(f"  probe {probe}: not flagged in stage one")
    return 0


if __name__ == "__main__":
    sys.exit(main())
