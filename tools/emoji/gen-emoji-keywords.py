#!/usr/bin/env python3 -I
"""Build MonKeyboardKit's emoji-keywords.tsv from Unicode CLDR annotations.

One line per emoji in emoji-order.txt (Apple's spelling):
    <emoji> TAB <mongolian keywords, '|'-separated> TAB <english keywords>
The CLDR short name ("tts") comes first in each list, then the keywords.
Lower-cased; CLDR keys lack the U+FE0F Apple sometimes adds, so lookups
fall back to the FE0F-stripped form.

Inputs (CLDR JSON, pin the version in the commit message):
    https://github.com/unicode-org/cldr-json  cldr-annotations-full +
    cldr-annotations-derived-full, locales mn and en.

    python3 -I tools/emoji/gen-emoji-keywords.py <cldr-dir> \
        > Packages/MonKeyboardKit/Sources/MonKeyboardKit/Resources/emoji-keywords.tsv
where <cldr-dir> holds ann-mn.json der-mn.json ann-en.json der-en.json.
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
ORDER = ROOT / "Packages/MonKeyboardKit/Sources/MonKeyboardKit/Resources/emoji-order.txt"


def load(cldr: pathlib.Path, locale: str) -> dict:
    merged = {}
    for name in (f"ann-{locale}.json", f"der-{locale}.json"):
        data = json.loads((cldr / name).read_text(encoding="utf-8"))
        block = data.get("annotations") or data.get("annotationsDerived")
        merged.update(block.get("annotations", block))
    return {key.replace("️", ""): value for key, value in merged.items()}


def keywords(entry: dict) -> list:
    seen, out = set(), []
    for word in entry.get("tts", []) + entry.get("default", []):
        word = " ".join(word.lower().replace("|", " ").split())
        if word and word not in seen:
            seen.add(word)
            out.append(word)
    return out


def main() -> None:
    cldr = pathlib.Path(sys.argv[1])
    mn, en = load(cldr, "mn"), load(cldr, "en")
    lines = ORDER.read_text(encoding="utf-8").split("\n")
    emoji = []
    for index, line in enumerate(lines):
        if line.startswith("@") and line != "@defaultRecents":
            emoji += [e for e in lines[index + 1].split(" ") if e]
    for e in emoji:
        key = e.replace("️", "")
        print(f"{e}\t{'|'.join(keywords(mn.get(key, {})))}\t{'|'.join(keywords(en.get(key, {})))}")


main()
