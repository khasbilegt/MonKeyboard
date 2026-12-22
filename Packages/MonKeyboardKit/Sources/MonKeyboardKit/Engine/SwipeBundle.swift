import Foundation

/// Sharing recordings as one file, and putting several such files together.
///
/// Every export holds everything still on the phone, so two exports overlap.
/// What makes them mergeable: a file keeps its name from one export to the
/// next (`<session id>.json`, `<session id>.jsonl`, `corrections.jsonl`), and
/// every sample carries its own id. The name alone is enough for a finished
/// session but not for `corrections.jsonl`, which has the same name in every
/// export (and on every phone) while its contents grow or start over; so files
/// are matched by name and their samples by id.
extension SwipeRecordingStore {

    /// The folder inside the zip.
    public static let bundleFolderName = "MonKeyboard-swipes"

    /// What a bundle holds: everything, one session with its samples, or the
    /// passively collected samples.
    public enum BundleContents: Sendable, Equatable {
        case everything
        case session(UUID)
        case corrections
    }

    public func files(for contents: BundleContents) -> [URL] {
        let wanted: [URL]
        switch contents {
        case .everything: return exportURLs()
        case .session(let id): wanted = [sessionURL(for: id), samplesURL(for: id)]
        case .corrections: wanted = [samplesURL(for: nil)]
        }
        return wanted.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Zip recordings into a temporary file and return its URL. The zip's name
    /// carries the date and time, so one export does not pass for another.
    public func makeBundle(_ contents: BundleContents = .everything, now: Date = Date()) throws -> URL {
        let manager = FileManager.default
        let files = files(for: contents)
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }

        // Earlier exports are of no use once shared, and they are recordings:
        // do not let them pile up in the temporary folder.
        let root = manager.temporaryDirectory.appendingPathComponent("swipe-bundles")
        for old in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            let created = (try? old.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if now.timeIntervalSince(created) > 3600 { try? manager.removeItem(at: old) }
        }

        let work = root.appendingPathComponent(UUID().uuidString)
        let folder = work.appendingPathComponent(Self.bundleFolderName)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        for file in files {
            try manager.copyItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
        }

        // Coordinated reading "for uploading" hands back a folder as a zip:
        // the system's own archiver, with nothing to depend on.
        let zip = work.appendingPathComponent(Self.bundleName(now: now) + ".zip")
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordination) { url in
            do { try manager.moveItem(at: url, to: zip) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        return zip
    }

    static func bundleName(now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "\(bundleFolderName)-\(formatter.string(from: now))"
    }

    // MARK: Merging

    public struct MergeResult: Sendable, Equatable {
        public var newFiles = 0
        /// Files already here that gained samples or a later version.
        public var updatedFiles = 0
        public var newSamples = 0
        public var duplicateSamples = 0
        /// Incoming lines this build cannot read, and so did not bring in:
        /// torn, or written by a newer build.
        public var unreadableSamples = 0
        /// Files left alone: not a recording by name, or not readable as one.
        public var skipped: [String] = []
    }

    /// Bring the recordings in `folder` (an unpacked bundle, or any older
    /// export's loose files) into this store. Nothing already here is lost or
    /// written twice, whatever the order the exports are merged in.
    @discardableResult
    public func merge(contentsOf folder: URL) throws -> MergeResult {
        let manager = FileManager.default
        var result = MergeResult()
        let files = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files where ["json", "jsonl"].contains(file.pathExtension) {
            let name = file.lastPathComponent
            let target = directory.appendingPathComponent(name)
            let stem = file.deletingPathExtension().lastPathComponent
            let known = manager.fileExists(atPath: target.path)

            if file.pathExtension == "json" {
                guard let incoming = Self.loadSession(from: file), incoming.id.uuidString == stem else {
                    result.skipped.append(name)
                    continue
                }
                // The same session exported twice differs only in having
                // ended: a copy taken mid-session must not undo that.
                if known, let mine = Self.loadSession(from: target),
                   mine == incoming || incoming.endedAt == nil
                    || (mine.endedAt ?? .distantPast) >= (incoming.endedAt ?? .distantPast) { continue }
                try Data(contentsOf: file).write(to: target, options: .atomic)
                if known { result.updatedFiles += 1 } else { result.newFiles += 1 }
                continue
            }

            guard name == Self.correctionsFileName || UUID(uuidString: stem) != nil else {
                result.skipped.append(name)
                continue
            }
            let mine = known ? Self.loadLines(from: target) : []
            var seen = Set(mine.compactMap(\.sample?.id))
            var added: [(sample: SwipeSample?, line: Data)] = []
            for entry in Self.loadLines(from: file) {
                guard let sample = entry.sample else {
                    result.unreadableSamples += 1
                    continue
                }
                if seen.insert(sample.id).inserted {
                    added.append(entry)
                } else {
                    result.duplicateSamples += 1
                }
            }
            guard !added.isEmpty else { continue }
            // Lines are kept byte for byte, so a field a newer build added
            // survives. Recording order matters to the replay (context and the
            // learned offset run through a file in sequence); a line already
            // here that cannot be read stays behind the one it followed.
            var time = Date.distantPast
            let all = (mine + added).enumerated().map { offset, entry in
                time = entry.sample?.recordedAt ?? time
                return (time: time, offset: offset, line: entry.line)
            }.sorted { ($0.time, $0.offset) < ($1.time, $1.offset) }
            var data = Data()
            for entry in all {
                data.append(entry.line)
                data.append(0x0A)
            }
            try data.write(to: target, options: .atomic)
            result.newSamples += added.count
            if known { result.updatedFiles += 1 } else { result.newFiles += 1 }
        }
        return result
    }
}
