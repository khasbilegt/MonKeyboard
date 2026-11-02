import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct WordMorphTests {
    private func pieces(_ old: String, _ new: String) -> [WordMorph.Piece] {
        WordMorph(from: old, to: new).pieces
    }

    @Test func helpToHelloSwapsOnlyTheTail() {
        #expect(pieces("help", "hello") == [.keep(old: 0..<3, new: 0..<3), .remove(3..<4), .insert(3..<5)])
    }

    @Test func sandwichToBandKeepsTheSharedMiddle() {
        #expect(pieces("sandwich", "band") == [
            .remove(0..<1), .insert(0..<1), .keep(old: 1..<4, new: 1..<4), .remove(4..<8),
        ])
    }

    @Test func sameWordIsOneKeep() {
        #expect(pieces("сайн", "сайн") == [.keep(old: 0..<4, new: 0..<4)])
    }

    @Test func appearingAndVanishingWords() {
        #expect(pieces("", "сайн") == [.insert(0..<4)])
        #expect(pieces("сайн", "") == [.remove(0..<4)])
        #expect(pieces("", "") == [])
    }

    @Test func theSidesAreMatchedToo() {
        // "сай" first, then the final "н" on the right: only "ха" arrives.
        #expect(pieces("сайн", "сайхан") == [
            .keep(old: 0..<3, new: 0..<3), .insert(3..<5), .keep(old: 3..<4, new: 5..<6),
        ])
    }

    @Test func quotedLiteralKeepsQuotesAndSwapsOneLetter() {
        #expect(pieces("\u{201C}саин\u{201D}", "\u{201C}сайн\u{201D}") == [
            .keep(old: 0..<3, new: 0..<3), .remove(3..<4), .insert(3..<4), .keep(old: 4..<6, new: 4..<6),
        ])
    }

    @Test func aLoneSharedLetterStaysOnlyAtTheSameEnd() {
        // The first letter of a growing word stays.
        #expect(pieces("б", "байна") == [.keep(old: 0..<1, new: 0..<1), .insert(1..<5)])
        // One letter shared from opposite ends does not slide across.
        #expect(pieces("ab", "ca") == [.remove(0..<2), .insert(0..<2)])
    }

    @Test func equalRunsPreferTheOneThatMovesLeast() {
        // "ab" occurs twice in the new word; the aligned one is kept.
        #expect(pieces("abx", "abyab") == [.keep(old: 0..<2, new: 0..<2), .remove(2..<3), .insert(2..<5)])
    }

    @Test func everyLetterIsAccountedForExactlyOnce() {
        let pairs = [("sandwich", "band"), ("байна", "байгаа"), ("хэрэгтэй", "хэрэг"), ("abc", "xyz")]
        for (old, new) in pairs {
            var seenOld: [Int] = [], seenNew: [Int] = []
            for piece in WordMorph(from: old, to: new).pieces {
                switch piece {
                case let .keep(o, n):
                    seenOld += o; seenNew += n
                    #expect(Array(old)[o] == Array(new)[n])
                case let .remove(o): seenOld += o
                case let .insert(n): seenNew += n
                }
            }
            #expect(seenOld == Array(0..<old.count), "\(old)→\(new)")
            #expect(seenNew == Array(0..<new.count), "\(old)→\(new)")
        }
    }
}
