#!/usr/bin/env python3
"""Encode word lists as MKD1 binary lexicons (see BinaryLexicon.swift).

The keyboard memory-maps MKD1 files instead of parsing word lists into the
heap. build_dictionary.py writes main.dict through `write_mkd1`; run this
directly for the smaller lists, e.g. the English keep-Latin list:

    python3 tools/encode_lexicon.py tools/lists/english-words.tsv \\
        Packages/MonKeyboardKit/SharedData/english.dict

Layout (little-endian):
    0   "MKD1"
    4   u32 count
    8   u32 blob length
    12  u32 offset of the bucket index section (0 = none)
    16  (count+1) x u32 word offsets into blob (words sorted by UTF-8 bytes)
    ..  count x u32 frequencies
    ..  blob: concatenated UTF-8 words
    ..  (4-aligned) bucket index — the correction engine's candidate buckets,
        precomputed so the keyboard doesn't build them in its heap (7 MB):
        u32 bucket count B
        B x u32 bucket keys, ascending: first two UTF-8 bytes of the word
            and its character count, (b0 << 16 | b1 << 8 | min(chars, 255))
        (B+1) x u32 start of each bucket in the id list
        count x u32 word ids, each bucket by descending frequency
"""

import struct
import sys
from collections import defaultdict


def write_mkd1(path, words):
    """`words`: dict word -> frequency. Returns the number of entries."""
    entries = sorted(words.items(), key=lambda kv: kv[0].encode("utf-8"))
    encoded = [w.encode("utf-8") for w, _ in entries]
    freqs = [min(c, 0xFFFFFFFF) for _, c in entries]

    blob = b"".join(encoded)
    offsets = [0]
    for b in encoded:
        offsets.append(offsets[-1] + len(b))

    buckets = defaultdict(list)
    for i, b in enumerate(encoded):
        if not b:
            continue
        chars = sum(1 for x in b if x & 0xC0 != 0x80)
        key = b[0] << 16 | (b[1] if len(b) > 1 else 0) << 8 | min(chars, 255)
        buckets[key].append(i)
    keys = sorted(buckets)
    starts, ids = [0], []
    for k in keys:
        ids.extend(sorted(buckets[k], key=lambda i: (-freqs[i], i)))
        starts.append(len(ids))

    body_end = 16 + 4 * (len(offsets) + len(freqs)) + len(blob)
    index_offset = (body_end + 3) & ~3
    with open(path, "wb") as f:
        f.write(b"MKD1")
        f.write(struct.pack("<III", len(entries), len(blob), index_offset))
        f.write(struct.pack(f"<{len(offsets)}I", *offsets))
        f.write(struct.pack(f"<{len(freqs)}I", *freqs))
        f.write(blob)
        f.write(b"\0" * (index_offset - body_end))
        f.write(struct.pack("<I", len(keys)))
        f.write(struct.pack(f"<{len(keys)}I", *keys))
        f.write(struct.pack(f"<{len(starts)}I", *starts))
        f.write(struct.pack(f"<{len(ids)}I", *ids))
    return len(entries)


def read_tsv(source):
    words = {}
    with open(source, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) != 2:
                continue
            word = parts[0].strip()
            try:
                freq = int(parts[1])
            except ValueError:
                continue
            if word and " " not in word:
                words[word] = max(words.get(word, 0), freq)  # duplicates: keep the highest
    return words


def read_mkd1(path):
    """Entries of an existing MKD1 file, as word -> frequency."""
    data = open(path, "rb").read()
    assert data[:4] == b"MKD1", path
    count, blob_len, _ = struct.unpack_from("<III", data, 4)
    offsets = struct.unpack_from(f"<{count + 1}I", data, 16)
    freqs = struct.unpack_from(f"<{count}I", data, 16 + 4 * (count + 1))
    blob = 16 + 4 * (count + 1) + 4 * count
    return {data[blob + offsets[i]:blob + offsets[i + 1]].decode("utf-8"): freqs[i]
            for i in range(count)}


if __name__ == "__main__":
    if sys.argv[1] == "--reindex":
        # Rewrite an existing MKD1 file with the current layout (adds the
        # bucket index) without rebuilding it from the corpus.
        n = write_mkd1(sys.argv[2], read_mkd1(sys.argv[2]))
        print(f"reindexed {sys.argv[2]}: {n:,} words")
    else:
        n = write_mkd1(sys.argv[2], read_tsv(sys.argv[1]))
        print(f"wrote {sys.argv[2]}: {n:,} words")
