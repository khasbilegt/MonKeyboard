import AVFAudio
import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct VoiceTypingTests {

    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        proxy.insertText(initial)
        return (InputController(proxy: proxy), proxy)
    }

    // MARK: The key

    @Test func microphoneSitsRightOfTheSpaceBar() {
        let row = MongolianLayout.letters(withGlobe: false, emoji: true, dictation: true).rows.last!
        #expect(row.map(\.action) == [.switchLayer(.numbers), .emoji, .space, .dictation, .return])
        // The space bar alone pays for it: nothing else changes size.
        let plain = MongolianLayout.letters(withGlobe: false, emoji: true).rows.last!
        let total = row.map(\.width).reduce(0, +), plainTotal = plain.map(\.width).reduce(0, +)
        #expect(abs(total - plainTotal) < 0.02)
        let globe = MongolianLayout.numbers(withGlobe: true, emoji: true, dictation: true).rows.last!
        #expect(globe.map(\.action)
                == [.switchLayer(.letters), .nextKeyboard, .emoji, .space, .dictation, .return])
        let latin = LatinLayout.letters(withGlobe: false, emoji: true, dictation: true).rows.last!
        #expect(latin.contains { $0.action == .dictation })
    }

    @Test func onByDefaultButNotInAddressFields() {
        let address = MongolianLayout.letters(withGlobe: false, emoji: false, dictation: true).rows.last!
        #expect(!address.contains { $0.action == .dictation })
        let plain = MongolianLayout.letters(withGlobe: false, emoji: true).rows.last!
        #expect(!plain.contains { $0.action == .dictation })
        #expect(InputSettings().voiceTyping)
    }

    @Test func theAppsAnswerCountsOnlyWhereTheKeyboardHasNone() {
        #expect(!VoicePermission.isAllowed(.undetermined, appSaysYes: false))
        #expect(VoicePermission.isAllowed(.undetermined, appSaysYes: true)) // loaded before the user said yes
        #expect(VoicePermission.isAllowed(.granted, appSaysYes: false))
        #expect(!VoicePermission.isAllowed(.denied, appSaysYes: true)) // taken back since
    }

    // MARK: The recogniser's events

    @Test func partialsReplaceAndCommitsAppend() {
        var transcript = VoiceTranscript()
        #expect(transcript.apply(#"[{"type":"partial","open":[{"text":"Би","start":0,"end":1}],"tail":[{"text":"мар"}]}]"#)
                == .init(partial: "Би мар"))
        #expect(transcript.apply(#"[{"type":"partial","open":[{"text":"Би"},{"text":"маргааш"}],"tail":[]}]"#)
                == .init(partial: "Би маргааш"))
        #expect(transcript.apply(#"[{"type":"commit","words":[{"text":"Би"},{"text":"маргааш"},{"text":"явна."}]},{"type":"eou","at":3.1,"p":0.9}]"#)
                == .init(final: "Би маргааш явна."))
        #expect(transcript.apply("[]") == nil)
        #expect(transcript.apply("not json") == nil)
    }

    @Test func joinedPiecesTakeNoSpace() {
        var transcript = VoiceTranscript()
        #expect(transcript.apply(#"[{"type":"commit","words":[{"text":"Нэг."},{"text":"\n","join":true},{"text":"Хоёр.","join":true}]}]"#)
                == .init(final: "Нэг.\nХоёр."))
    }

    // MARK: Into the field

    @Test func wordsShowWhileRecognisedAndAreWrittenOnce() {
        let (c, proxy) = make()
        c.beginVoice()
        c.typeVoice(.init(partial: "Сайн"))
        #expect(proxy.markedText == "Сайн")
        #expect(proxy.textBeforeCursor?.isEmpty != false) // shown, not written
        c.synchronize() // hosts report each change
        c.typeVoice(.init(partial: "Сайн байна"))
        c.typeVoice(.init(final: "Сайн байна уу?", partial: ""))
        #expect(proxy.buffer == "Сайн байна уу?")
        c.typeVoice(.init(partial: "Би"))
        #expect(proxy.markedText == " Би")
        c.typeVoice(.init(final: "Би ирлээ."))
        c.endVoice()
        #expect(proxy.buffer == "Сайн байна уу? Би ирлээ.")
        #expect(!c.isDictating)
    }

    @Test func speechAfterTextGetsOneSpace() {
        for (before, after) in [("Тэр", "Тэр ирлээ."), ("Тэр ", "Тэр ирлээ."), ("(", "(ирлээ."), ("", "ирлээ.")] {
            let (c, proxy) = make(before)
            c.beginVoice()
            c.typeVoice(.init(final: "ирлээ."))
            c.endVoice()
            #expect(proxy.buffer == after)
        }
    }

    @Test func aKeyKeepsWhatIsShownAndStopsListening() {
        let (c, proxy) = make()
        var interrupted = 0
        c.onVoiceInterrupted = { interrupted += 1 }
        c.beginVoice()
        c.typeVoice(.init(partial: "Сайн байна уу"))
        c.handle(.input("?"))
        #expect(proxy.buffer == "Сайн байна уу?")
        #expect(interrupted == 1)
        // What the recogniser still says is no longer wanted.
        c.typeVoice(.init(final: "Сайн байна уу."))
        #expect(proxy.buffer == "Сайн байна уу?")
        c.handle(.input("б"))
        #expect(interrupted == 1)
    }

    @Test func endingWithNothingSaidChangesNothing() {
        let (c, proxy) = make("Тэр ")
        c.beginVoice()
        c.endVoice()
        #expect(proxy.buffer == "Тэр ")
        #expect(proxy.markedText == nil)
    }
}
