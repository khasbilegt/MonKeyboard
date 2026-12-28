import CoreGraphics
import Foundation
import Testing
@testable import MonKeyboardKit

/// Backing up everything the user made, and merging it back.
@Suite struct UserBackupTests {

    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("backup-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private struct Phone {
        var store: UserStore
        var recordings: SwipeRecordingStore
        var settings: UserDefaults
        var app: UserDefaults

        func capture(at time: TimeInterval = 1_800_000_000) -> UserBackup {
            .capture(store: store, settings: settings, recordings: recordings,
                     appSettings: app, appSettingsKeys: ["prompts"], now: Date(timeIntervalSince1970: time))
        }

        func restore(_ backup: UserBackup) throws {
            try backup.restore(to: store, settings: settings, recordings: recordings,
                               appSettings: app, appSettingsKeys: ["prompts"])
        }
    }

    private func phone() throws -> Phone {
        let root = folder()
        return Phone(store: try #require(UserStore(directory: root)),
                     recordings: SwipeRecordingStore(directory: root.appendingPathComponent("rec")),
                     settings: UserDefaults(suiteName: "backup.\(UUID().uuidString)")!,
                     app: UserDefaults(suiteName: "backup.\(UUID().uuidString)")!)
    }

    private func used() throws -> Phone {
        let phone = try phone()
        phone.store.addWord("төгсбилэг")
        phone.store.excludeWord("байгаөн")
        phone.store.setShortcut(trigger: "бб", expansion: "Баярлалаа")
        phone.store.recordUsage([("сайн", nil), ("уу", "сайн"), ("уу", "сайн")])
        phone.store.record(.saved(.init(word: "төгс", path: [Float](repeating: 0.5, count: SwipeMemory.pointCount * 2),
                                        count: 2)))
        let session = SwipeSession(prompt: "сайн уу")
        phone.recordings.save(session)
        phone.recordings.append(SwipeSample(
            sessionID: session.id, label: "сайн", source: .prompt, committed: "сайн",
            stroke: GestureStroke(points: [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)], timestamps: [0, 0.1],
                                  keyCenters: ["а": CGPoint(x: 1, y: 2)], keyWidth: 30, keyHeight: 40),
            candidates: [], layoutWidth: 393, build: "1"))
        phone.settings.set(false, forKey: InputSettings.Keys.autocorrect)
        phone.settings.set(["🙏": 1.5], forKey: EmojiRecents.defaultsKey)
        phone.app.set(["нэг", "хоёр"], forKey: "prompts")
        return phone
    }

    @Test func aFreshInstallGetsEverythingBack() throws {
        let old = try used()
        let backup = old.capture()
        #expect(backup.sessionCount == 1)
        let new = try phone()
        try new.restore(UserBackup(fileData: backup.fileData()))

        #expect(new.capture() == backup)
        #expect(new.store.words() == ["төгсбилэг"])
        #expect(new.store.excludedWords() == ["байгаөн"])
        #expect(new.store.shortcutMap() == ["бб": "Баярлалаа"])
        #expect(new.store.swipeLessons().map(\.word) == ["төгс"])
        #expect(new.store.learnedBigrams(limit: 5).first?.count == 2)
        #expect(new.recordings.sessions().count == 1)
        #expect(!InputSettings.load(from: new.settings).autocorrect)
        #expect(EmojiRecents(defaults: new.settings).ranked == ["🙏"])
        #expect(new.app.stringArray(forKey: "prompts") == ["нэг", "хоёр"])
    }

    @Test func restoringTwiceChangesNothing() throws {
        let phone = try used()
        let backup = phone.capture()
        try phone.restore(backup)
        try phone.restore(backup)
        #expect(phone.capture() == backup)
    }

    @Test func restoringKeepsWhatIsOnThePhone() throws {
        let backup = try used().capture()
        let phone = try phone()
        phone.store.addWord("шинэ")
        phone.store.recordUsage([("өглөө", nil)])
        try phone.restore(backup)
        #expect(Set(phone.store.words()) == ["шинэ", "төгсбилэг"])
        #expect(Set(phone.store.learnedWords(limit: 9).map(\.word)) == ["өглөө", "сайн", "уу"])
    }

    /// Removed on the phone after the backup was made: stays removed, with
    /// what was learned about it.
    @Test func theLaterOfAddingAndRemovingWins() throws {
        var backup = UserBackup(createdAt: Date())
        backup.words = [.init(word: "хуучин", date: Date(timeIntervalSinceNow: -100)),
                        .init(word: "буцсан", date: Date(timeIntervalSinceNow: 100))]
        backup.learnedWords = [.init(word: "хуучин", count: 9, lastUsed: Date())]
        let phone = try phone()
        phone.store.excludeWord("хуучин")
        phone.store.excludeWord("буцсан")
        try phone.restore(backup)
        #expect(phone.store.words() == ["буцсан"])
        #expect(phone.store.excludedWords() == ["хуучин"])
        #expect(phone.store.learnedWordCount() == 0)
    }

    @Test func aNewerShortcutIsKept() throws {
        var backup = UserBackup(createdAt: Date())
        backup.shortcuts = [.init(trigger: "бб", expansion: "хуучин", date: Date(timeIntervalSinceNow: -100))]
        let phone = try phone()
        phone.store.setShortcut(trigger: "бб", expansion: "шинэ")
        try phone.restore(backup)
        #expect(phone.store.shortcutMap() == ["бб": "шинэ"])
    }

    @Test func installStateAndUnknownKeysAreNotRestored() throws {
        let old = try used()
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: old.settings)
        var backup = old.capture()
        #expect(backup.settings[KeyboardStatus.lastSeenKey] == nil)
        backup.settings[KeyboardStatus.lastSeenKey] = backup.settings[InputSettings.Keys.autocorrect]
        backup.recordings["../evil.json"] = Data("{}".utf8)
        let new = try phone()
        try new.restore(backup)
        #expect(new.settings.object(forKey: KeyboardStatus.lastSeenKey) == nil)
        #expect(new.recordings.sessions().count == 1)
    }

    @Test func otherFilesAreRefused() throws {
        for data in try [Data("сайн уу".utf8), Data(), used().capture().fileData().dropLast(40)] {
            do {
                _ = try UserBackup(fileData: data)
                Issue.record("read \(data.count) bytes that are not a backup")
            } catch UserBackup.ReadError.notABackup(let bytes, _) {
                #expect(bytes == data.count)
            }
        }
        var later = try used().capture()
        later.version = UserBackup.currentVersion + 1
        #expect(throws: UserBackup.ReadError.newerVersion) { try UserBackup(fileData: later.fileData()) }
    }

    // MARK: The folder

    /// Reinstalling wipes the user's words, so the backup is all there is: a
    /// still empty app leaves the old install's backup alone.
    @Test func aReinstalledAppCannotReplaceTheOldBackup() throws {
        let shared = folder()
        let old = BackupFolder(directory: shared, installID: UUID())
        let file = try #require(try old.write(used().capture()))
        let new = BackupFolder(directory: shared, installID: UUID())
        #expect(try new.write(phone().capture()) == nil)
        for day in 1...6 {
            try new.write(used().capture(at: 1_800_000_000 + Double(day) * 86_400))
        }
        #expect(new.files().contains { $0.id == file.id })
        #expect(new.files().filter { $0.installID == new.installID }.count == BackupFolder.keptDays)
        #expect(try BackupFolder.read(file.url).words.map(\.word) == ["төгсбилэг"])
    }

    @Test func oneBackupADayIsKept() throws {
        let mine = BackupFolder(directory: folder(), installID: UUID())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).timeIntervalSince1970
        for hour in [1, 5, 9, 30] {
            try mine.write(used().capture(at: midnight + Double(hour) * 3600), calendar: calendar)
        }
        #expect(mine.files().map { $0.date.timeIntervalSince1970 - midnight } == [30 * 3600, 9 * 3600])
    }

    @Test func contentsAreComparedWithoutTheDate() throws {
        let phone = try used()
        let backup = phone.capture()
        #expect(phone.capture(at: 1_900_000_000).hasSameContents(as: backup))
        phone.store.addWord("шинэ")
        #expect(!phone.capture().hasSameContents(as: backup))
    }
}
