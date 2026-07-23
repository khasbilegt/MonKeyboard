import Foundation

/// Khalkha nominal case grammar: generates the plausible surface forms of
/// the six productive noun cases (GEN/DAT/ACC/ABL/INS/COM) for a stem, and
/// validates unknown typed words as stem + case form so valid inflections
/// the dictionary never saw are not autocorrected away.
///
/// Port of `tools/morphology_prototype.py` — keep the two in sync; the
/// prototype carries the UniMorph evaluation harness (96% recall over
/// 12,510 forms, 0.6% harmony-fake acceptance). Overgeneration within the
/// correct harmony class is deliberate (hidden-н, fleeting-vowel and
/// epenthetic variants all accepted); wrong-harmony forms are never
/// generated, so харmony typos (багшын, номийн) stay correctable.
public enum CaseGrammar {

    private static let vowels = Set("аэиоуөүыеёяю")

    /// Suffix vowel class (аас/оос/ээс/өөс …): и/ы/й/ь/е transparent,
    /// о-rounding continues through а/я, loans with only neutral vowels
    /// default front.
    static func v4(_ s: String) -> Character {
        var seenAY = false
        for ch in s.reversed() {
            switch ch {
            case "и", "ы", "й", "ь", "е": continue
            case "ё": return "о"
            case "а": return "а"
            case "я", "ю": seenAY = true
            case "о": return "о"
            case "у": return "а"
            case "ө": return "ө"
            case "ү", "э": return "э"
            default: continue
            }
        }
        return seenAY ? "а" : "э"
    }

    private static func isBack(_ s: String) -> Bool {
        let v = v4(s)
        return v == "а" || v == "о"
    }

    private static func v3(_ s: String) -> Character {
        let v = v4(s)
        return v == "ө" ? "э" : v
    }

    /// Inflection stems: as-is, ь→и, fleeting-vowel drop (хүүхэд→хүүхд).
    static func stemVariants(_ stem: String) -> Set<String> {
        var outs: Set<String> = [stem]
        var s = stem
        if s.hasSuffix("ь") {
            s = String(s.dropLast()) + "и"
            outs.insert(s)
        }
        let chars = Array(s)
        if chars.count >= 4,
           !vowels.contains(chars[chars.count - 1]),
           "аэиоуөүы".contains(chars[chars.count - 2]),
           !vowels.contains(chars[chars.count - 3]) {
            outs.insert(String(chars[..<(chars.count - 2)]) + String(chars[chars.count - 1]))
        }
        return outs
    }

    /// All plausible case forms of one stem (union over cases and stem
    /// variants) — the validator only needs membership.
    static func caseForms(of stem: String) -> Set<String> {
        formsBundle(of: stem).all
    }

    /// Case forms with the genitives tracked separately — they feed the
    /// -х nominalizer layer (номын → номынх → номынхоо).
    static func formsBundle(of stem: String) -> (all: Set<String>, genitives: Set<String>) {
        let V = String(v4(stem))
        let VV = V + V
        let b = isBack(stem)
        var out: Set<String> = []
        var gen: Set<String> = []

        for s in stemVariants(stem) {
            guard let last = s.last else { continue }
            let endsV = vowels.contains(last)
            let endsJ = last == "й"
            let endsI = last == "и"
            let hush = "жчшщ".contains(last)
            let soft = endsI || s.hasSuffix("ий") || last == "ь"
            let yi = (!b || soft || hush || last == "г") ? "ий" : "ы"
            let ny = b ? "ны" : "ний"

            if endsI {
                let base = String(s.dropLast())
                gen.formUnion([base + "ийн", s + ny])
                out.formUnion([base + "ийг",
                               s + V + "с", s + "н" + VV + "с",
                               s + V + "р", s + "н" + VV + "р",
                               s + "д", s + "нд"])
            } else if endsV {
                let drop = String(s.dropLast())
                gen.formUnion([s + "гийн", s + ny, drop + yi + "н"])
                out.formUnion([s + "г", drop + yi + "г",
                               s + "г" + VV + "с", drop + VV + "с", s + "н" + VV + "с",
                               s + "г" + VV + "р", drop + VV + "р", s + "н" + VV + "р",
                               s + "д", s + "нд"])
            } else if endsJ {
                gen.insert(s + "н")
                out.formUnion([s + "г",
                               s + "г" + VV + "с", s + "н" + VV + "с",
                               s + "г" + VV + "р",
                               s + "д"])
            } else if last == "н" {
                let base = String(s.dropLast())
                gen.formUnion([base + ny, s + "гийн", s + (b ? "ы" : "ий")])
                out.formUnion([s + "г", s + (b ? "ыг" : "ийг"),
                               s + "г" + VV + "с", s + VV + "с",
                               s + "г" + VV + "р", s + VV + "р",
                               s + "д"])
            } else {
                gen.formUnion([s + yi + "н", s + ny])
                out.formUnion([s + yi + "г",
                               s + VV + "с", s + "н" + VV + "с", s + V + "н" + VV + "с",
                               s + VV + "р",
                               s + "д", s + V + "нд"])
                if "гвср".contains(last) { out.insert(s + "т") }
                if "дтзцсхкб".contains(last) { out.insert(s + V + "д") }
                if hush { out.formUnion([s + "ид", s + "инд"]) }
            }
            out.insert(s + "т" + String(v3(s)) + "й")
        }
        return (out.union(gen), gen)
    }

    /// Plural stems: ууд/үүд (ь→и), нууд/нүүд after vowels, чууд/чүүд
    /// collectives.
    static func pluralForms(_ stem: String) -> Set<String> {
        guard let last = stem.last else { return [] }
        var out: Set<String> = []
        let b = isBack(stem)
        if vowels.contains(last) {
            out.insert(stem + (b ? "нууд" : "нүүд"))
        } else {
            let V = b ? "уу" : "үү"
            out.insert(stem + V + "д")
            if last == "ь" {
                // и absorbs one plural vowel: сургууль → сургуулиуд
                out.insert(String(stem.dropLast()) + "и" + String(V.first!) + "д")
            }
        }
        out.insert(stem + (b ? "чууд" : "чүүд"))
        return out
    }

    /// Reflexive-possessive extension of any form; harmony recomputes on
    /// the composed string (ном → номоо, but номууд → номуудаа).
    static func reflexive(_ form: String) -> Set<String> {
        guard let last = form.last else { return [] }
        let V = String(v4(form))
        var out: Set<String> = [form + V + V]
        if vowels.contains(last) || last == "й" {
            out.insert(form + "г" + V + V)
        }
        return out
    }

    /// Everything the validator accepts for a stem: STEM (+PL) (+CASE)
    /// (+REFL), plus the genitive-х nominalizer (номынх, номынхоо,
    /// сургуулиудынхаа).
    static func fullForms(of stem: String) -> Set<String> {
        let plurals = pluralForms(stem)
        var cases: Set<String> = []
        var genitives: Set<String> = []
        for stemForm in [stem] + Array(plurals) {
            let bundle = formsBundle(of: stemForm)
            cases.formUnion(bundle.all)
            genitives.formUnion(bundle.genitives)
        }
        var base: Set<String> = [stem]
        base.formUnion(plurals)
        base.formUnion(cases)
        var out = base
        for f in base {
            out.formUnion(reflexive(f))
        }
        for g in genitives {
            out.insert(g + "х")
            out.formUnion(reflexive(g + "х"))
        }
        return out
    }

    /// True when `word` (lowercased, unknown to the dictionary) reads as
    /// dictionary-stem + a generated form (case, plural, reflexive, and
    /// their compositions — suffixes span up to ~10 letters beyond the
    /// stem). Surface stems are mapped back to their dictionary lemma
    /// where inflection mutated them: fleeting vowel re-inserted
    /// (хүүхд → хүүхэд), и → ь (ами → амь).
    public static func validates(_ word: String, lexicon: any Lexicon) -> Bool {
        guard word.count >= 4, !word.contains("-") else { return false }
        let chars = Array(word)
        let shortestStem = max(2, chars.count - 12)
        for stemLength in stride(from: chars.count - 1, through: shortestStem, by: -1) {
            let surface = chars[..<stemLength]
            var lemmas = [String(surface)]
            if surface.last == "и" {
                lemmas.append(String(surface.dropLast()) + "ь")
            }
            if surface.count >= 3,
               !vowels.contains(surface[surface.count - 1]),
               !vowels.contains(surface[surface.count - 2]) {
                for v in "аэиоуөүы" {
                    lemmas.append(String(surface.dropLast()) + String(v)
                                  + String(surface[surface.count - 1]))
                }
            }
            for lemma in lemmas where lexicon.contains(lemma) {
                if fullForms(of: lemma).contains(word) { return true }
            }
        }
        return false
    }
}
