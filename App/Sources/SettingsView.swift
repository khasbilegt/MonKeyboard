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
    @AppStorage(InputSettings.Keys.debugOverlay, store: AppGroup.sharedDefaults)
    private var debugOverlay = false
    @AppStorage(InputSettings.Keys.swipeTyping, store: AppGroup.sharedDefaults)
    private var swipeTyping = false

    var body: some View {
        List {
            Section("Бичвэр") {
                Toggle("Автозасвар", isOn: $autocorrect)
                Toggle("Автоматаар томоор эхлэх", isOn: $autoCapitalize)
                Toggle("Давхар зай → цэг", isOn: $doubleSpacePeriod)
            }
            Section {
                Toggle("Товчлуурын дуу", isOn: $keySounds)
                Toggle("Чичиргээ", isOn: $keyHaptics)
            } header: {
                Text("Дуу ба чичиргээ")
            } footer: {
                Text("Чичиргээ ажиллахад Full Access шаардлагатай.")
            }
            Section {
                Toggle("Чирж бичих", isOn: $swipeTyping)
                if swipeTyping {
                    NavigationLink {
                        SwipeTrailSettingsView()
                    } label: {
                        Label("Чирэлтийн зураас", systemImage: "scribble.variable")
                    }
                }
            } header: {
                Text("Туршилт")
            } footer: {
                Text("Товчлуурууд дээр хуруугаа чирээд үг бичнэ. Шинэ тул "
                     + "анхдагчаар унтраалттай — асаавал товчлуур хооронд "
                     + "чирэх нь үг болж хувирна.")
            }
            Section {
                Toggle("Мэдрэгчийн оношилгоо", isOn: $debugOverlay)
            } header: {
                Text("Оношилгоо")
            } footer: {
                Text("Гар дээр товчлуурын мэдрэгчийн үйл явдлыг шууд харуулна. Түр зуурын хөгжүүлэлтийн хэрэгсэл.")
            }
        }
        .navigationTitle("Тохиргоо")
    }
}
