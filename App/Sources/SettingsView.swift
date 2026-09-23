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

    var body: some View {
        List {
            Section("Бичвэр") {
                Toggle(isOn: $autocorrect) {
                    SettingLabel("Автозасвар", symbol: "wand.and.sparkles", color: .orange)
                }
                Toggle(isOn: $autoCapitalize) {
                    SettingLabel("Автоматаар томоор эхлэх", symbol: "textformat", color: .indigo)
                }
                Toggle(isOn: $doubleSpacePeriod) {
                    SettingLabel("Давхар зай → цэг", symbol: "space", color: .gray)
                }
            }

            Section {
                Toggle(isOn: $swipeTyping) {
                    SettingLabel("Чирж бичих", symbol: "hand.draw", color: .blue)
                }
                if swipeTyping {
                    NavigationLink {
                        SwipeTrailSettingsView()
                    } label: {
                        SettingLabel("Чирэлтийн зураас", symbol: "scribble.variable", color: .cyan)
                    }
                }
            } header: {
                Text("Чирж бичих")
            } footer: {
                Text("Товчлуурууд дээр хуруугаа чирээд үг бичнэ. Шинэ тул "
                     + "анхдагчаар унтраалттай — асаавал товчлуур хооронд "
                     + "чирэх нь үг болж хувирна.")
            }

            Section {
                Toggle(isOn: $keySounds) {
                    SettingLabel("Товчлуурын дуу", symbol: "speaker.wave.2", color: .pink)
                }
                Toggle(isOn: $keyHaptics) {
                    SettingLabel("Чичиргээ", symbol: "iphone.radiowaves.left.and.right", color: .purple)
                }
            } header: {
                Text("Дуу ба чичиргээ")
            } footer: {
                Text("Чичиргээ ажиллахад Full Access шаардлагатай.")
            }

            Section {
                NavigationLink {
                    TipJarView()
                } label: {
                    SettingLabel("Талархал илгээх", symbol: "heart.fill", color: .pink)
                }
                NavigationLink {
                    AboutView()
                } label: {
                    SettingLabel("Тухай ба нууцлал", symbol: "info.circle", color: .gray)
                }
                NavigationLink {
                    DeveloperView()
                } label: {
                    SettingLabel("Хөгжүүлэгч", symbol: "hammer", color: Color(.systemGray2))
                }
            } header: {
                Text("MonKeyboard")
            } footer: {
                Text("MonKeyboard \(RootView.version) (\(RootView.build))")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
        .navigationTitle("Тохиргоо")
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
                    SettingLabel("Keyboard Lab", symbol: "keyboard.badge.eye", color: .blue)
                }
            } footer: {
                Text("Гараа апп дотор шууд туршиж үзнэ.")
            }
            Section {
                Toggle(isOn: $debugOverlay) {
                    SettingLabel("Мэдрэгчийн оношилгоо", symbol: "hand.tap", color: .gray)
                }
            } footer: {
                Text("Гар дээр товчлуурын мэдрэгчийн үйл явдлыг шууд харуулна. Түр зуурын хөгжүүлэлтийн хэрэгсэл.")
            }
        }
        .navigationTitle("Хөгжүүлэгч")
    }
}

/// A settings row label in the iOS Settings style: a white SF Symbol on a
/// coloured rounded square, then the title.
struct SettingLabel: View {
    var title: String
    var symbol: String
    var color: Color

    init(_ title: String, symbol: String, color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: .rect(cornerRadius: 8))
        }
    }
}

#Preview {
    NavigationStack { SettingsView() }
}
