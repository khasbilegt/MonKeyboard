import SwiftUI
import MonKeyboardKit

@main
struct MonKeyboardApp: App {
    /// Before any `@AppStorage` in the tuning screen reads through, so the
    /// sliders show the shipping defaults rather than superseded tuning.
    init() {
        SwipeTrailStyle.adoptCurrentDefaults(in: AppGroup.sharedDefaults)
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
