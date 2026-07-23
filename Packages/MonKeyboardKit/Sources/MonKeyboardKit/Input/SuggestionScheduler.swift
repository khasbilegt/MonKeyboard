import Foundation

/// Runs suggestion queries off the main thread so a slow engine can never
/// freeze typing. Requests are serialized and generation-stamped: a request
/// superseded by a newer keystroke is skipped before computing when possible,
/// and its result is never delivered.
public final class SuggestionScheduler: @unchecked Sendable {

    private let queue = DispatchQueue(label: "MonKeyboardKit.suggestions", qos: .userInteractive)
    private let lock = NSLock()
    private var latest = 0

    public init() {}

    private var currentGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    /// Compute `compute()` on the background queue and hand the result to
    /// `deliver` on the main actor — unless a newer `schedule` call has
    /// superseded this one by then.
    public func schedule(
        compute: @escaping @Sendable () -> [Suggestion],
        deliver: @escaping @MainActor @Sendable ([Suggestion]) -> Void
    ) {
        lock.lock()
        latest += 1
        let generation = latest
        lock.unlock()

        queue.async { [weak self] in
            guard let self, self.currentGeneration == generation else { return }
            let list = compute()
            DispatchQueue.main.async {
                guard self.currentGeneration == generation else { return }
                MainActor.assumeIsolated { deliver(list) }
            }
        }
    }
}
