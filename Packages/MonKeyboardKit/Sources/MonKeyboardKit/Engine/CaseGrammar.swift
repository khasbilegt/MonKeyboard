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
            case "а", "я", "ю": seenAY = true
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
        let V = String(v4(stem))
        let VV = V + V
        let b = isBack(stem)
        var out: Set<String> = []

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
                out.formUnion([base + "ийн", s + ny,
                               base + "ийг",
                               s + V + "с", s + "н" + VV + "с",
                               s + V + "р", s + "н" + VV + "р",
                               s + "д", s + "нд"])
            } else if endsV {
                let drop = String(s.dropLast())
                out.formUnion([s + "гийн", s + ny, drop + yi + "н",
                               s + "г", drop + yi + "г",
                               s + "г" + VV + "с", drop + VV + "с", s + "н" + VV + "с",
                               s + "г" + VV + "р", drop + VV + "р", s + "н" + VV + "р",
                               s + "д", s + "нд"])
            } else if endsJ {
                out.formUnion([s + "н", s + "г",
                               s + "г" + VV + "с", s + "н" + VV + "с",
                               s + "г" + VV + "р",
                               s + "д"])
            } else if last == "н" {
                let base = String(s.dropLast())
                out.formUnion([base + ny, s + "гийн", s + (b ? "ы" : "ий"),
                               s + "г", s + (b ? "ыг" : "ийг"),
                               s + "г" + VV + "с", s + VV + "с",
                               s + "г" + VV + "р", s + VV + "р",
                               s + "д"])
            } else {
                out.formUnion([s + yi + "н", s + ny,
                               s + yi + "г",
                               s + VV + "с", s + "н" + VV + "с", s + V + "н" + VV + "с",
                               s + VV + "р",
                               s + "д", s + V + "нд"])
                if "гвср".contains(last) { out.insert(s + "т") }
                if "дтзцсхкб".contains(last) { out.insert(s + V + "д") }
                if hush { out.formUnion([s + "ид", s + "инд"]) }
            }
            out.insert(s + "т" + String(v3(s)) + "й")
        }
        return out
    }

    /// True when `word` (lowercased, unknown to the dictionary) reads as
    /// dictionary-stem + a generated case form. Longest stems first; the
    /// generated suffixes span 1–4 letters beyond the stem. Surface stems
    /// are mapped back to their dictionary lemma where inflection mutated
    /// them: fleeting vowel re-inserted (хүүхд → хүүхэд), и → ь (ами → амь).
    public static func validates(_ word: String, lexicon: any Lexicon) -> Bool {
        guard word.count >= 4, !word.contains("-") else { return false }
        let chars = Array(word)
        let shortestStem = max(2, chars.count - 6)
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
                if caseForms(of: lemma).contains(word) { return true }
            }
        }
        return false
    }
}
