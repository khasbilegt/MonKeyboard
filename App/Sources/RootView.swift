import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        OnboardingView()
                    } label: {
                        Label("Идэвхжүүлэх заавар", systemImage: "keyboard")
                    }
                }
                Section {
                    NavigationLink {
                        MyWordsView()
                    } label: {
                        Label("Миний үгс", systemImage: "text.book.closed")
                    }
                    NavigationLink {
                        ShortcutsView()
                    } label: {
                        Label("Товчлолууд", systemImage: "arrow.right.circle")
                    }
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Тохиргоо", systemImage: "gearshape")
                    }
                } footer: {
                    Text("MonKeyboard — монгол кирилл гар: автозасвар, санал, толь бичиг.")
                }
                Section {
                    NavigationLink {
                        TipJarView()
                    } label: {
                        Label("Талархал илгээх", systemImage: "heart")
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("Тухай", systemImage: "info.circle")
                    }
                }
                Section {
                    NavigationLink {
                        KeyboardLabView()
                    } label: {
                        Label("Keyboard Lab", systemImage: "keyboard.badge.eye")
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Гараа апп дотор шууд туршиж үзнэ.")
                        Text("v\(Self.version) (\(Self.build))")
                            .frame(maxWidth: .infinity, alignment: .center)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .navigationTitle("MonKeyboard")
        }
        .environmentObject(model)
    }
}

#Preview {
    RootView()
}
