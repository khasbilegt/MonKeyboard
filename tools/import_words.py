#!/usr/bin/env python3
"""Take word lists shared from the app into the dictionary's own lists.

    python3 -I tools/import_words.py MonKeyboard-added-words-2026-12-23.tsv \\
        MonKeyboard-removed-words-2026-12-23.tsv
    python3 tools/refresh_words.py

The files are the app's Толь бичиг › share, from Үгс (added) and Хассан
(removed). Give either or both; a file from an older build holds both lists.
Removed words go to tools/denylist.txt and added ones to
tools/lists/added-words.txt; read the diff before running refresh_words.py.
What one person wants gone can be a real word, so anything in
tools/lists/keep-words.txt is left alone and reported.
"""

import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
DENYLIST = HERE / "denylist.txt"
ADDED = HERE / "lists/added-words.txt"
KEEP = HERE / "lists/keep-words.txt"
WORD = re.compile(r"[а-яёөү]+(-[а-яёөү]+)*")


def read(path):
    if not path.exists():
        return set()
    lines = path.read_text(encoding="utf-8").splitlines()
    return {w for w in (line.split("#")[0].strip() for line in lines) if w}


def main():
    added, removed, odd = [], [], []
    lines = [line for path in sys.argv[1:]
             for line in pathlib.Path(path).read_text(encoding="utf-8").splitlines()[1:]]
    for line in lines:
        action, word = line.split("\t")[:2]
        if not WORD.fullmatch(word):
            odd.append(word)
        elif action == "added":
            added.append(word)
        elif action == "removed":
            removed.append(word)

    denied, kept, known = read(DENYLIST), read(KEEP), read(ADDED)
    new_removed = [w for w in removed if w not in denied and w not in kept]
    new_added = [w for w in added if w not in known]
    for path, words in ((DENYLIST, new_removed), (ADDED, new_added)):
        if words:
            with open(path, "a", encoding="utf-8") as f:
                f.write("".join(w + "\n" for w in words))
    print(f"denylist.txt: {len(new_removed)} new of {len(removed)} removed")
    print(f"added-words.txt: {len(new_added)} new of {len(added)} added")
    for label, words in (
        ("removed but on the keep list, left in", [w for w in removed if w in kept]),
        ("added but denied, needs a decision", [w for w in added if w in denied]),
        ("not Mongolian letters, skipped", odd),
    ):
        if words:
            print(f"{label}: {' '.join(words)}")


if __name__ == "__main__":
    main()
