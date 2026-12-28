import SwiftUI
import MonKeyboardKit

@main
struct MonKeyboardApp: App {
    /// Before any `@AppStorage` in the tuning screen reads through, so the
    /// sliders show the shipping defaults rather than superseded tuning.
    init() {
        SwipeTrailStyle.adoptCurrentDefaults(in: AppGroup.sharedDefaults)
        // Test versions up to 0.1.2 logged the keyboard's memory use here.
        if let container = AppGroup.containerURL {
            try? FileManager.default.removeItem(at: container.appendingPathComponent("Library/memlog.tsv"))
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .backgroundTask(.appRefresh(BackupModel.backgroundTask)) {
            await BackupModel.shared.backUpIfNeeded(leaving: true)
            await BackupModel.shared.scheduleBackgroundBackup()
        }
    }
}
