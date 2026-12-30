#if canImport(UIKit)
import Foundation
import Testing
import UIKit
@testable import MonKeyboardKit

/// The recogniser in a real web view. Simulator only, and only where the model
/// has been fetched (tools/voice/fetch.sh). The microphone itself is not
/// tested: samples stand in for it.
@MainActor
@Suite(.enabled(if: VoiceRecognizer.isBundled), .serialized)
struct VoiceRecognizerTests {

    /// Limits are generous: WebKit takes a second to start on a Mac of one's
    /// own, and most of a minute on GitHub's.
    private func wait(_ seconds: Double, until done: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func open() async -> (VoiceRecognizer, UIView) {
        let host = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        host.isHidden = false
        let voice = VoiceRecognizer(host: host)
        voice.play = { _, then in then() } // no tones out of the test machine
        voice.prepare()
        await wait(90) { voice.isReady }
        return (voice, host)
    }

    /// Both licences ask to be shipped with what they cover.
    @Test(arguments: [("tinyasr-LICENSE", "Apache License"), ("silero-vad-LICENSE", "Silero Team")])
    func licencesShipWithTheModel(file: String, says: String) throws {
        let url = try #require(SharedData.url("Voice/" + file, "txt"), "run tools/voice/fetch.sh again")
        #expect(try String(contentsOf: url, encoding: .utf8).contains(says))
    }

    @Test func pageMayUseTheMicrophone() async {
        var lines: [String] = []
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let voice = VoiceRecognizer(host: host)
        voice.play = { _, then in then() } // no tones out of the test machine
        voice.onDebug = { lines.append($0) }
        voice.prepare()
        await wait(90) { voice.isReady }
        #expect(voice.isReady)
        #expect(lines.contains { $0.contains("secure 1, mic 1") }, "\(lines)")
        voice.unload()
    }

    /// As the system's dictation: a tone before listening, one after, and none
    /// for a second tap that finds nothing to stop.
    @Test func tonesMarkTheStartAndTheEnd() async {
        let (voice, host) = await open()
        defer { voice.unload(); host.isHidden = true }
        var cues: [DictationFeedback.Cue] = [], toneOver: (() -> Void)?
        voice.play = { cue, then in cues.append(cue); toneOver = then }
        voice.start()
        #expect(cues == [.begin])
        #expect(voice.state == .starting)
        voice.stop() // before the tone was over
        await wait(30) { cues.count == 2 }
        #expect(cues == [.begin, .end])
        #expect(voice.state == .idle)
        toneOver?()
        voice.stop()
        #expect(voice.state == .idle)

        voice.listenWithoutHeartbeat()
        voice.stop()
        await wait(30) { voice.state == .idle && cues.count == 3 }
        #expect(cues == [.begin, .end, .end])
    }

    /// The real tones: iOS says "finished" on a queue of its own, which once
    /// crashed the keyboard.
    @Test func realTonesReportBack() async {
        let feedback = DictationFeedback()
        feedback.longestWait = 60 // only iOS's own answer counts here
        for cue in [DictationFeedback.Cue.begin, .end, .failure] {
            var isOver = false
            feedback.play(cue) { isOver = true }
            await wait(15) { isOver }
            #expect(isOver)
        }
    }

    /// The page turns the microphone off when the keyboard goes quiet. The
    /// keyboard must hear of it, or its next tap would wait for ever.
    @Test func aSilentKeyboardTurnsTheMicrophoneOffAndIsTold() async {
        let (voice, host) = await open()
        defer { voice.unload(); host.isHidden = true }
        voice.listenWithoutHeartbeat()
        await wait(1) { voice.state == .idle }
        #expect(voice.state == .listening)
        await wait(60) { voice.state == .idle }
        #expect(voice.state == .idle)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOICE_SAMPLES"] != nil))
    func aCancelledSessionSaysNothingInTheNext() async throws {
        let recording = try #require(ProcessInfo.processInfo.environment["VOICE_SAMPLES"])
        let data = try Data(contentsOf: URL(fileURLWithPath: recording))
        let (voice, host) = await open()
        defer { voice.unload(); host.isHidden = true }
        voice.recognize(samples: data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
        // Cancelled with the sentence in the recogniser's queue.
        var started = false
        voice.onUpdate = { _ in started = true }
        await wait(30) { started }
        voice.cancel()
        var text = ""
        voice.onUpdate = { text += $0.final + $0.partial }
        voice.recognize(samples: [Float](repeating: 0, count: 16_000))
        await wait(60) { voice.state == .idle }
        #expect(voice.state == .idle)
        #expect(text.isEmpty)
    }

    @Test func loadsTheModelAndRecognises() async throws {
        let (voice, host) = await open()
        defer { voice.unload(); host.isHidden = true }
        var lines: [String] = [], text = "", failure: String?
        voice.onDebug = { lines.append($0) }
        voice.onUpdate = { if !$0.final.isEmpty { text += (text.isEmpty ? "" : " ") + $0.final } }
        voice.onFailure = { failure = $0 }
        let before = MemoryFootprint.megabytes
        // Silence unless a recording is given: it still runs the whole path.
        var samples = [Float](repeating: 0, count: 16_000)
        let recording = ProcessInfo.processInfo.environment["VOICE_SAMPLES"]
        if let recording {
            let data = try Data(contentsOf: URL(fileURLWithPath: recording))
            samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        voice.recognize(samples: samples)
        await wait(60) { voice.state == .idle }
        print("VOICE-TEST", lines, "text:", text)
        #expect(voice.state == .idle)
        #expect(failure == nil)
        // The model stays out of this process: that is what lets a keyboard run it.
        #expect(MemoryFootprint.megabytes - before < 25)
        if recording != nil { #expect(text.lowercased().contains("маргааш өглөө")) }
    }
}
#endif
