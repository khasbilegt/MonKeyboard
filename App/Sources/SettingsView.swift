import SwiftUI
import MonKeyboardKit

/// Keyboard behavior toggles, stored in the App Group so the extension reads
/// them on every appearance.
struct SettingsView: View {
    @AppStorage(InputSettings.Keys.autocorrect, store: AppGroup.sharedDefaults)
    private var autocorrect = true
    @AppStorage(InputSettings.Keys.autoCapitalize, store: AppGroup.sharedDefaults)
    private var autoCapitalize = true
    @AppStorage(InputSettings.Keys.doubleSpacePeriod, store: AppGroup.sharedDefaults)
    private var doubleSpacePeriod = true
    @AppStorage(InputSettings.Keys.keySounds, store: AppGroup.sharedDefaults)
    private var keySounds = true
    @AppStorage(InputSettings.Keys.keyHaptics, store: AppGroup.sharedDefaults)
    private var keyHaptics = true
    @AppStorage(InputSettings.Keys.swipeTyping, store: AppGroup.sharedDefaults)
    private var swipeTyping = false
    @AppStorage(InputSettings.Keys.swipeRecordCorrections, store: AppGroup.sharedDefaults)
    private var swipeRecordCorrections = false
    @State private var showingIntroduction = false

    var body: some View {
        List {
            Section("Бичвэр") {
                Toggle(isOn: $autocorrect) {
                    Label("Автозасвар", systemImage: "wand.and.sparkles")
                }
                Toggle(isOn: $autoCapitalize) {
                    Label("Автоматаар томоор эхлэх", systemImage: "textformat")
                }
                Toggle(isOn: $doubleSpacePeriod) {
                    Label("Давхар зай → цэг", systemImage: "space")
                }
            }

            Section {
                Toggle(isOn: $swipeTyping) {
                    Label("Чирж бичих", systemImage: "hand.draw")
                }
                if swipeTyping {
                    NavigationLink {
                        SwipeTrailSettingsView()
                    } label: {
                        Label("Чирэлтийн зураас", systemImage: "scribble.variable")
                    }
                    NavigationLink {
                        SwipePlaygroundView()
                    } label: {
                        Label("Чирэлтийн тохируулга", systemImage: "record.circle")
                    }
                    Toggle(isOn: $swipeRecordCorrections) {
                        Label("Засварыг бичиж авах", systemImage: "arrow.uturn.backward.circle")
                    }
                }
            } header: {
                Text("Чирж бичих")
            } footer: {
                if swipeTyping {
                    Text("Тохируулга: өгсөн догол мөрийг чирж бичээд гарын таамгийг "
                         + "шалгана. Засвар бичиж авах: чирсэн үгээ засах бүрд "
                         + "(санал сонгох, эсвэл устгаад дахин бичих) тэр чирэлт "
                         + "болон зөв үг хадгалагдана. Бүгд зөвхөн энэ утсан дээр "
                         + "үлдэнэ, хаашаа ч илгээгдэхгүй.")
                } else {
                    Text("Товчлуурууд дээр хуруугаа чирээд үг бичнэ. Шинэ тул "
                         + "анхдагчаар унтраалттай — асаавал товчлуур хооронд "
                         + "чирэх нь үг болж хувирна.")
                }
            }

            Section {
                Toggle(isOn: $keySounds) {
                    Label("Товчлуурын дуу", systemImage: "speaker.wave.2")
                }
                Toggle(isOn: $keyHaptics) {
                    Label("Чичиргээ", systemImage: "iphone.radiowaves.left.and.right")
                }
            } header: {
                Text("Дуу ба чичиргээ")
            } footer: {
                Text("Чичиргээ ажиллахад Full Access шаардлагатай.")
            }

            Section {
                Button {
                    showingIntroduction = true
                } label: {
                    Label {
                        Text("Танилцуулга")
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                    }
                }
                // Text like the rows around it, not like a button.
                .tint(.primary)
                NavigationLink {
                    TipJarView()
                } label: {
                    Label("Талархал илгээх", systemImage: "heart")
                }
                NavigationLink {
                    AboutView()
                } label: {
                    Label("Тухай ба нууцлал", systemImage: "info.circle")
                }
                NavigationLink {
                    DeveloperView()
                } label: {
                    Label("Хөгжүүлэгч", systemImage: "hammer")
                }
            } header: {
                Text("MonKeyboard")
            } footer: {
                Text("MonKeyboard \(RootView.version) (\(RootView.build))")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
        .scrollIndicators(.hidden)
        .navigationTitle("Тохиргоо")
        // The first-launch welcome screen, on demand.
        .sheet(isPresented: $showingIntroduction) {
            WelcomeView(buttonTitle: "Хаах") { showingIntroduction = false }
        }
    }
}

/// Keyboard Lab and touch diagnostics: tools for testing the keyboard, kept
/// out of the way of everyday settings.
struct DeveloperView: View {
    @AppStorage(InputSettings.Keys.debugOverlay, store: AppGroup.sharedDefaults)
    private var debugOverlay = false

    var body: some View {
        List {
            Section {
                NavigationLink {
                    KeyboardLabView()
                } label: {
                    Label("Keyboard Lab", systemImage: "keyboard.badge.eye")
                }
            } footer: {
                Text("Гараа апп дотор шууд туршиж үзнэ.")
            }
            Section {
                Toggle(isOn: $debugOverlay) {
                    Label("Мэдрэгчийн оношилгоо", systemImage: "hand.tap")
                }
            } footer: {
                Text("Гар дээр товчлуурын мэдрэгчийн үйл явдлыг шууд харуулна. Түр зуурын хөгжүүлэлтийн хэрэгсэл.")
            }
        }
        .navigationTitle("Хөгжүүлэгч")
    }
}

#Preview {
    NavigationStack { SettingsView() }
}
