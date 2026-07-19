import SwiftUI

/// M0 shell. M3 replaces the placeholder rows with onboarding, My Words,
/// Shortcuts, Settings, and the tip jar.
struct RootView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        KeyboardLabView()
                    } label: {
                        Label("Keyboard Lab", systemImage: "keyboard.badge.eye")
                    }
                }
                Section {
                    Label("Идэвхжүүлэх заавар", systemImage: "keyboard")
                    Label("Миний үгс", systemImage: "text.book.closed")
                    Label("Товчлолууд", systemImage: "arrow.right.circle")
                    Label("Тохиргоо", systemImage: "gearshape")
                } footer: {
                    Text("MonKeyboard — монгол кирилл гар: автозасвар, санал, толь бичиг.")
                }
            }
            .navigationTitle("MonKeyboard")
        }
    }
}

#Preview {
    RootView()
}
