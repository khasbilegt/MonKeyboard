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
            Tab("Гар", systemImage: "keyboard", value: AppTab.home) {
                NavigationStack { HomeView() }
            }
            Tab("Толь бичиг", systemImage: "character.book.closed", value: AppTab.dictionary) {
                NavigationStack { DictionaryView() }
            }
            Tab("Тохиргоо", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .environmentObject(model)
        // Coming back from Settings is when the keyboard has just been enabled.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshKeyboardStatus() }
        }
        .fullScreenCover(isPresented: .init(get: { !welcomeSeen }, set: { welcomeSeen = !$0 })) {
            WelcomeView { welcomeSeen = true }
        }
    }
}

#Preview {
    RootView()
}
