import Foundation

/// The folder backups are kept in (iCloud's in the app, a plain one in tests).
///
/// Each install writes files of its own, named after it. That is the safety
/// rule: a reinstalled app starts empty under a new identity, so whatever it
/// writes can never replace the backup it should be restoring from. An install
/// prunes only its own files; anyone else's go only when the user deletes them.
public struct BackupFolder: Sendable {

    public struct File: Identifiable, Hashable, Sendable {
        public var url: URL
        public var installID: UUID
        public var date: Date
        public var id: String { url.lastPathComponent }

        /// Nil unless the name is one `BackupFolder` gives.
        public init?(url: URL) {
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_")
            guard url.pathExtension == UserBackup.fileExtension, parts.count == 2,
                  let id = UUID(uuidString: String(parts[0])), let seconds = Int(parts[1]) else { return nil }
            self.url = url
            installID = id
            date = Date(timeIntervalSince1970: TimeInterval(seconds))
        }
    }

    /// Days of its own backups an install keeps, one per day: enough to go
    /// back past a mistake noticed the next morning.
    static let keptDays = 3

    public let directory: URL
    public let installID: UUID

    public init(directory: URL, installID: UUID) {
        self.directory = directory
        self.installID = installID
    }

    /// Backups in the folder itself, newest first. In iCloud this misses the
    /// ones not on this device yet; the app asks a metadata query for those.
    public func files() -> [File] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return Self.sorted(urls.compactMap(File.init(url:)))
    }

    public static func sorted(_ files: [File]) -> [File] {
        files.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    /// Write a backup, then drop this install's older ones. Refuses an empty
    /// one (returns nil).
    @discardableResult
    public func write(_ backup: UserBackup, calendar: Calendar = .current) throws -> File? {
        guard !backup.isEmpty else { return nil }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(installID.uuidString)_\(Int(backup.createdAt.timeIntervalSince1970))"
        let url = directory.appendingPathComponent(name).appendingPathExtension(UserBackup.fileExtension)
        let data = try backup.fileData()
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }

        var days = Set<Date>()
        for file in files() where file.installID == installID {
            let isFirstOfDay = days.insert(calendar.startOfDay(for: file.date)).inserted
            if !isFirstOfDay || days.count > Self.keptDays { try? Self.delete(file) }
        }
        return File(url: url)
    }

    public static func read(_ url: URL) throws -> UserBackup {
        var coordination: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordination) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordination { throw coordination }
        return try UserBackup(fileData: result.get())
    }

    public static func delete(_ file: File) throws {
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: file.url, options: .forDeleting, error: &coordination) { url in
            do { try FileManager.default.removeItem(at: url) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
    }
}
