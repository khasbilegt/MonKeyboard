import Foundation
import Testing
@testable import MonKeyboardKit

/// Mirrors representative cases from tools/morphology_prototype.py — the
/// prototype's UniMorph harness is the full oracle; this locks the port.
@Suite struct CaseGrammarTests {

    @Test(arguments: [
        // (stem, valid inflected form)
        ("ном", "номын"), ("ном", "номд"), ("ном", "номтой"), ("ном", "номоос"),
        ("багш", "багшийн"), ("багш", "багшид"), ("багш", "багштай"),
        ("гэр", "гэрийн"), ("гэр", "гэрт"), ("гэр", "гэрээс"), ("гэр", "гэртэй"),
        ("дуу", "дууны"), ("дуу", "дуунд"), ("дуу", "дуунаас"),
        ("хүүхэд", "хүүхдийн"), ("хүүхэд", "хүүхдийг"),
        ("амь", "амины"), ("амь", "аминд"), ("амь", "амиар"),
        ("далай", "далайн"), ("далай", "далайг"), ("далай", "далайгаар"),
        ("шүүх", "шүүхэд"), ("отряд", "отрядод"), ("соёл", "соёлтой"),
        ("хүн", "хүний"), ("хүн", "хүнд"), ("булан", "булангийн"),
    ])
    func generatesRealForms(stem: String, form: String) {
        #expect(CaseGrammar.caseForms(of: stem).contains(form),
                "\(stem) should generate \(form)")
    }

    @Test(arguments: [
        // Wrong-harmony forms must never be generated — the correction
        // path owns them (harmony shadows + twin candidates).
        ("ном", "номийн"), ("ном", "номтэй"), ("ном", "номөөс"),
        ("багш", "багшын"), ("гэр", "гэртой"), ("гэр", "гэрын"),
        ("дуу", "дууний"), ("соёл", "соёлтай"),
    ])
    func neverGeneratesWrongHarmony(stem: String, fake: String) {
        #expect(!CaseGrammar.caseForms(of: stem).contains(fake),
                "\(stem) must not generate \(fake)")
    }

    @Test(arguments: [
        // Plural, reflexive-possessive, and nominalizer compositions.
        ("ном", "номууд"), ("ном", "номуудаа"), ("ном", "номоо"),
        ("ном", "номынхоо"), ("ном", "номуудаас"),
        ("гэр", "гэртээ"), ("гэр", "гэрээсээ"), ("гэр", "гэрийнхээ"),
        ("сургууль", "сургуулиуд"), ("сургууль", "сургуулиудынхаа"),
        ("найз", "найзтайгаа"), ("монгол", "монголчууд"),
    ])
    func generatesCompositions(stem: String, form: String) {
        #expect(CaseGrammar.fullForms(of: stem).contains(form),
                "\(stem) should generate \(form)")
    }

    @Test(arguments: [
        ("ном", "номуудээ"), ("гэр", "гэртоо"), ("найз", "найзтэйгээ"),
        ("монгол", "монголчүүд"),
    ])
    func compositionsKeepHarmony(stem: String, fake: String) {
        #expect(!CaseGrammar.fullForms(of: stem).contains(fake),
                "\(stem) must not generate \(fake)")
    }

    @Test(arguments: [
        // Finite, converb, imperative, voice, and participle+case chains.
        ("явах", "явна"), ("явах", "явлаа"), ("явах", "яваад"), ("явах", "явж"),
        ("явах", "явсан"), ("явах", "явдаг"), ("явах", "явахдаа"),
        ("явах", "явсангүй"), ("явах", "явуулж"), ("явах", "явчихлаа"),
        ("явах", "яваарай"), ("явах", "явмаар"), ("явах", "явъя"),
        ("түгэх", "түгэв"), ("түгэх", "түгтэл"), ("түгэх", "түгмэгц"),
        ("ажиллах", "ажилладаг"), ("ажиллах", "ажиллая"),
        ("ажиллах", "ажиллацгаая"), ("ажиллах", "ажиллуул"),
        ("өгөх", "өгье"), ("өгөх", "өглөө"),
    ])
    func generatesVerbForms(lemma: String, form: String) {
        #expect(CaseGrammar.verbForms(ofLemma: lemma, contain: form),
                "\(lemma) should generate \(form)")
    }

    @Test(arguments: [
        // Wrong harmony or wrong linking — must not be generated.
        ("явах", "явнэ"), ("явах", "явлээ"), ("явах", "явдэг"),
        ("түгэх", "түгав"), ("өгөх", "өгъя"),
    ])
    func verbFormsKeepHarmony(lemma: String, fake: String) {
        #expect(!CaseGrammar.verbForms(ofLemma: lemma, contain: fake),
                "\(lemma) must not generate \(fake)")
    }

    @Test func validatesVerbFormsAgainstLexicon() {
        let lexicon = MemoryLexicon(entries: [("явах", 1000), ("түгэх", 100)])
        #expect(CaseGrammar.validates("явлаа", lexicon: lexicon))
        #expect(CaseGrammar.validates("явахдаа", lexicon: lexicon))
        #expect(CaseGrammar.validates("явуулсан", lexicon: lexicon))
        #expect(CaseGrammar.validates("түгмэгц", lexicon: lexicon))
        #expect(!CaseGrammar.validates("явлээ", lexicon: lexicon))
        #expect(!CaseGrammar.validates("түгмагц", lexicon: lexicon))
    }

    @Test func validatesAgainstLexicon() {
        let lexicon = MemoryLexicon(entries: [
            ("ном", 1000), ("багш", 1000), ("хүүхэд", 1000), ("хасбилэгт", 30),
        ])
        #expect(CaseGrammar.validates("номын", lexicon: lexicon))
        #expect(CaseGrammar.validates("багшийн", lexicon: lexicon))
        #expect(CaseGrammar.validates("хүүхдийн", lexicon: lexicon))
        #expect(CaseGrammar.validates("хасбилэгтэд", lexicon: lexicon))

        #expect(!CaseGrammar.validates("номийн", lexicon: lexicon))
        #expect(!CaseGrammar.validates("багшын", lexicon: lexicon))
        #expect(!CaseGrammar.validates("жждлт", lexicon: lexicon))
    }
}
