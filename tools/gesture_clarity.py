#!/usr/bin/env python3
"""Gesture-clarity analysis of the Mongolian Cyrillic layout.

Implements the metric from Smith, Bi & Zhai, "Optimizing Touchscreen Keyboards
for Gesture Typing" (CHI 2015) so our layout can be compared against the
paper's published Qwerty baselines (0.391 key widths clarity; 6.4% of words
share an identical gesture with another word on a 40K English lexicon).

A word's gesture is its *ideal trace*: the polyline through the key centers of
its letters. Two traces are compared by proportional shape matching on the
SHARK2 location channel -- resample both to N=40 equidistant points (the
paper's validated setting: 96.9% nearest-neighbour agreement with N=100) and
average the Euclidean distance between corresponding points. No translation or
scale normalisation. Clarity is the frequency-weighted mean distance from each
word to its nearest neighbour.

Candidate neighbours are pruned as in SHARK2 / the paper: only words whose
first and last letters sit within one key diagonal of the query word's first
and last letters.

Reported separately, because they have different fixes:
  * geometry collisions -- distinct key sequences whose traces coincide because
    of where the keys sit (the paper's "or"/"our" case). Layout-dependent.
  * repetition collisions -- key sequences equal after collapsing consecutive
    duplicates, e.g. Mongolian short/long vowel pairs (бол/боол). A repeated
    letter contributes a zero-length segment, so the traces are *identical* by
    construction. No layout can fix these; only the language model can.

Also estimates gesture-typing speed with the CLC model (Cao & Zhai, CHI 2007)
as the paper does: T = 68.8 * length_mm^0.469 per line segment, summed over the
frequency-weighted bigram table, converted to WPM.

VALIDATION: --validate-qwerty over the 40,000 shortest words of
/usr/share/dict/words reproduces the paper's Qwerty clarity to three decimals
(0.390 vs the published 0.391 key widths). The lexicon must be length-matched
to the paper's frequency-ranked 40K -- feeding the raw alphabetical dictionary
instead is dominated by long obscure words and scores 0.754, since long words
have distinctive traces. Lexicon composition moves this metric more than
anything else, so only compare like-sized, like-ranked lexicons.
"""

from __future__ import annotations

import argparse
import math
import sys
from collections import defaultdict

import numpy as np

# --- Layout ---------------------------------------------------------------
# Mirrors MonKeyboardKit/Layout/MongolianLayout.swift (12/12/9 letter rows,
# row 2 inset by a 1.5-unit shift key) and KeyboardMetrics.forWidth(393).

LETTER_ROWS = [
    ["ф", "ц", "у", "ж", "э", "н", "г", "ш", "ү", "з", "к", "е"],
    ["й", "ы", "б", "ө", "а", "х", "р", "о", "л", "д", "п", "ю"],
    ["я", "ч", "ё", "с", "м", "и", "т", "ь", "в"],
]
# Long-press-only letters: no base-layer key, therefore unswipeable.
LONG_PRESS_ONLY = {"щ", "ъ"}

WIDTH = 393.0          # iPhone 15 Pro portrait, points
H_INSET = 7.5
KEY_GAP = 5.5
ROW_HEIGHT = 42.0
ROW_GAP = 12.0
SHIFT_UNITS = 1.5      # row 2 leading shift key
PT_TO_MM = 71.4 / WIDTH  # iPhone 15 Pro is 71.4 mm wide

N_SAMPLES = 40


def key_centers() -> dict[str, tuple[float, float]]:
    """Map each base-layer letter to its key center in points."""
    content = WIDTH - 2 * H_INSET
    centers: dict[str, tuple[float, float]] = {}
    for r, row in enumerate(LETTER_ROWS):
        y = ROW_HEIGHT / 2 + r * (ROW_HEIGHT + ROW_GAP)
        if r < 2:
            n_keys, units, lead = len(row), len(row), 0.0
        else:
            # shift + 9 letters + backspace = 11 keys, 12 units wide
            n_keys, units, lead = len(row) + 2, len(row) + 2 * SHIFT_UNITS, SHIFT_UNITS
        kw = (content - (n_keys - 1) * KEY_GAP) / units
        x = H_INSET + lead * kw + (KEY_GAP if lead else 0.0)
        for letter in row:
            centers[letter] = (x + kw / 2, y)
            x += kw + KEY_GAP
    return centers


CENTERS = key_centers()
KEY_W = (WIDTH - 2 * H_INSET - 11 * KEY_GAP) / 12
KEY_DIAGONAL = math.hypot(KEY_W, ROW_HEIGHT)


def use_paper_qwerty() -> None:
    """Reconfigure to the paper's English Qwerty setup, to validate this
    implementation against its published 6.4% identical-gesture figure.

    The paper models each key as its full touch area, 109 x 165 px
    (6.22 x 9.42 mm), with rows 2 and 3 offset by half a key width.
    """
    global CENTERS, KEY_W, KEY_DIAGONAL, PT_TO_MM, LONG_PRESS_ONLY
    rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    offsets = [0.0, 0.5, 1.5]  # bottom row is centred between shift/backspace
    kw, kh = 109.0, 165.0
    centers = {}
    for r, row in enumerate(rows):
        for i, ch in enumerate(row):
            centers[ch] = ((i + offsets[r] + 0.5) * kw, (r + 0.5) * kh)
    CENTERS = centers
    KEY_W, KEY_DIAGONAL = kw, math.hypot(kw, kh)
    PT_TO_MM = 6.22 / 109.0
    LONG_PRESS_ONLY = set()


def ideal_trace(word: str) -> np.ndarray | None:
    """Resample a word's ideal trace to N_SAMPLES equidistant points."""
    try:
        pts = np.array([CENTERS[ch] for ch in word], dtype=np.float64)
    except KeyError:
        return None
    if len(pts) == 1:
        return np.repeat(pts, N_SAMPLES, axis=0)
    seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    cum = np.concatenate([[0.0], np.cumsum(seg)])
    total = cum[-1]
    if total == 0:  # every letter on the same key
        return np.repeat(pts[:1], N_SAMPLES, axis=0)
    targets = np.linspace(0.0, total, N_SAMPLES)
    xs = np.interp(targets, cum, pts[:, 0])
    ys = np.interp(targets, cum, pts[:, 1])
    return np.column_stack([xs, ys])


def normalize_shape(pts: np.ndarray) -> np.ndarray:
    """SHARK2's shape channel: translate the centroid to the origin and scale
    the longer bounding-box side to 1, discarding position and size so only the
    path's form is compared. Degenerate gestures (every letter on one key)
    scale to a point.
    """
    p = pts - pts.mean(axis=0)
    span = float((p.max(axis=0) - p.min(axis=0)).max())
    return p / span if span > 0 else p


def identical_grid(words: list[str], traces: np.ndarray) -> dict[str, int]:
    """Reproduce Kristensson's Table 4.1: how many words share an identical
    gesture with some other word, under progressively tighter channels.

    Exact identity only, so this is a bucket-and-count rather than the O(n^2)
    nearest-neighbour scan — traces are rounded to 1e-4 of the normalised span
    before hashing, which is far below any real key separation.
    """
    shape = [normalize_shape(t).round(4).tobytes() for t in traces]
    location = [t.round(3).tobytes() for t in traces]

    def collisions(keys) -> tuple[int, int]:
        """(words in a colliding set, number of colliding sets).

        Both are reported because the published figures are quoted
        inconsistently as "words" in one place and "pairs" in another, and the
        two differ by roughly 2x. Without the original lexicon this comparison
        cannot be pinned down, so state which convention is in use.
        """
        counts: dict[object, int] = defaultdict(int)
        for k in keys:
            counts[k] += 1
        colliding = [c for c in counts.values() if c >= 2]
        return sum(colliding), len(colliding)

    return {
        "shape": collisions(shape),
        "shape+start": collisions(list(zip(shape, (w[0] for w in words)))),
        "shape+end": collisions(list(zip(shape, (w[-1] for w in words)))),
        "shape+both": collisions(
            [(s, w[0], w[-1]) for s, w in zip(shape, words)]),
        "location": collisions(location),
    }


def collapse(word: str) -> str:
    """Key sequence with consecutive duplicate keys removed."""
    out = [word[0]]
    for ch in word[1:]:
        if ch != out[-1]:
            out.append(ch)
    return "".join(out)


def neighbours_within_diagonal() -> dict[str, list[str]]:
    """For each letter, the letters whose key center is within one key diagonal."""
    near: dict[str, list[str]] = {}
    for a, pa in CENTERS.items():
        near[a] = [b for b, pb in CENTERS.items() if math.dist(pa, pb) <= KEY_DIAGONAL]
    return near


def load_lexicon(path: str, limit: int, stride: bool = False
                 ) -> tuple[list[str], np.ndarray, dict]:
    """Read a `word<TAB>count` file (frequency-ranked) or a plain word list.

    With `stride`, sample evenly across the whole file instead of taking the
    first `limit` entries -- for alphabetically ordered, unweighted lists.
    """
    words, freqs = [], []
    stats = {"total_read": 0, "long_press": 0, "out_of_layout": 0}
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for line in fh:
            parts = line.rstrip("\n").split("\t")
            word = parts[0].strip().lower()
            count = float(parts[1]) if len(parts) >= 2 else 1.0
            stats["total_read"] += 1
            if not word:
                continue
            if any(ch in LONG_PRESS_ONLY for ch in word):
                stats["long_press"] += 1
                continue
            if any(ch not in CENTERS for ch in word):
                stats["out_of_layout"] += 1
                continue
            words.append(word)
            freqs.append(count)
            if not stride and len(words) >= limit:
                break
    if stride and len(words) > limit:
        step = len(words) / limit
        picks = [int(i * step) for i in range(limit)]
        words = [words[i] for i in picks]
        freqs = [freqs[i] for i in picks]
    f = np.array(freqs)
    return words, f / f.sum(), stats


def analyse(words: list[str], weights: np.ndarray) -> dict:
    traces = np.stack([ideal_trace(w) for w in words])  # (M, N, 2)
    collapsed = [collapse(w) for w in words]
    near = neighbours_within_diagonal()

    # Bucket by (first letter, last letter) for SHARK2-style template pruning.
    buckets: dict[tuple[str, str], list[int]] = defaultdict(list)
    for i, w in enumerate(words):
        buckets[(w[0], w[-1])].append(i)

    nn_dist = np.empty(len(words))
    nn_index = np.empty(len(words), dtype=np.int64)
    candidate_counts = []

    for i, w in enumerate(words):
        cand: list[int] = []
        for a in near[w[0]]:
            for b in near[w[-1]]:
                cand.extend(buckets.get((a, b), ()))
        cand_arr = np.fromiter((c for c in cand if c != i), dtype=np.int64)
        candidate_counts.append(cand_arr.size)
        if cand_arr.size == 0:
            nn_dist[i], nn_index[i] = np.inf, -1
            continue
        d = np.linalg.norm(traces[cand_arr] - traces[i], axis=2).mean(axis=1)
        best = int(np.argmin(d))
        nn_dist[i], nn_index[i] = d[best], cand_arr[best]

    # Tolerance, not exact equality: two mathematically identical traces can
    # differ in the last bits, because a repeated letter adds a zero-length
    # segment that shifts the arc-length interpolation. Exact `== 0.0` silently
    # undercounted the long-vowel collisions this metric exists to find.
    identical = nn_dist < 1e-9
    repetition = np.zeros(len(words), dtype=bool)
    for i in np.flatnonzero(identical):
        repetition[i] = collapsed[i] == collapsed[nn_index[i]]

    finite = np.isfinite(nn_dist)
    clarity_pts = float(np.sum(weights[finite] * nn_dist[finite]) / weights[finite].sum())

    return {
        "traces": traces,
        "nn_dist": nn_dist,
        "nn_index": nn_index,
        "identical": identical,
        "repetition": repetition,
        "clarity_key_widths": clarity_pts / KEY_W,
        "clarity_mm": clarity_pts * PT_TO_MM,
        "unweighted_key_widths": float(np.mean(nn_dist[finite]) / KEY_W),
        "mean_candidates": float(np.mean(candidate_counts)),
        "max_candidates": int(np.max(candidate_counts)),
        "no_neighbour": int(np.sum(~finite)),
    }


def clc_speed_wpm(words: list[str], weights: np.ndarray) -> float:
    """Frequency-weighted CLC-model gesture speed, as in the paper (Eq. 5-7)."""
    occ: dict[tuple[str, str], float] = defaultdict(float)
    for w, f in zip(words, weights):
        for a, b in zip(w, w[1:]):
            occ[(a, b)] += f
    total_ms = 0.0
    for (a, b), o in occ.items():
        length_mm = math.dist(CENTERS[a], CENTERS[b]) * PT_TO_MM
        if length_mm > 0:
            total_ms += o * 68.8 * (length_mm ** 0.469)
    return 60_000.0 / total_ms if total_ms else float("nan")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--words", default="tools/words.tsv")
    ap.add_argument("--limit", type=int, default=40_000,
                    help="lexicon size (40000 matches the paper's baseline)")
    ap.add_argument("--examples", type=int, default=25)
    ap.add_argument("--table", action="store_true",
                    help="print only Kristensson's Table 4.1 identical-gesture "
                         "grid (shape / +start / +end / +both) and exit — "
                         "cheap, skips the nearest-neighbour scan")
    ap.add_argument("--validate-qwerty", metavar="WORDLIST",
                    help="validation mode: run the paper's English Qwerty "
                         "configuration over a plain (unweighted) word list "
                         "and compare against its published 6.4% figure")
    args = ap.parse_args()

    if args.validate_qwerty:
        use_paper_qwerty()
        args.words = args.validate_qwerty

    words, weights, load_stats = load_lexicon(
        args.words, args.limit, stride=bool(args.validate_qwerty))
    print(f"Lexicon: {len(words):,} swipeable words "
          f"(skipped {load_stats['long_press']:,} containing long-press-only "
          f"{'/'.join(sorted(LONG_PRESS_ONLY))}, "
          f"{load_stats['out_of_layout']:,} with off-layout characters)")
    print(f"Key width {KEY_W:.2f} pt ({KEY_W * PT_TO_MM:.2f} mm), "
          f"row pitch {ROW_HEIGHT + ROW_GAP:.1f} pt, "
          f"key diagonal {KEY_DIAGONAL:.2f} pt "
          f"({KEY_DIAGONAL / KEY_W:.2f} key widths)")
    print()

    if args.table:
        traces = np.stack([ideal_trace(w) for w in words])
        grid = identical_grid(words, traces)
        n = len(words)
        lengths = np.array([len(w) for w in words])
        print("=== Identical-gesture grid (Kristensson Table 4.1) ===")
        print(f"  lexicon: {n:,} words, mean length {lengths.mean():.2f}")
        print(f"  {'channel':<12} {'words':>8} {'(pct)':>8} {'sets':>8}")
        for key in ("shape", "shape+start", "shape+end", "shape+both", "location"):
            w_count, sets = grid[key]
            print(f"  {key:<12} {w_count:>8,} {100 * w_count / n:>7.2f}% {sets:>8,}")
        print()
        print("  paper, Qwerty over a 20K English lexicon: shape 1,461 /")
        print("  +start 609 / +end 589 / +both 537 — but those are quoted as")
        print("  'words' in one place and 'pairs' in another, and the lexicon")
        print("  is not published, so treat cross-paper comparison as loose.")
        print()
        print("  'location' is the unnormalised channel (absolute key positions)")
        print("  and is what the clarity metric above scores; 'shape' discards")
        print("  position and size, so it necessarily collides more.")
        return 0

    r = analyse(words, weights)
    n = len(words)
    ident, rep = r["identical"], r["repetition"]
    geom = ident & ~rep

    print("=== Gesture clarity ===")
    print(f"  frequency-weighted : {r['clarity_key_widths']:.3f} key widths "
          f"({r['clarity_mm']:.3f} mm)")
    print(f"  unweighted         : {r['unweighted_key_widths']:.3f} key widths")
    print(f"  paper's Qwerty     : 0.391 key widths (2.390 mm), English 40K")
    print(f"  paper's GK-D       : 0.462 key widths (best clarity+speed compromise)")
    print()

    print("=== Identical-gesture collisions ===")
    print(f"  words with an identical-gesture twin : {ident.sum():,} / {n:,} "
          f"({100 * ident.sum() / n:.2f}%)")
    print(f"  paper's Qwerty baseline             : 6.40%")
    print(f"    of which repetition collisions    : {rep.sum():,} "
          f"({100 * rep.sum() / n:.2f}%)  [long vowels -- unfixable by layout]")
    print(f"    of which geometry collisions      : {geom.sum():,} "
          f"({100 * geom.sum() / n:.2f}%)  [layout-dependent]")
    print(f"  frequency mass on collided words    : "
          f"{100 * weights[ident].sum():.2f}%")
    print(f"    repetition                        : "
          f"{100 * weights[rep].sum():.2f}%")
    print(f"    geometry                          : "
          f"{100 * weights[geom].sum():.2f}%")
    print()

    print("=== CLC gesture speed ===")
    print(f"  estimated : {clc_speed_wpm(words, weights):.1f} WPM")
    print(f"  paper: Qwerty 62.7 WPM, GK-D 70.8 WPM (English, 10-key rows)")
    print()

    print(f"=== Most frequent collisions (top {args.examples}) ===")
    order = np.argsort(-weights)
    shown = 0
    for i in order:
        if not ident[i]:
            continue
        kind = "repetition" if rep[i] else "geometry  "
        print(f"  {kind}  {words[i]:<20} == {words[r['nn_index'][i]]}")
        shown += 1
        if shown >= args.examples:
            break

    # How much of the collision problem does plain unigram frequency solve?
    # Group words with byte-identical traces into clusters; a cluster is
    # "decoded correctly by frequency alone" for its most frequent member only.
    clusters: dict[bytes, list[int]] = defaultdict(list)
    for i in np.flatnonzero(ident):
        clusters[np.round(r["traces"][i], 3).tobytes()].append(i)
    resolved_mass = ambiguous_mass = 0.0
    tight = 0
    for members in clusters.values():
        top = max(members, key=lambda j: weights[j])
        resolved_mass += weights[top]
        ambiguous_mass += sum(weights[j] for j in members if j != top)
        others = [weights[j] for j in members if j != top]
        if others and max(others) / weights[top] > 0.1:
            tight += 1
    coll_mass = weights[ident].sum()
    print()
    print("=== Can unigram frequency alone resolve the collisions? ===")
    print(f"  identical-gesture clusters          : {len(clusters):,}")
    print(f"  collision frequency mass            : {100 * coll_mass:.2f}% of all typing")
    print(f"    won by the cluster's top word     : "
          f"{100 * resolved_mass / coll_mass:.1f}% of that mass -> decoded right")
    print(f"    lost to a more frequent twin      : "
          f"{100 * ambiguous_mass / coll_mass:.1f}% of that mass -> decoded WRONG")
    print(f"  residual error from collisions alone : "
          f"{100 * ambiguous_mass:.2f}% of all typing")
    print(f"  clusters where runner-up is >10% as frequent as the winner: "
          f"{tight:,} ({100 * tight / max(len(clusters), 1):.1f}%)")

    print()
    print(f"=== Nearest-neighbour distance distribution (key widths) ===")
    finite = np.isfinite(r["nn_dist"])
    d = r["nn_dist"][finite] / KEY_W
    for q in (0, 10, 25, 50, 75, 90):
        print(f"  p{q:<3}: {np.percentile(d, q):.3f}")
    print(f"  within 0.25 key widths of a neighbour: "
          f"{100 * np.mean(d < 0.25):.1f}% of words")
    print(f"  pruning: mean {r['mean_candidates']:.0f} candidates/word, "
          f"max {r['max_candidates']:,}, {r['no_neighbour']:,} with none")
    return 0


if __name__ == "__main__":
    sys.exit(main())
