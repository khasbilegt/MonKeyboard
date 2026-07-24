#!/bin/bash
# Build the context-ranking trigram (KenLM) from the dictionary corpus.
#
# Output: tools/corpus/mn3-context.bin — quantized trie, ~21 MB, mmap-able.
# Vocabulary is the top-300k dictionary words; everything else maps to the
# literal token OOV (lmplz forbids <unk> in corpora), so the engine must
# map unknown context words to OOV at query time.
#
# Numbers from the 2026-07 build (807M tokens, --prune 0 40 200):
#   220,373 unigrams / 1,820,014 bigrams / 262,741 trigrams → 21 MB.
# Discrimination probes: P(байна|сайн) − P(байдал|сайн) ≈ 4.5 log10 units.
#
# Prereqs: kenlm compiled at /tmp/kenlm/build/bin (clone kpu/kenlm; on
# Boost ≥ 1.90 remove `system`/`unit_test_framework` from the cmake Boost
# COMPONENTS and disable Eigen/interpolation, then
# `make -j8 lmplz build_binary query`).
set -euo pipefail
cd "$(dirname "$0")"

KENLM=/tmp/kenlm/build/bin
TRAIN=/tmp/lm-train.txt
VOCAB=/tmp/lm-vocab.txt

# 1. Tokenized training text: same token rules + teaser-stump filtering as
#    build_dictionary.py, one sentence per line (see git history for the
#    inline emitter; ~9.7 GB from Leipzig + CC-100 + news).
[ -f "$TRAIN" ] || { echo "emit $TRAIN first (see build_lm.sh comments)"; exit 1; }

# 2. Vocabulary = top-300k dictionary words.
head -300000 words.tsv | cut -f1 > "$VOCAB"

# 3. Train with OOV mapping streamed in, then quantize to a trie.
python3 - "$VOCAB" <<'EOF' < "$TRAIN" | "$KENLM/lmplz" -o 3 --prune 0 40 200 -S 35% -T /tmp > /tmp/mn3.arpa
import sys
vocab = set(line.rstrip("\n") for line in open(sys.argv[1], encoding="utf-8"))
out = sys.stdout
for line in sys.stdin:
    out.write(" ".join(t if t in vocab else "OOV" for t in line.split()) + "\n")
EOF
"$KENLM/build_binary" -q 8 -b 8 trie /tmp/mn3.arpa corpus/mn3-context.bin
ls -lh corpus/mn3-context.bin
