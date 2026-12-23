import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    /// UI tests launch straight into the tabs.
    @AppStorage("welcome.seen") private var welcomeSeen =
        ProcessInfo.processInfo.arguments.contains("-uiTesting")

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"

    var body: some View {
        TabView(selection: $model.selectedTab) {
            Tab("Нүүр", systemImage: "house", value: AppTab.home) {
                NavigationStack { HomeView() }
            }
            Tab("Толь бичиг", systemImage: "character.book.closed", value: AppTab.dictionary) {
                NavigationStack { DictionaryView() }
            }
            Tab("Тохиргоо", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .modifier(BackupDialogs(backups: .shared))
        .environmentObject(model)
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                // Coming back from Settings is when the keyboard has just been enabled.
                model.refreshKeyboardStatus()
                BackupModel.shared.openDelivered()
                Task { await BackupModel.shared.backUpIfNeeded() }
            case .background:
                BackupModel.shared.scheduleBackgroundBackup()
                finishBackup()
            default: break
            }
        }
        .fullScreenCover(isPresented: .init(get: { !welcomeSeen }, set: { welcomeSeen = !$0 })) {
            WelcomeView { welcomeSeen = true }
        }
    }
}

/// Back up on the way out, with the few seconds iOS grants for finishing.
@MainActor private func finishBackup() {
    var task = UIBackgroundTaskIdentifier.invalid
    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
    task = UIApplication.shared.beginBackgroundTask(withName: "backup") { MainActor.assumeIsolated { end() } }
    Task {
        await BackupModel.shared.backUpIfNeeded(leaving: true)
        end()
    }
}

#Preview {
    RootView()
}
