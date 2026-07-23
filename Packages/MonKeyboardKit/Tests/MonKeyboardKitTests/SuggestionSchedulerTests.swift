import XCTest
@testable import MonKeyboardKit

final class SuggestionSchedulerTests: XCTestCase {

    private final class DeliveryLog: @unchecked Sendable {
        private let lock = NSLock()
        private var texts: [[String]] = []
        func append(_ list: [Suggestion]) {
            lock.lock()
            texts.append(list.map(\.text))
            lock.unlock()
        }
        var all: [[String]] {
            lock.lock()
            defer { lock.unlock() }
            return texts
        }
    }

    /// A request superseded before it finishes must never deliver; the
    /// freshest request always does.
    func testDeliversOnlyFreshestResult() {
        let scheduler = SuggestionScheduler()
        let log = DeliveryLog()
        let fresh = expectation(description: "freshest result delivered")

        scheduler.schedule(
            compute: {
                usleep(30_000) // slow engine query, superseded mid-flight
                return [Suggestion(text: "stale")]
            },
            deliver: { list in log.append(list) }
        )
        scheduler.schedule(
            compute: { [Suggestion(text: "fresh")] },
            deliver: { list in
                log.append(list)
                fresh.fulfill()
            }
        )

        wait(for: [fresh], timeout: 5)
        // Give the superseded delivery a chance to (wrongly) arrive.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        XCTAssertEqual(log.all, [["fresh"]])
    }

    /// The single latest request goes through end to end.
    func testDeliversSingleRequest() {
        let scheduler = SuggestionScheduler()
        let log = DeliveryLog()
        let done = expectation(description: "delivered")

        scheduler.schedule(
            compute: { [Suggestion(text: "тэр"), Suggestion(text: "тус")] },
            deliver: { list in
                log.append(list)
                done.fulfill()
            }
        )

        wait(for: [done], timeout: 5)
        XCTAssertEqual(log.all, [["тэр", "тус"]])
    }
}
