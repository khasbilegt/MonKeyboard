#!/usr/bin/env python3
"""Flag suspicious dictionary entries for manual review.

Runs several independent checks over `tools/words.tsv` and keeps only entries
where at least one check fires AND a much more frequent correction exists. The
output is a ranked TSV meant for a human to read — this script NEVER edits the
dictionary. Confirmed rows belong in `tools/denylist.txt`.

Why ranked tiers rather than one threshold: the frequency ratio between a
suspect and its correction is the only strong evidence available, and it does
not separate cleanly. Real Mongolian word pairs one edit apart sit under ~450x
(өссөн/өлссөн 44x, байна/байн 442x), while true typos run above ~2300x
(сайхн, монгл) — but the bands overlap, and болхоор/болохоор sits at 68x
despite being a misspelling. So: tier A is safe to drop unread, tier B wants a
glance, tier C is genuinely a native-speaker judgement call.

Precision guards, because a false positive deletes real vocabulary:
  * words in the proper-noun supplements (personal names, districts,
    countries) are never flagged -- names must never be corrected away;
  * words attested in UniMorph khk are never flagged -- they are validated
    inflected forms;
  * a suspect must be RARER than its proposed correction by the tier ratio,
    so common words can never be flagged against rare ones.

Checks, each recorded as a signal on the row:
  sub      one substitution away from a much more frequent word, restricted to
           plausible confusions: keyboard-adjacent keys (ө/а are neighbours on
           our layout, which is how бөйна happens) and any vowel-for-vowel swap
           (о/ө, у/ү, а/э are the standard Mongolian orthography errors).
  del      a character is MISSING versus the correction (болхоор -> болохоор).
           Only vowels and й/ь are considered as the omitted character.
  ins      a character is EXTRA versus the correction.
  swap     two adjacent characters transposed.
  harmony  mixes back (аоуяё) and front (эөү) vowels AND a harmony-repaired
           form exists. NOTE: harmony violation alone is worthless as a signal
           (14.6% of the dictionary violates it, and the frequent violators are
           all real -- байхгүй, аюулгүй, сүхбаатар -- because -гүй is
           harmony-invariant and compounds/loanwords legitimately mix), so it
           only ever appears here alongside a frequency ratio.
  stump    a proper prefix of a much more frequent word, i.e. a truncated
           fragment rather than a word.
  charseq  structurally implausible: three identical letters in a row, a word
           starting with ь/ъ/ы, or ъ/щ present (near-absent in native
           Mongolian, so usually Russian contamination or a typo).
"""

from __future__ import annotations

import argparse
import csv
import gzip
import math
import re
import sys
from collections import defaultdict

MONGOLIAN = set("абвгдеёжзийклмноөпрстуүфхцчшщъыьэюя")
VOWELS = set("аэоөуүиыяеёю")
BACK = set("аоуяё")
FRONT = set("эөү")
OMITTABLE = set("аэоөуүиый ь".replace(" ", ""))
F2B = {"ө": "о", "ү": "у", "э": "а"}
B2F = {"о": "ө", "у": "ү", "а": "э", "я": "э", "ё": "ө"}

LETTER_ROWS = [
    ["ф", "ц", "у", "ж", "э", "н", "г", "ш", "ү", "з", "к", "е"],
    ["й", "ы", "б", "ө", "а", "х", "р", "о", "л", "д", "п", "ю"],
    ["я", "ч", "ё", "с", "м", "и", "т", "ь", "в"],
]

TIER_A, TIER_B, TIER_C = 1000.0, 100.0, 20.0


def adjacency() -> dict[str, set[str]]:
    """Letters whose keys touch, from the real layout geometry."""
    pos: dict[str, tuple[int, float]] = {}
    for r, row in enumerate(LETTER_ROWS):
        lead = 1.5 if r == 2 else 0.0
        for i, ch in enumerate(row):
            pos[ch] = (r, i + lead)
    near: dict[str, set[str]] = {}
    for a, (ra, xa) in pos.items():
        near[a] = {
            b for b, (rb, xb) in pos.items()
            if b != a and abs(ra - rb) <= 1 and abs(xa - xb) <= 1.0
        }
    return near


ADJACENT = adjacency()


def confusables() -> dict[str, set[str]]:
    """Substitution candidates: keyboard neighbours plus vowel-for-vowel."""
    out: dict[str, set[str]] = {}
    for ch in MONGOLIAN:
        cand = set(ADJACENT.get(ch, ()))
        if ch in VOWELS:
            cand |= VOWELS - {ch}
        out[ch] = cand
    return out


CONFUSABLE = confusables()


def load_freqs(path: str) -> tuple[dict[str, int], dict[str, int]]:
    freq: dict[str, int] = {}
    rank: dict[str, int] = {}
    with open(path, encoding="utf-8") as fh:
        for i, line in enumerate(fh):
            parts = line.rstrip("\n").split("\t")
            if len(parts) == 2:
                freq[parts[0]] = int(parts[1])
                rank[parts[0]] = i + 1
    return freq, rank


def load_protected(corpus_dir: str) -> set[str]:
    """Proper nouns and UniMorph-attested forms: never flag these."""
    protected: set[str] = set()
    token = re.compile(r"[а-яөүёА-ЯӨҮЁ]+")

    names = f"{corpus_dir}/mongolian_personal_names.csv.gz"
    try:
        with gzip.open(names, "rt", encoding="utf-8") as fh:
            for row in csv.reader(fh):
                if row:
                    protected.add(row[0].strip().lower())
    except OSError:
        print(f"  warn: no {names}", file=sys.stderr)

    for fname in ("districts.csv", "countries.csv"):
        try:
            with open(f"{corpus_dir}/{fname}", encoding="utf-8") as fh:
                for row in csv.reader(fh):
                    for cell in row:
                        for t in token.findall(cell):
                            protected.add(t.lower())
        except OSError:
            print(f"  warn: no {corpus_dir}/{fname}", file=sys.stderr)

    # UniMorph khk: validated inflected forms, tab-separated lemma/form/tags.
    try:
        with open(f"{corpus_dir}/khk", encoding="utf-8") as fh:
            for line in fh:
                parts = line.rstrip("\n").split("\t")
                if len(parts) >= 2:
                    protected.add(parts[1].strip().lower())
    except OSError:
        print(f"  warn: no {corpus_dir}/khk", file=sys.stderr)

    return protected


def harmony_repairs(w: str):
    nb = sum(c in BACK for c in w)
    nf = sum(c in FRONT for c in w)
    out = []
    if nb >= nf:
        out.append("".join(F2B.get(c, c) for c in w))
    if nf >= nb:
        out.append("".join(B2F.get(c, c) for c in w))
    return [r for r in out if r != w]


def audit(freq: dict[str, int], rank: dict[str, int], protected: set[str],
          min_ratio: float, max_rank: int | None):
    """Yield (word, best_correction, ratio, signals) for suspicious entries."""
    rows = []
    get = freq.get

    for w, fw in freq.items():
        if w in protected or len(w) < 3:
            continue
        if max_rank and rank[w] > max_rank:
            continue
        floor = fw * min_ratio
        best: tuple[str, int] | None = None
        signals: set[str] = set()

        def consider(variant: str, signal: str):
            nonlocal best
            fv = get(variant)
            if fv is not None and fv >= floor:
                signals.add(signal)
                if best is None or fv > best[1]:
                    best = (variant, fv)

        # substitution: keyboard-adjacent or vowel-for-vowel
        for i, ch in enumerate(w):
            for c in CONFUSABLE.get(ch, ()):
                consider(f"{w[:i]}{c}{w[i + 1:]}", "sub")
        # a character is missing versus the correction
        for i in range(len(w) + 1):
            for c in OMITTABLE:
                consider(f"{w[:i]}{c}{w[i:]}", "del")
        # an extra character versus the correction
        for i in range(len(w)):
            consider(w[:i] + w[i + 1:], "ins")
        # adjacent transposition
        for i in range(len(w) - 1):
            consider(f"{w[:i]}{w[i + 1]}{w[i]}{w[i + 2:]}", "swap")
        # harmony violation with a repair
        if (set(w) & BACK) and (set(w) & FRONT):
            for r in harmony_repairs(w):
                consider(r, "harmony")

        if best is None:
            continue

        # structural implausibility (only reported alongside a ratio hit)
        if re.search(r"(.)\1\1", w):
            signals.add("charseq")
        if w[0] in "ьъы":
            signals.add("charseq")
        if ("ъ" in w) or ("щ" in w):
            signals.add("charseq")
        if not set(w) <= MONGOLIAN:
            signals.add("nonmong")

        rows.append((w, fw, rank[w], best[0], best[1], best[1] / max(fw, 1),
                     ",".join(sorted(signals))))

    return rows


def stumps(freq: dict[str, int], protected: set[str], min_ratio: float):
    """Words that are a proper prefix of a far more frequent word."""
    by_prefix: dict[str, int] = defaultdict(int)
    for w, f in freq.items():
        for i in range(3, len(w)):
            by_prefix[w[:i]] = max(by_prefix[w[:i]], f)
    out = []
    for w, fw in freq.items():
        if w in protected or len(w) < 3:
            continue
        best = by_prefix.get(w, 0)
        if best >= fw * min_ratio:
            out.append((w, fw, best / max(fw, 1)))
    return dict((w, r) for w, _, r in out)


def tier(ratio: float) -> str:
    if ratio >= TIER_A:
        return "A"
    return "B" if ratio >= TIER_B else "C"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--words", default="tools/words.tsv")
    ap.add_argument("--corpus-dir", default="tools/corpus/tugstugi")
    ap.add_argument("--out", default="tools/suspicious-words.tsv")
    ap.add_argument("--min-ratio", type=float, default=TIER_C)
    ap.add_argument("--max-rank", type=int, default=None,
                    help="only audit the top N entries (omit for all)")
    args = ap.parse_args()

    print("loading…")
    freq, rank = load_freqs(args.words)
    protected = load_protected(args.corpus_dir)
    print(f"  {len(freq):,} entries, {len(protected):,} protected "
          f"(proper nouns + UniMorph forms)")

    print("auditing…")
    rows = audit(freq, rank, protected, args.min_ratio, args.max_rank)
    print(f"  {len(rows):,} entries with a more frequent near-twin")

    print("checking prefix stumps…")
    stump_ratio = stumps(freq, protected, args.min_ratio)

    merged = []
    for w, fw, rk, corr, fc, ratio, sig in rows:
        signals = sig
        if w in stump_ratio:
            signals = ",".join(sorted(set(sig.split(",")) | {"stump"}))
        merged.append((tier(ratio), w, fw, rk, corr, fc, ratio, signals,
                       len(signals.split(","))))

    # Rank for human reading: tier, then how many independent checks agree,
    # then ratio. Multi-signal rows are the most likely to be real typos.
    order = {"A": 0, "B": 1, "C": 2}
    merged.sort(key=lambda r: (order[r[0]], -r[8], -r[6]))

    with open(args.out, "w", encoding="utf-8", newline="") as fh:
        out = csv.writer(fh, delimiter="\t", lineterminator="\n")
        out.writerow(["tier", "word", "count", "rank", "suggested_correction",
                      "correction_count", "ratio", "signals", "n_signals"])
        for t, w, fw, rk, corr, fc, ratio, sig, n in merged:
            out.writerow([t, w, fw, rk, corr, fc, f"{ratio:.0f}", sig, n])

    counts = defaultdict(int)
    for r in merged:
        counts[r[0]] += 1
    total_mass = sum(freq.values())
    print(f"\nwrote {args.out}: {len(merged):,} rows")
    for t in ("A", "B", "C"):
        mass = sum(r[2] for r in merged if r[0] == t)
        print(f"  tier {t}: {counts[t]:>6,} rows, "
              f"{100 * mass / total_mass:.4f}% of corpus mass")
    print("\n  tier A = ratio >=1000x, safe to drop unread")
    print("  tier B = ratio >=100x, worth a glance")
    print("  tier C = ratio >=20x, native-speaker judgement (болхоор lives here)")

    for probe in ("бөйна", "болхоор"):
        hit = next((r for r in merged if r[1] == probe), None)
        print(f"  probe {probe}: "
              + (f"tier {hit[0]}, -> {hit[4]} ({hit[6]:.0f}x), [{hit[7]}]"
                 if hit else "NOT FLAGGED"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
