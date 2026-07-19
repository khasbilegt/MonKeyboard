import SwiftUI

struct AboutView: View {
    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Хувилбар", value: version)
                LabeledContent("Бүтээгч", value: "Oneline Technology LLC")
            }

            Section("Нууцлал") {
                Text("""
                MonKeyboard таны бичсэн зүйлийг хаана ч илгээдэггүй. Апп болон \
                гарын өргөтгөлд сүлжээний код огт байхгүй. Таны нэмсэн үгс, \
                товчлолууд зөвхөн таны төхөөрөмж дээр хадгалагдана.
                """)
                .font(.callout)
            }

            Section("Толь бичгийн эх сурвалж") {
                Text("""
                Үгийн сан дараах нээлттэй корпусуудаас бүтээгдсэн:

                • Leipzig Corpora Collection — Mongolian Wikipedia 2016, 2021, \
                News 2020 (CC BY)
                • Монгол Википедиа (CC BY-SA)
                """)
                .font(.callout)
            }
        }
        .navigationTitle("Тухай")
    }
}
