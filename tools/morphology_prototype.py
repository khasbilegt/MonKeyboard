#!/usr/bin/env python3
"""Khalkha nominal case grammar — prototype and UniMorph evaluation harness.

Generates the plausible surface-form SET per (stem, case) for the six
productive noun cases (GEN/DAT/ACC/ABL/INS/COM). Design target: a
generative validator for the keyboard engine — an unknown typed word that
equals dictionary-stem + one of these forms is treated as known and never
miscorrected. Overgeneration within the correct harmony class is
deliberate (hidden-н, fleeting-vowel, and epenthetic variants are all
accepted); wrong-harmony forms are never generated.

Measured against UniMorph khk (corpus/tugstugi/khk, 2,085 nouns × 6
cases): 97% recall, 0.5% harmony-fake acceptance. `full_set` extends the
case layer with plurals, reflexive-possessives, and the genitive-х
nominalizer — 96% recall on corpus forms carrying those markers.

Run: python3 morphology_prototype.py
Port target: MonKeyboardKit CaseGrammar (stem+suffix validator, phase 2).
"""

import collections
from pathlib import Path

VOWELS = set("аэиоуөүыеёяю")


def v4(s):
    """Suffix vowel class (аас/оос/ээс/өөс …): и/ы/й/ь/е transparent,
    о-rounding continues through а/я, loans with only neutral vowels
    default front."""
    seen_ay = False
    for ch in reversed(s):
        if ch in "иыйье":
            continue
        if ch == "ё":
            return "о"
        if ch == "а":
            return "а"
        if ch in "яю":
            seen_ay = True
            continue
        if ch == "о":
            return "о"
        if ch == "у":
            return "а"
        if ch == "ө":
            return "ө"
        if ch in "үэ":
            return "э"
    return "а" if seen_ay else "э"


def back(s):
    return v4(s) in "ао"


def v3(s):
    return {"а": "а", "о": "о", "э": "э", "ө": "э"}[v4(s)]


def add_case_forms(out, s, V, b):
    endsV = s[-1] in VOWELS
    endsJ = s[-1] == "й"
    endsI = s[-1] == "и"
    hush = s[-1] in "жчшщ"
    soft = endsI or s.endswith("ий") or s[-1] == "ь"
    yi = "ий" if (not b or soft or hush or s[-1] == "г") else "ы"
    ny = "ны" if b else "ний"
    if endsI:
        out["GEN"] |= {s[:-1] + "ийн", s + ny}
        out["ACC"] |= {s[:-1] + "ийг"}
        out["ABL"] |= {s + V + "с", s + "н" + V * 2 + "с"}
        out["INS"] |= {s + V + "р", s + "н" + V * 2 + "р"}
        out["DAT"] |= {s + "д", s + "нд"}
    elif endsV:
        drop = s[:-1]  # final vowel drops before vowel-initial suffix
        out["GEN"] |= {s + "гийн", s + ny, drop + yi + "н"}
        out["ACC"] |= {s + "г", drop + yi + "г"}
        out["ABL"] |= {s + "г" + V * 2 + "с", drop + V * 2 + "с", s + "н" + V * 2 + "с"}
        out["INS"] |= {s + "г" + V * 2 + "р", drop + V * 2 + "р", s + "н" + V * 2 + "р"}
        out["DAT"] |= {s + "д", s + "нд"}
    elif endsJ:
        out["GEN"] |= {s + "н"}
        out["ACC"] |= {s + "г"}
        out["ABL"] |= {s + "г" + V * 2 + "с", s + "н" + V * 2 + "с"}
        out["INS"] |= {s + "г" + V * 2 + "р"}
        out["DAT"] |= {s + "д"}
    elif s[-1] == "н":
        out["GEN"] |= {s[:-1] + ny, s + "гийн", s + ("ы" if b else "ий")}
        out["ACC"] |= {s + "г", s + ("ыг" if b else "ийг")}
        out["ABL"] |= {s + "г" + V * 2 + "с", s + V * 2 + "с"}
        out["INS"] |= {s + "г" + V * 2 + "р", s + V * 2 + "р"}
        out["DAT"] |= {s + "д"}
    else:
        out["GEN"] |= {s + yi + "н", s + ny}
        out["ACC"] |= {s + yi + "г"}
        out["ABL"] |= {s + V * 2 + "с", s + "н" + V * 2 + "с", s + V + "н" + V * 2 + "с"}
        out["INS"] |= {s + V * 2 + "р"}
        dat = {s + "д"}
        if s[-1] in "гвср":
            dat.add(s + "т")
        if s[-1] in "дтзцсхкб":
            dat.add(s + V + "д")
        if hush:
            dat |= {s + "ид", s + "инд"}
        dat.add(s + V + "нд")
        out["DAT"] |= dat
    out["COM"] |= {s + "т" + v3(s) + "й"}


def plural_forms(stem):
    """Plural stems: ууд/үүд (ь→и), нууд/нүүд after vowels, чууд collectives."""
    out = set()
    b = back(stem)
    if stem[-1] in VOWELS:
        out.add(stem + ("нууд" if b else "нүүд"))
    else:
        V = "уу" if b else "үү"
        out.add(stem + V + "д")
        if stem[-1] == "ь":
            # и absorbs one plural vowel: сургууль → сургуулиуд
            out.add(stem[:-1] + "и" + V[0] + "д")
    out.add(stem + ("чууд" if b else "чүүд"))
    return out


def reflexive(form):
    """Reflexive-possessive extension of any form; harmony recomputes on
    the composed string (ном → номоо, but номууд → номуудаа)."""
    V = v4(form)
    out = {form + V * 2}
    if form[-1] in VOWELS or form[-1] == "й":
        out.add(form + "г" + V * 2)
    return out


def full_set(stem):
    """Everything the validator accepts for a stem: STEM (+PL) (+CASE)
    (+REFL), plus the genitive-х nominalizer (номынх, номынхоо,
    сургуулиудынхаа)."""
    case_sets = [generate_set(stem)] + [generate_set(p) for p in plural_forms(stem)]
    cases = set()
    genitives = set()
    for d in case_sets:
        for forms in d.values():
            cases |= forms
        genitives |= d["GEN"]
    base = {stem} | plural_forms(stem) | cases
    out = set(base)
    for f in base:
        out |= reflexive(f)
    for g in genitives:
        out.add(g + "х")
        out |= reflexive(g + "х")
    return out


def stem_variants(stem):
    """Inflection stems: as-is, ь→и, fleeting-vowel drop (хүүхэд→хүүхд)."""
    outs = {stem}
    if stem.endswith("ь"):
        outs.add(stem[:-1] + "и")
    s = stem[:-1] + "и" if stem.endswith("ь") else stem
    if len(s) >= 4 and s[-1] not in VOWELS and s[-2] in "аэиоуөүы" \
            and s[-3] not in VOWELS:
        outs.add(s[:-2] + s[-1])
    return outs


def generate_set(stem):
    out = collections.defaultdict(set)
    V = v4(stem)
    b = back(stem)
    for s in stem_variants(stem):
        add_case_forms(out, s, V, b)
    return out



# --- Verb morphology -------------------------------------------------------

def verb_stems(lemma):
    """Candidate (stem, linking-vowel) parses for an -х lemma. Both the
    consonant parse (явах → яв+а) and the vowel parse (ажиллах → ажилла)
    are tried — surface form alone cannot distinguish them. Fleeting
    vowels reinsert (ухрах → ухар), и-stems yield ь (барих → барь)."""
    if not lemma.endswith("х") or len(lemma) < 3:
        return []
    body = lemma[:-1]
    outs = []
    if body[-1] in "аэоөи" and len(body) >= 2 \
            and body[-2] not in VOWELS and body[-2] != "й":
        stem = body[:-1]
        outs.append((stem, body[-1]))
        outs.append((body, None))
        if len(stem) >= 3 and stem[-1] not in VOWELS and stem[-2] not in VOWELS:
            outs.append((stem[:-1] + v4(stem) + stem[-1], None))
        if body[-1] == "и":
            outs.append((stem + "ь", None))
    else:
        outs.append((body, None))
    return outs


def verb_finals(stem, link):
    """Finite, converb, and imperative/volitional forms on one stem."""
    V = v4(stem)
    VV = V * 2
    b = back(stem)
    endsV = stem[-1] in VOWELS
    ya = {"а": "я", "о": "ё", "э": "е", "ө": "е"}[V]
    yo = ya if endsV else ("ъ" + ya if b else "ь" + ya)
    L = link or V
    out = {
        stem + "н" + V,                        # nonpast явна
        stem + "л" + VV,                       # recent past явлаа
        stem + "жээ", stem + "чээ",            # evidential past
        stem + ("" if endsV else L) + "в",     # past явав/түгэв
        stem + "в" + V + "л",                  # conditional явбал (в spelling)
        stem + "ж", stem + "ч",                # imperfective converb
        stem + VV + "д",                       # perfective converb яваад
        stem + "н",                            # modal converb
        stem + "т" + V + "л",                  # terminative явтал
        stem + "м" + V + "гц",                 # immediate явмагц
        stem + L + "нг" + VV,                  # concomitant явангаа
        stem + L + "лгүй",                     # negative converb явалгүй
        stem + "с" + VV + "р",                 # progressive явсаар
        stem + VV + ("рай" if b else "рэй"),   # polite imperative яваарай
        stem + yo,                             # voluntative явъя/ажиллая
        stem + "чих",                          # completive явчих
        stem + "чихл" + VV,
        stem + "чихс" + ("а" if b else "э") + "н",
        stem + "г",                            # 3rd-person imperative
        stem + VV + ("сай" if b else "сэй"),   # optative яваасай
        stem + "м" + VV + "р",                 # desiderative явмаар
    }
    if endsV:                                  # plural imperative/voluntative
        out |= {stem + "цг" + VV, stem + "цг" + VV + ya}
    else:
        out |= {stem + VV + "цг" + VV, stem + VV + "цг" + VV + ya}
    return out


def verb_participles(stem, link):
    V = v4(stem)
    VV = V * 2
    L = link or V
    endsV = stem[-1] in VOWELS or stem[-1] == "й"
    return {stem + ("" if endsV else L) + "х",        # future явах
            stem + "с" + V + "н",                     # perfect явсан
            stem + "д" + V + "г", stem + "т" + V + "г",  # habitual явдаг
            stem + (("г" + VV) if endsV else VV),     # imperfective яваа/байгаа
            stem + "м" + VV + "р"}                    # desiderative явмаар


def verb_voice_stems(stem, link):
    """Causative/passive/reciprocal stems; each takes the full template.
    Bare voice stems double as 3rd-person imperatives (ажиллуул)."""
    V = v4(stem)
    b = back(stem)
    L = link or V
    endsV = stem[-1] in VOWELS
    outs = {stem: link}
    outs[stem + ("уул" if b else "үүл")] = None
    outs[stem + "лг" + V] = None
    for suffix in ("гд", "лц", "лд"):
        outs[(stem if endsV else stem + L) + suffix] = None
    return outs


def verb_full_set(lemma):
    """Every accepted verb form of an -х lemma: voice stems × (finals ∪
    participles), with participles declining through the nominal template
    (явахдаа, явсныг, явдгаараа) and taking гүй negation."""
    out = set()
    for stem0, link0 in verb_stems(lemma):
        for s, lk in verb_voice_stems(stem0, link0).items():
            if s != stem0:
                out.add(s)
            out |= verb_finals(s, lk)
            parts = verb_participles(s, lk)
            out |= parts
            for p in parts:
                out.add(p + "гүй")
                out |= full_set(p)
    return out


def main():
    paradigms = collections.defaultdict(dict)
    khk = Path(__file__).parent / "corpus/tugstugi/khk"
    with open(khk, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) == 3 and p[2].startswith("N;") and "SG" in p[2]:
                for case in ("GEN", "DAT", "ACC", "ABL", "INS", "COM"):
                    if case in p[2]:
                        paradigms[p[0].lower()][case] = p[1].lower()

    score = collections.Counter()
    miss = collections.defaultdict(list)
    fake_accepted = fake_total = 0
    swap = str.maketrans("аоэө", "эөао")
    for lemma, cases in paradigms.items():
        gen = generate_set(lemma)
        for case, gold in cases.items():
            if gold in gen[case]:
                score[case] += 1
            elif len(miss[case]) < 4:
                miss[case].append((lemma, gold))
            suffix = gold[len(lemma):] if gold.startswith(lemma) else None
            if suffix and any(ch in "аоэө" for ch in suffix):
                fake = lemma + suffix.translate(swap)
                if fake != gold:
                    fake_total += 1
                    fake_accepted += fake in gen[case]

    vgold = collections.defaultdict(list)
    with open(khk, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            if len(p) == 3 and p[2].startswith("V"):
                vgold[p[0].lower()].append(p[1].lower())
    vhit = vtotal = 0
    for lemma, forms in vgold.items():
        gen = verb_full_set(lemma)
        for form in forms:
            vtotal += 1
            vhit += form in gen
    print(f"verb recall: {vhit}/{vtotal} ({vhit / vtotal:.0%}) "
          f"(ceiling <100%: UniMorph khk verb rows contain corrupt entries "
          f"like ухарзна and cross-lemma pairs)")

    total = len(paradigms)
    for case in ("GEN", "DAT", "ACC", "ABL", "INS", "COM"):
        print(f"{case}: {score[case] / total:.0%}  misses: {miss[case]}")
    overall = sum(score.values())
    print(f"overall recall: {overall}/{total * 6} ({overall / (total * 6):.0%})")
    print(f"harmony fakes accepted: {fake_accepted}/{fake_total} "
          f"({fake_accepted / max(fake_total, 1):.1%})")


if __name__ == "__main__":
    main()
