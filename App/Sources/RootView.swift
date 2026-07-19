import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()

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
                    Text("Гараа апп дотор шууд туршиж үзнэ.")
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
