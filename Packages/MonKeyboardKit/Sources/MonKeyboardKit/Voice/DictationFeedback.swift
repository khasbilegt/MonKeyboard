#if canImport(UIKit)
import AudioToolbox
import UIKit

/// What the system's dictation does when it starts, stops and fails: its tone,
/// or a tap in silent mode. That is what iOS 27's own speech framework answers
/// for each ringer state (docs/VOICE.md).
@MainActor
final class DictationFeedback {
    enum Cue: String {
        case begin = "DictationBegin"
        case end = "DictationConfirm"
        case failure = "DictationCancel"
    }

    var playsHaptics = true
    /// The microphone waits for the tone: never let it wait for good.
    var longestWait: TimeInterval = 0.7
    private let haptics = UIImpactFeedbackGenerator(style: .medium)
    private var sounds: [Cue: SystemSoundID] = [:]

    /// `then` runs when the tone is over, or at once in silent mode.
    func play(_ cue: Cue, then: @escaping @MainActor () -> Void) {
        haptics.prepare()
        let started = CACurrentMediaTime()
        var isOver = false
        let finish = { @MainActor [weak self] (played: Bool) in
            guard !isOver else { return }
            isOver = true
            // No API tells about silent mode. But a tone lasts 0.3 s, and one
            // iOS did not play is "finished" at once.
            if played, CACurrentMediaTime() - started < 0.1, let self, self.playsHaptics {
                self.haptics.impactOccurred()
            }
            then()
        }
        // @Sendable: iOS calls this on a queue of its own, not the main one.
        AudioServicesPlaySystemSoundWithCompletion(sound(for: cue)) { @Sendable in
            DispatchQueue.main.async { MainActor.assumeIsolated { finish(true) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + longestWait) { MainActor.assumeIsolated { finish(false) } }
    }

    private func sound(for cue: Cue) -> SystemSoundID {
        if let sound = sounds[cue] { return sound }
        var sound: SystemSoundID = 0
        let file = URL(fileURLWithPath: "/System/Library/Audio/UISounds/\(cue.rawValue).caf")
        if AudioServicesCreateSystemSoundID(file as CFURL, &sound) != kAudioServicesNoError || sound == 0 {
            sound = cue == .begin ? 1113 : 1114 // begin_record and end_record, older and always there
        }
        sounds[cue] = sound
        return sound
    }
}
#endif
