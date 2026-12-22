import Foundation

/// Which of the words this person keeps finishing the engines should know
/// about, decided from `PersonalModel` when the keyboard loads its data.
public struct LearnedVocabulary: Equatable, Sendable {

    /// Words outside the dictionary that count as theirs from now on: known,
    /// never corrected away, and swipeable.
    public let promoted: [String]
    /// The words they use most, for the unpruned candidate search.
    public let habitual: [String]

    public init(model: PersonalModel, dictionary: any Lexicon,
                taught: Set<String> = [], excluded: Set<String> = [],
                abbreviations: [String: String] = Abbreviations.bundled,
                promotedLimit: Int, habitualLimit: Int) {
        /// уих is how УИХ is learned (learning is case-blind). Treating it as
        /// a word of its own would end the very correction that produced it.
        func isAbbreviation(_ word: String) -> Bool {
            abbreviations[word] != nil
                || word.firstIndex(of: "-").map { abbreviations[String(word[..<$0])] != nil } == true
        }
        promoted = model
            .frequentWords(minimumCount: PersonalModel.promotionCount, limit: promotedLimit)
            .map(\.word)
            .filter {
                !taught.contains($0) && !excluded.contains($0)
                    && !isAbbreviation($0) && !dictionary.contains($0)
            }
        // An unknown word finished twice may still be a typo made twice: until
        // it is promoted it must not become something to correct towards.
        let own = taught.union(promoted)
        habitual = model
            .frequentWords(minimumCount: 2, limit: habitualLimit)
            .map(\.word)
            .filter { !excluded.contains($0) && (own.contains($0) || dictionary.contains($0)) }
    }
}
