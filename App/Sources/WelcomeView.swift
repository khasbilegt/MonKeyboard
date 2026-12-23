import SwiftUI

/// The brand, what the keyboard does, one button. Shown on first launch, and
/// again from Тохиргоо as a sheet (where the button closes it).
struct WelcomeView: View {
    var buttonTitle = "Эхлэх"
    var onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 6) {
                    Image("BrandIcon")
                        .resizable()
                        .frame(width: 116, height: 116)
                        .shadow(color: .red.opacity(0.3), radius: 18, y: 12)
                        .padding(.bottom, 16)
                        .accessibilityHidden(true)
                    Text("MonKeyboard")
                        .font(.largeTitle.bold())
                    Text("Бич. Дар. Чир.")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color("BrandRed"))
                }
                .padding(.top, 64)

                VStack(alignment: .leading, spacing: 24) {
                    feature("wand.and.sparkles", .orange, "Ухаалаг автозасвар",
                            "Монгол үг, дагаврыг ойлгож засна.")
                    feature("hand.draw", .blue, "Чирж бичих",
                            "Хуруугаа товчлуур дээгүүр чирээд үгээ бичнэ.")
                    feature("brain", .pink, "Бичсэнээс суралцана",
                            "Байнга бичдэг үгийг тань түрүүлж санал болгоно.")
                    feature("character.book.closed", .green, "Таны үгс",
                            "Нэр, хэллэг, товчлолоо гартаа сургана.")
                    feature("translate", .purple, "Латинаар бичих",
                            "Латин үсгээр бичихэд кирилл болж хувирна.")
                    feature("face.smiling", .yellow, "Эможи",
                            "Эможиг монголоор хайж, өөрийн түлхүүр үгээ нэмнэ.")
                    feature("lock.shield", .gray, "Нууцлалтай",
                            "Бичсэн зүйлийг тань бид хардаггүй, хаашаа ч илгээдэггүй.")
                }
                .padding(.horizontal, 36)
                .padding(.top, 36)
                // Room after the last feature, clear of the button below.
                .padding(.bottom, 64)
            }

            Button(action: onContinue) {
                Text(buttonTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }

    private func feature(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(color)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    WelcomeView {}
}
