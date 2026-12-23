import UIKit
import MonKeyboardKit

/// Turns what the keyboard sees into labelled `SwipeSample`s.
///
/// Two channels. **Prompted**: the app's playground has published a session
/// and the word it expects (`SwipeRecordingStore.activePrompt`), so every
/// committed swipe is labelled with that word — ground truth. **Passive**
/// (opt-in): outside a session, a swipe is remembered and written only when
/// the user corrects it, with the correction as the label. Tapping a bar
/// alternative is the strong form; deleting the word whole and entering
/// another is the weak form, kept only when the replacement's first and last
/// keys agree with where the finger started and stopped — a user who changed
/// their mind fails that test, a decoder miss passes it.
@MainActor
final class SwipeRecorder {

    /// Nil without Full Access — no container, nothing to write to.
    var store: SwipeRecordingStore?
    var recordsCorrections = false
    /// Keyboard-view width at the time of the swipe, stored with each sample.
    var layoutWidth: CGFloat = 0

    private struct Remembered {
        let stroke: GestureStroke
        let candidates: [GestureCandidate]
        let committed: String
        let at: CFTimeInterval
    }

    /// The last swipe, until something other than a correction happens to it.
    private var lastGesture: Remembered?
    /// A swipe deleted whole, waiting to see what the user enters instead.
    private var pendingRetype: Remembered?
    /// Longer than this between deleting and re-entering and the two are
    /// probably unrelated.
    private static let retypeWindow: CFTimeInterval = 30

    private let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String

    /// A swipe was decoded and its best candidate written.
    /// `revisedPrevious`: what this swipe rewrote the previous swiped word to,
    /// if it did (post-correction), recorded on this sample.
    func gestureCommitted(stroke: GestureStroke, candidates: [GestureCandidate], committed: String,
                          revisedPrevious: String? = nil, touchOffset: TouchOffset? = nil) {
        let now = CACurrentMediaTime()
        // A pending retype resolves with the word that replaced the deleted
        // one — here, another swipe's best guess. That guess may itself be
        // wrong, which is one reason `retyped` labels are the weak channel.
        resolveRetype(with: committed, at: now)

        if let prompt = SwipeRecordingStore.activePrompt(in: AppGroup.sharedDefaults) {
            write(label: prompt.target, source: .prompt, sessionID: prompt.sessionID,
                  stroke: stroke, candidates: candidates, committed: committed,
                  revisedPrevious: revisedPrevious, touchOffset: touchOffset)
            lastGesture = nil // inside a session the label is already known
            return
        }
        lastGesture = recordsCorrections
            ? Remembered(stroke: stroke, candidates: candidates, committed: committed, at: now)
            : nil
    }

    /// A swipe that read as no word at all. In a session the label is known;
    /// otherwise the word entered next is what it should have been, on the
    /// same terms as one retyped after a deletion.
    func gestureUnread(stroke: GestureStroke, touchOffset: TouchOffset) {
        lastGesture = nil
        if let prompt = SwipeRecordingStore.activePrompt(in: AppGroup.sharedDefaults) {
            write(label: prompt.target, source: .prompt, sessionID: prompt.sessionID,
                  stroke: stroke, candidates: [], committed: "", touchOffset: touchOffset)
        } else if recordsCorrections {
            pendingRetype = Remembered(stroke: stroke, candidates: [], committed: "", at: CACurrentMediaTime())
        }
    }

    /// The bar, or the button beside it, swapped the swiped word for
    /// `replacement`.
    func gestureReplaced(with replacement: String) {
        guard let gesture = lastGesture else { return }
        lastGesture = nil
        guard replacement.lowercased() != gesture.committed.lowercased() else { return }
        write(label: replacement, source: .picked, sessionID: nil,
              stroke: gesture.stroke, candidates: gesture.candidates, committed: gesture.committed)
    }

    /// Backspace removed the swiped word whole.
    func gestureDeleted() {
        pendingRetype = lastGesture
        lastGesture = nil
    }

    /// Any word finished by typing or a suggestion tap. Swipes report through
    /// `gestureCommitted` instead.
    func wordCommitted(_ word: String, source: InputController.WordCommitSource) {
        guard source != .gesture else { return }
        lastGesture = nil // the swipe is history once another word follows
        resolveRetype(with: word, at: CACurrentMediaTime())
    }

    private func resolveRetype(with word: String, at now: CFTimeInterval) {
        guard let pending = pendingRetype else { return }
        pendingRetype = nil
        guard now - pending.at < Self.retypeWindow,
              word.lowercased() != pending.committed.lowercased(),
              pending.stroke.plausiblyEncodes(word) else { return }
        write(label: word, source: .retyped, sessionID: nil,
              stroke: pending.stroke, candidates: pending.candidates, committed: pending.committed)
    }

    private func write(label: String, source: SwipeSample.LabelSource, sessionID: UUID?,
                       stroke: GestureStroke, candidates: [GestureCandidate], committed: String,
                       revisedPrevious: String? = nil, touchOffset: TouchOffset? = nil) {
        guard let store else { return }
        let label = SwipeSession.normalize(label)
        guard !label.isEmpty else { return }
        store.append(SwipeSample(
            sessionID: sessionID, label: label, source: source, committed: committed,
            stroke: stroke, candidates: candidates,
            layoutWidth: Double(layoutWidth), build: build, revisedPrevious: revisedPrevious,
            touchOffset: touchOffset
        ))
    }
}
