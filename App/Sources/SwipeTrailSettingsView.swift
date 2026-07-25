import SwiftUI
import MonKeyboardKit

/// Live tuning for the swipe trail. Temporary: once a combination feels right,
/// the numbers become the defaults in `SwipeTrailStyle` and this screen goes.
///
/// The keyboard re-reads these from shared defaults each time it appears, so
/// switching to another app and back applies a change.
struct SwipeTrailSettingsView: View {
    @AppStorage(SwipeTrailStyle.Keys.headWidth, store: AppGroup.sharedDefaults)
    private var headWidth = Double(SwipeTrailStyle().headWidth)
    @AppStorage(SwipeTrailStyle.Keys.tailWidth, store: AppGroup.sharedDefaults)
    private var tailWidth = Double(SwipeTrailStyle().tailWidth)
    @AppStorage(SwipeTrailStyle.Keys.headAlpha, store: AppGroup.sharedDefaults)
    private var headAlpha = Double(SwipeTrailStyle().headAlpha)
    @AppStorage(SwipeTrailStyle.Keys.tailAlpha, store: AppGroup.sharedDefaults)
    private var tailAlpha = Double(SwipeTrailStyle().tailAlpha)
    @AppStorage(SwipeTrailStyle.Keys.lifetime, store: AppGroup.sharedDefaults)
    private var lifetime = SwipeTrailStyle().lifetime
    @AppStorage(SwipeTrailStyle.Keys.fadeDuration, store: AppGroup.sharedDefaults)
    private var fadeDuration = SwipeTrailStyle().fadeDuration
    @AppStorage(SwipeTrailStyle.Keys.retractionCurve, store: AppGroup.sharedDefaults)
    private var retractionCurve = Double(SwipeTrailStyle().retractionCurve)

    var body: some View {
        List {
            Section {
                tuner("Хурууны өргөн", value: $headWidth,
                      range: SwipeTrailStyle.Limits.headWidth, unit: "pt")
                tuner("Сүүлний өргөн", value: $tailWidth,
                      range: SwipeTrailStyle.Limits.tailWidth, unit: "pt")
            } header: {
                Text("Өргөн")
            } footer: {
                Text("Хурууны хажуугийн зураас хамгийн зузаан, сүүл руу нарийсна.")
            }

            Section {
                tuner("Хурууны тунгалаг", value: $headAlpha,
                      range: SwipeTrailStyle.Limits.alpha, decimals: 2)
                tuner("Сүүлний тунгалаг", value: $tailAlpha,
                      range: SwipeTrailStyle.Limits.alpha, decimals: 2)
            } header: {
                Text("Тунгалаг")
            } footer: {
                Text("Зураас өргөн байвал тунгалаг нь бага байх хэрэгтэй — "
                     + "үгүй бол доорх үсэг харагдахгүй.")
            }

            Section {
                tuner("Сүүл байх хугацаа", value: $lifetime,
                      range: SwipeTrailStyle.Limits.lifetime, unit: "s", decimals: 2)
                tuner("Хурууг өргөхөд арилах", value: $fadeDuration,
                      range: SwipeTrailStyle.Limits.fadeDuration, unit: "s", decimals: 2)
                tuner("Татрах хурдац", value: $retractionCurve,
                      range: SwipeTrailStyle.Limits.retractionCurve, decimals: 2)
            } header: {
                Text("Хугацаа")
            } footer: {
                Text("Татрах хурдац бага бол сүүл нь хуруу өргөмөгц шууд "
                     + "хөдөлж, дараа нь удаашрана. 1.00 бол жигд хурдтай.")
            }

            Section {
                Button("Анхны тохиргоо") { reset() }
            } footer: {
                Text("Гар дээр шинэ тохиргоо тусахын тулд өөр апп руу гараад "
                     + "буцаж ирнэ.")
            }
        }
        .navigationTitle("Чирэлтийн зураас")
    }

    private func tuner(_ title: String, value: Binding<Double>,
                       range: ClosedRange<Double>, unit: String = "",
                       decimals: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value.wrappedValue, specifier: "%.\(decimals)f")\(unit)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
        }
    }

    private func reset() {
        let defaults = SwipeTrailStyle()
        headWidth = Double(defaults.headWidth)
        tailWidth = Double(defaults.tailWidth)
        headAlpha = Double(defaults.headAlpha)
        tailAlpha = Double(defaults.tailAlpha)
        lifetime = defaults.lifetime
        fadeDuration = defaults.fadeDuration
        retractionCurve = Double(defaults.retractionCurve)
    }
}
