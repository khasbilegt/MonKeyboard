#!/usr/bin/env python3
"""Build MonKeyboard's main.dict from corpus files.

Accepts Leipzig sentence files ("<id>\t<sentence>") and plain one-text-per-line
corpora such as CC-100 (https://data.statmt.org/cc-100/mn.txt.xz, CC BY-SA-ish
Common Crawl terms — attribution in About). `.xz` files are streamed without
decompressing to disk.

Pipeline: tokenize → count → filter → drop confusion-typo shadows → encode.

Usage:
    python3 build_dictionary.py corpus/*/**-sentences.txt corpus/cc100-mn.txt.xz
    (writes words.tsv for inspection and main.dict for the app)

    Tokenizing writes counts.tsv (all forms passing basic filters); re-running
    with `--from-counts` skips tokenization to iterate on the filter stages:
    python3 build_dictionary.py --from-counts

Binary format must match BinaryLexicon.swift (MKD1, little-endian).
"""

import lzma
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
MAX_WORDS = 500_000
# Vocabulary size for gesture (swipe) decoding — see the note at the write site.
SWIPE_WORDS = 40_000

# Pairs users habitually mistype; corpus text contains these typos too, and a
# typo present in the dictionary can never be autocorrected.
CONFUSIONS = [("ө", "о"), ("ү", "у"), ("й", "и"), ("ь", "ъ"), ("е", "э")]
SHADOW_RATIO = 30  # variant must be 30× rarer than canonical to be dropped
SHADOW_MAX_FREQ = 200  # floor of the never-drop cap; scales with corpus size
SHADOW_MAX_PER_MILLION = 50  # cap = this many occurrences per million tokens
# Deletion/insertion collisions are dominated by REAL word pairs (өссөн/өлссөн
# 44×, тодорхой/тодорхойл 273×, байна/байн 442×) — dropping those would make
# the engine actively miscorrect real words. True deletion typos are >2000×
# rarer than their canonical (сайхн 5329×, монгл 108237×), so this pass keys
# on a far higher ratio, plus its own frequency cap.
DELINS_SHADOW_PER_MILLION = 2
DELINS_SHADOW_RATIO = 1000
# Truncated web-teaser stumps that survive the ellipsis/line-end tokenizer
# checks ("байгу Дэлгэрэнгүй") are prefixes whose extensions dwarf them:
# байгу 66,624×, зохи 4,660× — while real short words and imperatives stay
# under ~500× (байн 480×, хэрэглэ 277×, тодорхойл 218×).
PREFIX_FRAGMENT_RATIO = 2000
# Synthetic frequency for supplementary name/place lists: above the corpus
# noise floor, far below real vocabulary — present but never outranking.
NAME_FREQ = 30


def confusion_variants(word: str):
    """All single-substitution confusion variants of `word`."""
    for a, b in CONFUSIONS:
        for x, y in ((a, b), (b, a)):
            start = 0
            while (i := word.find(x, start)) != -1:
                yield word[:i] + y + word[i + 1:]
                start = i + 1


def open_corpus(path):
    if str(path).endswith(".xz"):
        return lzma.open(path, "rt", encoding="utf-8", errors="replace")
    return open(path, encoding="utf-8", errors="replace")


def main(paths):
    out_dir = Path(__file__).parent
    counts_path = out_dir / "counts.tsv"

    if paths == ["--from-counts"]:
        words = {}
        with open(counts_path, encoding="utf-8") as f:
            for line in f:
                w, c = line.rstrip("\n").split("\t")
                words[w] = int(c)
        total_tokens = int(words.pop("__total_tokens__"))
        print(f"loaded {len(words):,} filtered forms from {counts_path.name}")
    else:
        counts = Counter()
        total_tokens = 0
        for path in paths:
            lines = 0
            with open_corpus(path) as f:
                for line in f:
                    # Leipzig format: "<id>\t<sentence>"; plain corpora have no tab.
                    sentence = line.split("\t", 1)[-1]
                    # Web teasers truncate words mid-way ("зохион байгу…",
                    # "зохион байгу ...", or a hard cut at line end) — the
                    # stump is not a word. A token is suspect when followed by
                    # an ellipsis, or when it ends a line that lacks
                    # sentence-final punctuation.
                    stripped = sentence.rstrip()
                    truncated_line = not stripped.endswith(
                        (".", "!", "?", ":", ";", ",", "»", '"', "'", ")", "]"))
                    for m in TOKEN.finditer(sentence):
                        end = m.end()
                        after = sentence[end:end + 4].lstrip(" ")
                        if after.startswith(("…", "..")):
                            continue
                        if truncated_line and end == len(stripped):
                            continue
                        counts[m.group().lower()] += 1
                        total_tokens += 1
                    lines += 1
            print(f"{path}: {lines:,} lines", flush=True)
        print(f"tokenized {total_tokens:,} tokens, {len(counts):,} raw forms")

        words = {
            w: c for w, c in counts.items()
            if c >= MIN_FREQ and MIN_LEN <= len(w) <= MAX_LEN and MONGOLIAN.match(w)
        }
        print(f"after basic filters: {len(words):,}")
        with open(counts_path, "w", encoding="utf-8") as f:
            f.write(f"__total_tokens__\t{total_tokens}\n")
            for w, c in words.items():
                f.write(f"{w}\t{c}\n")

    # Drop rare words that are confusion-variants of much more frequent ones —
    # they're almost certainly typos in the corpus (саин shadowing сайн).
    shadow_cap = max(SHADOW_MAX_FREQ, total_tokens * SHADOW_MAX_PER_MILLION // 1_000_000)
    shadows = set()
    for w, c in words.items():
        if c > shadow_cap:
            continue
        for v in confusion_variants(w):
            canonical = words.get(v)
            if canonical and canonical >= c * SHADOW_RATIO:
                shadows.add(w)
                break
    for w in shadows:
        del words[w]
    print(f"dropped {len(shadows):,} confusion shadows → {len(words):,}")

    # Same idea for single-character deletion/insertion typos (сайхн←сайхан,
    # баярлала←баярлалаа): web corpora contain them often enough to pass
    # MIN_FREQ, and a typo in the dictionary can never be autocorrected.
    # Every (word, word-minus-one-char) pair found in the lexicon is checked
    # both ways: whichever side is far rarer than the other is the typo.
    delins_cap = max(MIN_FREQ, total_tokens * DELINS_SHADOW_PER_MILLION // 1_000_000)
    shadows = set()
    for w, c in words.items():
        for i in range(len(w)):
            d = w[:i] + w[i + 1:]
            dc = words.get(d)
            if dc is None:
                continue
            if dc <= delins_cap and c >= dc * DELINS_SHADOW_RATIO:
                shadows.add(d)  # d is w with a letter dropped
            elif c <= delins_cap and dc >= c * DELINS_SHADOW_RATIO:
                shadows.add(w)  # w is d with a letter inserted
    for w in shadows:
        del words[w]
    print(f"dropped {len(shadows):,} deletion/insertion shadows → {len(words):,}")

    # Prefix-fragment stumps: rare words whose dictionary extensions are
    # overwhelmingly more frequent in aggregate (see PREFIX_FRAGMENT_RATIO).
    keys = sorted(words)
    prefix_sums = [0]
    for k in keys:
        prefix_sums.append(prefix_sums[-1] + words[k])
    from bisect import bisect_left, bisect_right
    shadows = set()
    for w, c in words.items():
        if c > delins_cap:
            continue
        lo = bisect_left(keys, w)
        hi = bisect_right(keys, w + "￿", lo)
        extensions = prefix_sums[hi] - prefix_sums[lo] - c
        if extensions >= c * PREFIX_FRAGMENT_RATIO:
            shadows.add(w)
    for w in shadows:
        del words[w]
    print(f"dropped {len(shadows):,} prefix fragments → {len(words):,}")

    # Vowel-harmony suffix shadows (багшын ← багшийн, тэгвал ← тэгвэл):
    # suffix chains are mined from frequent stem/extension pairs and grouped
    # into harmony families by vowel skeleton (тай/тэй/той; ын/ийн). A rare
    # word whose suffix swaps to a ≥30× more frequent sibling on the same
    # stem is a harmony typo — in the dictionary it would be "known" and
    # never autocorrected. The stem-must-be-a-word guard keeps real words
    # (тор is not a harmony variant of тэр: т is not a stem).
    frequent = {w for w, c in words.items() if c >= 100}
    chain_stems = Counter()
    for w in frequent:
        if "-" in w:
            continue
        for i in range(2, len(w)):
            if w[:i] in frequent and len(w) - i <= 8:
                chain_stems[w[i:]] += 1
    chains = {t for t, n in chain_stems.items() if n >= 80}

    back_map = str.maketrans("аэоөеёя", "AAAAAAA")
    round_map = str.maketrans("уү", "UU")

    def skeleton(chain):
        return (chain.replace("ий", "Y").replace("ы", "Y")
                .translate(back_map).translate(round_map))

    families = {}
    for c in chains:
        families.setdefault(skeleton(c), set()).add(c)

    shadows = set()
    for w, c in words.items():
        if c > delins_cap or "-" in w:
            continue
        for length in range(min(8, len(w) - 2), 0, -1):
            tail = w[-length:]
            if tail not in chains:
                continue
            stem = w[:-length]
            if words.get(stem, 0) >= 100:
                for sibling in families[skeleton(tail)]:
                    if sibling != tail and \
                            words.get(stem + sibling, 0) >= c * SHADOW_RATIO:
                        shadows.add(w)
                        break
            break
    for w in shadows:
        del words[w]
    print(f"dropped {len(shadows):,} harmony shadows → {len(words):,}")

    # Ship the multi-variant families so the engine can offer the harmony
    # twin as a near-certain correction (багшын → багшийн at confusion
    # cost) — raw edit distance alone rates ы↔ий as ~2 full edits and
    # loses to geometrically-closer words (багийн).
    families_path = (out_dir.parent /
                     "Packages/MonKeyboardKit/Sources/MonKeyboardKit"
                     "/Resources/harmony-families.txt")
    with open(families_path, "w", encoding="utf-8") as f:
        for key in sorted(families):
            members = families[key]
            if len(members) > 1:
                f.write(" ".join(sorted(members)) + "\n")
    print(f"harmony families shipped: "
          f"{sum(1 for m in families.values() if len(m) > 1)}")

    top = dict(sorted(words.items(), key=lambda kv: -kv[1])[:MAX_WORDS])

    # Supplementary proper nouns and abbreviations (tugstugi/mongolian-nlp,
    # sourced from opendata.burtgel.gov.mn): appended AFTER the corpus top-N
    # so they never compete for word slots, at a synthetic frequency low
    # enough to lose any ranking contest against real vocabulary. Being in
    # the dictionary at all is what matters: names complete, and are never
    # autocorrected away.
    names_dir = out_dir / "corpus" / "tugstugi"
    if names_dir.is_dir():
        import csv
        import gzip
        supplements = Counter()

        def add_name(raw):
            w = raw.strip().lower()
            if MIN_LEN <= len(w) <= MAX_LEN and MONGOLIAN.match(w):
                supplements[w] += 1

        with gzip.open(names_dir / "mongolian_personal_names.csv.gz",
                       "rt", encoding="utf-8") as f:
            for row in csv.reader(f):
                if row:
                    add_name(row[0])
        for fname, column in (("districts.csv", None), ("countries.csv", None)):
            with open(names_dir / fname, encoding="utf-8") as f:
                for row in csv.reader(f):
                    for cell in row:
                        for token in TOKEN.findall(cell):
                            add_name(token)
        added = 0
        for w in supplements:
            if w not in top:
                top[w] = NAME_FREQ
                added += 1
        print(f"appended {added:,} supplementary names/places")

        # Abbreviations live in their own canonical-case lexicon
        # (abbreviations.txt, shipped uppercase) so the engine can correct
        # lowercase input to the uppercase form. Their lowercase corpus
        # tokens must NOT stay dictionary words — a known word is never
        # autocorrected. The selected list is case-ratio-curated offline
        # (real words like уу/тус/аж whose keys double as acronyms stay
        # ordinary dictionary words; see abbreviations_selected.txt).
        selected = names_dir / "abbreviations_selected.txt"
        if selected.exists():
            abbrevs = [line.strip() for line in
                       open(selected, encoding="utf-8") if line.strip()]
            removed = 0
            keys = {canon.lower() for canon in abbrevs}
            for canon in abbrevs:
                if top.pop(canon.lower(), None) is not None:
                    removed += 1
            # Hyphenated inflections of abbreviations (уих-ын) must also
            # leave the dictionary: the engine rebuilds them with the
            # canonical stem (УИХ-ын), which only arms for unknown input.
            hyphenated = [w for w in top
                          if "-" in w and w.split("-", 1)[0] in keys]
            for w in hyphenated:
                del top[w]
            removed += len(hyphenated)
            abbrev_path = (out_dir.parent /
                           "Packages/MonKeyboardKit/Sources/MonKeyboardKit"
                           "/Resources/abbreviations.txt")
            with open(abbrev_path, "w", encoding="utf-8") as f:
                f.write("\n".join(abbrevs) + "\n")
            print(f"abbreviations: {len(abbrevs)} shipped uppercase, "
                  f"{removed} lowercase corpus forms excluded")

    out_dir = Path(__file__).parent

    # Owner-reviewed typo denylist. Corpus noise that no automatic filter can
    # safely remove: a rare misspelling and a rare real word are statistically
    # indistinguishable (real pairs one edit apart sit under ~450x, and
    # болхоор/болохоор is only 68x), so the last call is a native speaker's.
    # Candidates come from tools/audit_dictionary.py + tools/filter_suspicious.py
    # into tools/review-words.tsv; confirmed entries land here.
    denylist_path = out_dir / "denylist.txt"
    if denylist_path.exists():
        denied = set()
        with open(denylist_path, encoding="utf-8") as f:
            for line in f:
                word = line.split("#", 1)[0].strip().lower()
                if word:
                    denied.add(word)
        dropped = sum(1 for w in denied if top.pop(w, None) is not None)
        print(f"denylist: dropped {dropped:,} of {len(denied):,} listed words "
              f"({len(denied) - dropped:,} already absent)")

    with open(out_dir / "words.tsv", "w", encoding="utf-8") as f:
        for w, c in sorted(top.items(), key=lambda kv: -kv[1]):
            f.write(f"{w}\t{c}\n")

    # Swipe vocabulary: the most frequent slice only, shipped separately
    # because gesture decoding must NOT see the agglutinative tail. Measured on
    # this layout (docs/SWIPE.md): going 40K → 100K costs 18% of gesture
    # clarity and more than doubles the candidates scored per stroke, while the
    # tail forms swipe badly anyway. Coverage for the tail comes from offering
    # inflected siblings of the matched stem, not from swiping them directly.
    ranked = sorted(top.items(), key=lambda kv: -kv[1])[:SWIPE_WORDS]
    # Large data ships once, from the app bundle (see SharedData.swift).
    swipe_path = out_dir.parent / "Packages/MonKeyboardKit/SharedData/swipe-words.tsv"
    with open(swipe_path, "w", encoding="utf-8") as f:
        for w, c in ranked:
            f.write(f"{w}\t{c}\n")
    print(f"wrote swipe-words.tsv: {len(ranked):,} words "
          f"({swipe_path.stat().st_size / 1e6:.1f} MB)")

    # Encode MKD1 (sort by UTF-8 bytes to match Swift's binary search).
    entries = sorted(top.items(), key=lambda kv: kv[0].encode("utf-8"))
    blob = b""
    offsets = [0]
    freqs = []
    for w, c in entries:
        blob += w.encode("utf-8")
        offsets.append(len(blob))
        freqs.append(min(c, 0xFFFFFFFF))

    dict_path = out_dir.parent / "Packages/MonKeyboardKit/SharedData/main.dict"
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
