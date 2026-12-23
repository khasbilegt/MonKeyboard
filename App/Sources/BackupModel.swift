import BackgroundTasks
import MonKeyboardKit
import SwiftUI

/// iCloud backups of the user's data (UserBackup), kept in the app's own
/// iCloud container, where they outlive the app.
///
/// The app writes them, not the keyboard: when it opens, when it is left, and
/// in the background when iOS allows it. What was typed since is not in yet.
@MainActor
final class BackupModel: ObservableObject {
    static let shared = BackupModel()

    static let backgroundTask = "com.oneline.mongolian.backup"
    private static let container = "iCloud.com.oneline.mongolian"
    /// App-local settings that belong in a backup.
    nonisolated private static let appSettingsKeys = [SwipePromptStore.key]

    enum Availability { case checking, unavailable, ready }

    struct Pending: Identifiable {
        let id = UUID()
        var backup: UserBackup
        var fromICloud: Bool
    }

    struct Notice: Identifiable {
        let id = UUID()
        var text: String
    }

    @Published private(set) var availability = Availability.checking
    /// Every backup in iCloud, newest first, on this device yet or not.
    @Published private(set) var files: [BackupFolder.File] = []
    @Published private(set) var uploading: Set<String> = []
    /// What is happening now, to show beside a spinner; nil when idle.
    @Published private(set) var activity: String?
    @Published var notice: Notice?
    /// A backup read and waiting for the user to confirm restoring it.
    @Published var pending: Pending?
    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "backup.enabled")
            if isEnabled, !oldValue { backUp(announcing: false) }
        }
    }
    /// The user restored, or said no to, the backup of an earlier install.
    @Published private var restoreAnswered: Bool {
        didSet { defaults.set(restoreAnswered, forKey: "backup.restoreAnswered") }
    }
    @Published var introduced: Bool {
        didSet { defaults.set(introduced, forKey: "backup.introduced") }
    }

    private let defaults = UserDefaults.standard
    private let installID: UUID
    private var folder: BackupFolder?
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var lastCheck = Date.distantPast

    private init() {
        isEnabled = defaults.bool(forKey: "backup.enabled")
        restoreAnswered = defaults.bool(forKey: "backup.restoreAnswered")
        introduced = defaults.bool(forKey: "backup.introduced")
        if let raw = defaults.string(forKey: "backup.installID"), let id = UUID(uuidString: raw) {
            installID = id
        } else {
            installID = UUID()
            defaults.set(installID.uuidString, forKey: "backup.installID")
        }
    }

    func isMine(_ file: BackupFolder.File) -> Bool { file.installID == installID }

    var latestOwn: BackupFolder.File? { files.first(where: isMine) }

    /// The backup to offer on the home screen of a fresh install.
    var offered: BackupFolder.File? {
        restoreAnswered ? nil : files.first { !isMine($0) }
    }

    func declineOffer() { restoreAnswered = true }

    // MARK: Finding iCloud

    /// On every return to the app: iCloud may have been switched on or off.
    func refresh() async {
        // UI tests: a plain folder stands in for iCloud, which the simulator's
        // unsigned builds cannot reach.
        if let name = UserDefaults.standard.string(forKey: "uiTestBackupFolder") {
            folder = BackupFolder(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent(name), installID: installID)
            availability = .ready
            files = folder?.files() ?? []
            return
        }
        guard FileManager.default.ubiquityIdentityToken != nil else { return becomeUnavailable() }
        // Can take seconds the first time, and Apple says never on the main thread.
        let container = Self.container
        let root = await Task.detached {
            FileManager.default.url(forUbiquityContainerIdentifier: container)
        }.value
        guard let root else { return becomeUnavailable() }
        let directory = root.appendingPathComponent("Backups")
        if folder?.directory != directory {
            folder = BackupFolder(directory: directory, installID: installID)
            startQuery()
        }
        availability = .ready
    }

    private func becomeUnavailable() {
        stopQuery()
        folder = nil
        files = []
        availability = .unavailable
    }

    /// Lists what is in iCloud, including what this device has not downloaded,
    /// which right after a reinstall is all of it.
    private func startQuery() {
        stopQuery()
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K LIKE %@", NSMetadataItemFSNameKey,
                                      "*.\(UserBackup.fileExtension)")
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: query, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.readQuery() }
            })
        }
        self.query = query
        query.start()
    }

    private func stopQuery() {
        query?.stop()
        query = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func readQuery() {
        guard let query else { return }
        query.disableUpdates()
        defer { query.enableUpdates() }
        var found: [BackupFolder.File] = []
        var waiting: Set<String> = []
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL,
                  let file = BackupFolder.File(url: url) else { continue }
            found.append(file)
            if item.value(forAttribute: NSMetadataUbiquitousItemIsUploadedKey) as? Bool == false {
                waiting.insert(file.id)
            }
        }
        files = BackupFolder.sorted(found)
        uploading = waiting
    }

    // MARK: Backing up

    /// The automatic backup: only when switched on and something changed. On
    /// opening, not at every glance at the app; on leaving always, or words
    /// added in a short visit would wait for the next one.
    func backUpIfNeeded(leaving: Bool = false) async {
        await refresh()
        guard isEnabled, activity == nil, leaving || Date().timeIntervalSince(lastCheck) > 600 else { return }
        await write(onlyIfChanged: true, announcing: false)
    }

    func backUp(announcing: Bool = true) {
        Task { await write(onlyIfChanged: false, announcing: announcing) }
    }

    private func write(onlyIfChanged: Bool, announcing: Bool) async {
        guard let folder, activity == nil else { return }
        activity = "Нөөцөлж байна…"
        defer { activity = nil }
        let previous = latestOwn
        let device = UIDevice.current.name
        let result = await Task.detached { () -> Result<BackupFolder.File?, Error> in
            Result {
                guard let backup = Self.capture(device: device) else { throw CocoaError(.fileReadUnknown) }
                if onlyIfChanged, let previous, let last = try? BackupFolder.read(previous.url),
                   last.hasSameContents(as: backup) { return previous }
                return try folder.write(backup)
            }
        }.value
        switch result {
        case .success(let file):
            lastCheck = Date()
            if query == nil { files = folder.files() }
            if announcing, file == nil { notice = Notice(text: "Нөөцлөх зүйл алга байна.") }
        case .failure:
            if announcing { notice = Notice(text: "Нөөцөлж чадсангүй. iCloud-ийн зай, холболтоо шалгаад дахин оролдоно уу.") }
        }
    }

    nonisolated private static func capture(device: String) -> UserBackup? {
        guard let store = UserStore.shared() else { return nil }
        return .capture(
            store: store, settings: AppGroup.sharedDefaults, recordings: SwipeRecordingStore.shared(),
            appSettings: .standard, appSettingsKeys: appSettingsKeys, device: device,
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        )
    }

    /// Ask iOS for a turn while the app is closed. It decides when, if at all:
    /// rarely for an app that is seldom opened.
    func scheduleBackgroundBackup() {
        guard isEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 12 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Restoring

    /// Fetch a backup and put it up for confirmation.
    func open(_ file: BackupFolder.File) {
        read("iCloud-аас татаж байна…", fromICloud: true) {
            try await Self.download(file.url)
            return try BackupFolder.read(file.url)
        }
    }

    func open(importing url: URL) {
        read("Файл уншиж байна…", fromICloud: false) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try BackupFolder.read(url)
        }
    }

    /// A backup copied into the app's Documents from a computer (devicectl):
    /// put up for confirmation like any other, and not twice.
    func openDelivered() {
        guard pending == nil, activity == nil,
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil),
              let file = files.first(where: { $0.pathExtension == UserBackup.fileExtension }) else { return }
        read("Файл уншиж байна…", fromICloud: false) {
            defer { try? FileManager.default.removeItem(at: file) }
            return try BackupFolder.read(file)
        }
    }

    private func read(_ activity: String, fromICloud: Bool,
                      _ load: @escaping @Sendable () async throws -> UserBackup) {
        guard self.activity == nil else { return }
        self.activity = activity
        Task {
            defer { self.activity = nil }
            do {
                pending = Pending(backup: try await Task.detached { try await load() }.value,
                                  fromICloud: fromICloud)
            } catch UserBackup.ReadError.newerVersion {
                notice = Notice(text: "Энэ нөөцийг шинэ хувилбар хийсэн байна. Эхлээд MonKeyboard-оо шинэчилнэ үү.")
            } catch UserBackup.ReadError.notABackup(let bytes, let step) {
                let size = bytes.formatted(.byteCount(style: .file))
                notice = Notice(text: "Энэ файл MonKeyboard-ын нөөц биш эсвэл гэмтсэн байна (\(size), \(step.rawValue)).")
            } catch {
                notice = Notice(text: "Нөөцийг уншиж чадсангүй. Интернэт холболтоо шалгаад дахин оролдоно уу.")
            }
        }
    }

    nonisolated private static func download(_ url: URL) async throws {
        guard FileManager.default.isUbiquitousItem(at: url) else { return }
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
        for _ in 0..<240 {
            // A fresh URL each time: resource values are cached on the old one.
            let values = try? URL(fileURLWithPath: url.path)
                .resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
            if values?.ubiquitousItemDownloadingStatus == .current { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw CocoaError(.ubiquitousFileUnavailable)
    }

    func restore(_ pending: Pending, into app: AppModel) {
        guard activity == nil else { return }
        activity = "Сэргээж байна…"
        Task {
            defer { activity = nil }
            let backup = pending.backup
            let done = await Task.detached { () -> Bool in
                guard let store = UserStore.shared() else { return false }
                do {
                    try backup.restore(
                        to: store, settings: AppGroup.sharedDefaults, recordings: SwipeRecordingStore.shared(),
                        appSettings: .standard, appSettingsKeys: Self.appSettingsKeys
                    )
                    return true
                } catch { return false }
            }.value
            app.refresh()
            guard done else {
                notice = Notice(text: "Бүрэн сэргээж чадсангүй. Дахин оролдоно уу: давхардахгүй.")
                return
            }
            notice = Notice(text: "Сэргээлээ.")
            // Whoever had a backup in iCloud wants the next one too.
            if pending.fromICloud {
                restoreAnswered = true
                isEnabled = true
            }
        }
    }

    func delete(_ file: BackupFolder.File) {
        Task {
            let done = await Task.detached { (try? BackupFolder.delete(file)) != nil }.value
            if done { files.removeAll { $0.id == file.id } } else {
                notice = Notice(text: "Устгаж чадсангүй.")
            }
        }
    }

    // MARK: A file of one's own

    func makeFile() async -> BackupDocument? {
        guard activity == nil else { return nil }
        activity = "Файл бэлдэж байна…"
        defer { activity = nil }
        let device = UIDevice.current.name
        let data = await Task.detached { () -> Data? in
            guard let backup = Self.capture(device: device), !backup.isEmpty else { return nil }
            return try? backup.fileData()
        }.value
        if data == nil { notice = Notice(text: "Нөөцлөх зүйл алга байна.") }
        return data.map(BackupDocument.init)
    }
}
