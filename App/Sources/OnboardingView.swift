import SwiftUI

/// Setup walkthrough: enable the keyboard, grant Full Access, explain why.
struct OnboardingView: View {
    var body: some View {
        List {
            Section("Гар идэвхжүүлэх") {
                step(1, "Тохиргоо (Settings) апп нээнэ")
                step(2, "General → Keyboard → Keyboards руу орно")
                step(3, "Add New Keyboard… дээр дарна")
                step(4, "MonKeyboard-г сонгоно")
            }

            Section {
                step(5, "MonKeyboard → Allow Full Access асаана")
            } header: {
                Text("Бүрэн эрх (заавал биш)")
            } footer: {
                Text("""
                Бүрэн эрх нь зөвхөн таны нэмсэн үгс болон товчлолуудыг гартаа \
                шэйрлэхэд ашиглагдана. MonKeyboard интернэт рүү ямар ч мэдээлэл \
                илгээдэггүй — апп дотор сүлжээний код огт байхгүй.
                """)
            }

        }
        .navigationTitle("Идэвхжүүлэх")
        .safeAreaInset(edge: .bottom) {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Тохиргоо нээх", systemImage: "gear")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.footnote.bold())
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            Text(text)
        }
    }
}
