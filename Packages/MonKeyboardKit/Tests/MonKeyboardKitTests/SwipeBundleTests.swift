import CoreGraphics
import Foundation
import Testing
@testable import MonKeyboardKit

/// Sharing recordings as one zip, and merging overlapping exports.
@Suite struct SwipeBundleTests {

    private func makeStore() -> SwipeRecordingStore {
        SwipeRecordingStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("swipe-bundle-test-\(UUID().uuidString)"))
    }

    private func sample(_ label: String, in session: UUID?, at time: TimeInterval = 0) -> SwipeSample {
        SwipeSample(sessionID: session, recordedAt: Date(timeIntervalSince1970: 1_800_000_000 + time),
                    label: label, source: session == nil ? .picked : .prompt, committed: label,
                    stroke: GestureStroke(points: [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)], timestamps: [0, 0.1],
                                          keyCenters: ["а": CGPoint(x: 1, y: 2)], keyWidth: 30, keyHeight: 40),
                    candidates: [], layoutWidth: 393, build: "1")
    }

    private func names(_ store: SwipeRecordingStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? []).sorted()
    }

    @Test func aBundleIsOneZip() throws {
        let store = makeStore()
        let session = SwipeSession(prompt: "сайн уу")
        store.save(session)
        store.append(sample("сайн", in: session.id))
        store.append(sample("ус", in: nil))

        let zip = try store.makeBundle(now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(zip.pathExtension == "zip")
        #expect(zip.lastPathComponent.hasPrefix("MonKeyboard-swipes-2027-01-1"))
        #expect(try Data(contentsOf: zip).starts(with: [0x50, 0x4B, 0x03, 0x04]), "a real zip")
        let left = try FileManager.default.contentsOfDirectory(atPath: zip.deletingLastPathComponent().path)
        #expect(left == [zip.lastPathComponent], "no loose copies left behind")
    }

    @Test func oneSessionTravelsWithItsPrompt() {
        let store = makeStore()
        let session = SwipeSession(prompt: "сайн уу"), other = SwipeSession(prompt: "ус")
        for each in [session, other] {
            store.save(each)
            store.append(sample("сайн", in: each.id))
        }
        store.append(sample("ус", in: nil))
        let id = session.id.uuidString
        #expect(store.files(for: .session(session.id)).map(\.lastPathComponent) == ["\(id).json", "\(id).jsonl"])
        #expect(store.files(for: .corrections).map(\.lastPathComponent) == ["corrections.jsonl"])
        #expect(store.files(for: .everything).count == 5)
    }

    /// Swipes recorded under a session the app has since deleted are not on
    /// any screen, so sharing must not send them.
    @Test func samplesWithoutASessionAreNotShared() throws {
        let store = makeStore()
        let session = SwipeSession(prompt: "сайн")
        store.save(session)
        store.append(sample("сайн", in: session.id))
        try FileManager.default.removeItem(at: store.sessionURL(for: session.id))
        #expect(store.exportURLs().isEmpty)
        #expect(throws: (any Error).self) { try store.makeBundle() }
    }

    /// The second export repeats the first and adds to it.
    @Test func overlappingExportsMergeWithoutDuplicates() throws {
        let phone = makeStore(), corpus = makeStore()
        let first = SwipeSession(prompt: "сайн уу")
        phone.save(first)
        phone.append(sample("сайн", in: first.id, at: 1))
        phone.append(sample("ус", in: nil, at: 2))
        #expect(try corpus.merge(contentsOf: phone.directory)
                == .init(newFiles: 3, newSamples: 2))

        let second = SwipeSession(prompt: "ус")
        phone.save(second)
        phone.append(sample("ус", in: second.id, at: 3))
        phone.append(sample("цай", in: nil, at: 4))
        #expect(try corpus.merge(contentsOf: phone.directory)
                == .init(newFiles: 2, updatedFiles: 1, newSamples: 2, duplicateSamples: 2))
        #expect(names(corpus) == names(phone))
        #expect(corpus.samples(in: nil).map(\.label) == ["ус", "цай"])

        #expect(try corpus.merge(contentsOf: phone.directory)
                == .init(duplicateSamples: 4), "again changes nothing")
    }

    /// corrections.jsonl has one name everywhere: a phone that cleared it, or
    /// another person's phone, must not replace what is already collected.
    @Test func correctionsFromElsewhereAreAdded() throws {
        let one = makeStore(), other = makeStore(), corpus = makeStore()
        one.append(sample("цай", in: nil, at: 9))
        other.append(sample("ус", in: nil, at: 5))
        try corpus.merge(contentsOf: one.directory)
        try corpus.merge(contentsOf: other.directory)
        #expect(corpus.samples(in: nil).map(\.label) == ["ус", "цай"], "in recording order")
    }

    /// An export taken mid-session, merged late, must not undo the full one.
    @Test func anEarlierCopyOfASessionLosesNothing() throws {
        let early = makeStore(), late = makeStore(), corpus = makeStore()
        var session = SwipeSession(prompt: "сайн уу")
        let first = sample("сайн", in: session.id, at: 1)
        early.save(session)
        early.append(first)
        session.endedAt = session.startedAt.addingTimeInterval(60)
        late.save(session)
        late.append(first)
        late.append(sample("уу", in: session.id, at: 2))
        for order in [[early, late, early], [late, early, late]] {
            for store in order { try corpus.merge(contentsOf: store.directory) }
            #expect(corpus.session(session.id)?.endedAt != nil)
            #expect(corpus.samples(in: session.id).map(\.label) == ["сайн", "уу"])
            corpus.delete(sessionID: session.id)
        }
    }

    /// A line only a newer build can read is not this build's to throw away.
    @Test func linesItCannotReadAreKept() throws {
        let corpus = makeStore(), other = makeStore()
        for time in [1.0, 5] { corpus.append(sample("ус", in: nil, at: time)) }
        let url = corpus.samplesURL(for: nil)
        var lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        let strange = lines[0].replacingOccurrences(of: "\"picked\"", with: "\"future\"")
        lines.insert(strange, at: 1)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)

        other.append(sample("цай", in: nil, at: 3))
        try corpus.merge(contentsOf: other.directory)
        let merged = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(merged.count == 4)
        #expect(merged[1] == strange, "still behind the line it followed")
        #expect(corpus.samples(in: nil).map(\.label) == ["ус", "цай", "ус"])
        #expect(try makeStore().merge(contentsOf: corpus.directory).unreadableSamples == 1, "and said so")
    }

    @Test func strangeFilesAreLeftAlone() throws {
        let folder = makeStore(), corpus = makeStore()
        try Data("{}".utf8).write(to: folder.directory.appendingPathComponent("package.json"))
        try Data("x".utf8).write(to: folder.directory.appendingPathComponent("notes.jsonl"))
        #expect(try corpus.merge(contentsOf: folder.directory).skipped == ["notes.jsonl", "package.json"])
        #expect(names(corpus).isEmpty)
    }
}
