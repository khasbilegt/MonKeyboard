import Testing
@testable import MonKeyboardKit

/// Chat-style Latin Mongolian against the shipped dictionary. These are
/// the strings people actually type (u for у/ү/ө, i for и/й/ы, dropped
/// digraph markers), so they double as the accuracy probe: a failure here
/// is a ranking regression, not a table typo.
@Suite struct TransliterationBundledTests {

    static let engine = TransliterationEngine(
        lexicon: Dictionaries.bundled(), english: EnglishWords.bundled,
        contextModel: nil
    )

    static let cases: [(String, String)] = [
        ("sain", "сайн"), ("baina", "байна"), ("bainuu", "байнуу"),
        ("uu", "уу"), ("bayarlalaa", "баярлалаа"), ("uildver", "үйлдвэр"),
        ("unuudur", "өнөөдөр"), ("margaash", "маргааш"), ("uulzaya", "уулзая"),
        ("bi", "би"), ("chi", "чи"), ("ta", "та"), ("bid", "бид"),
        ("yavna", "явна"), ("irne", "ирнэ"), ("medehgui", "мэдэхгүй"),
        ("hereggui", "хэрэггүй"), ("bolno", "болно"), ("bolohgui", "болохгүй"),
        ("mongol", "монгол"), ("ulaanbaatar", "улаанбаатар"), ("surguuli", "сургууль"),
        ("huuhed", "хүүхэд"), ("ger", "гэр"), ("gertee", "гэртээ"), ("ajil", "ажил"),
        ("ajildaa", "ажилдаа"), ("tsag", "цаг"), ("tsagt", "цагт"), ("sonin", "сонин"),
        ("yum", "юм"), ("yamar", "ямар"), ("yu", "юу"), ("hen", "хэн"), ("haana", "хаана"),
        ("hezee", "хэзээ"), ("odoo", "одоо"), ("daraa", "дараа"), ("bas", "бас"),
        ("tegeed", "тэгээд"), ("bolson", "болсон"), ("hiisen", "хийсэн"), ("uzsen", "үзсэн"),
        ("uns", "үнс"), ("nom", "ном"), ("nomiin", "номын"), ("bagshiin", "багшийн"),
        ("saihan", "сайхан"), ("goy", "гоё"), ("tiim", "тийм"), ("ugui", "үгүй"),
        ("za", "за"), ("sanaa", "санаа"), ("hool", "хоол"), ("idsen", "идсэн"),
        ("undaa", "ундаа"), ("us", "ус"), ("tsai", "цай"), ("mah", "мах"),
        // Silent ъ/ь, single letters (owner-reported 2026-10-06)
        ("bolyo", "болъё"), ("hereldye", "хэрэлдье"), ("l", "л"), ("ch", "ч"),
        ("ni", "нь"), ("ve", "вэ"), ("surguuli", "сургууль"),
        ("idye", "идье"), ("id'ye", "идье"), ("id'e", "идье"),
    ]

    @Test func chatLatinConverts() {
        var misses: [String] = []
        for (latin, expected) in Self.cases {
            let pill = Self.engine.suggestions(forCurrentWord: latin).first { $0.isAutocorrect }?.text
            if pill != expected {
                let alternatives = Self.engine.suggestions(forCurrentWord: latin).map(\.text)
                misses.append("\(latin) → \(pill ?? "nil") (wanted \(expected)) \(alternatives)")
            }
        }
        let accuracy = Double(Self.cases.count - misses.count) / Double(Self.cases.count)
        print("translit chat-Latin top-1: \(Self.cases.count - misses.count)/\(Self.cases.count)")
        for miss in misses { print("  MISS \(miss)") }
        #expect(accuracy >= 0.9, "\(misses)")
    }

    @Test func englishWordsStayLatinAgainstTheFullDictionary() {
        for word in ["the", "and", "you", "iphone", "ok", "hello", "thanks", "facebook", "meeting"] {
            let suggestions = Self.engine.suggestions(forCurrentWord: word)
            #expect(suggestions[0].isAutocorrect, Comment(rawValue: "\(word): \(suggestions.map(\.text))"))
        }
    }

    @Test func latencyStaysInBudget() {
        let clock = ContinuousClock()
        var worst: Duration = .zero
        for (latin, _) in Self.cases {
            let elapsed = clock.measure { _ = Self.engine.suggestions(forCurrentWord: latin) }
            worst = max(worst, elapsed)
        }
        print("translit worst keystroke: \(worst)")
        #expect(worst < .milliseconds(150)) // debug-build bound, see CorrectionEngine latency test
    }
}
