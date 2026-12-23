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
                товчлолууд зөвхөн таны төхөөрөмж дээр хадгалагдана. Хэрэв та \
                iCloud нөөцлөлтийг асаавал тэдгээр нь, бичсэнээс сурсан үгс, \
                чирэлтийн бичлэгийн хамт таны өөрийн iCloud-д мөн хадгалагдана. \
                Бид түүнийг харах боломжгүй.
                """)
                .font(.callout)
            }

            Section("Толь бичгийн эх сурвалж") {
                Text("""
                Үгийн сан болон үг зүйн дүрэм дараах нээлттэй эх сурвалжуудаас \
                бүтээгдсэн:

                • Leipzig Corpora Collection — Mongolian Wikipedia 2016, 2021, \
                News 2020 (CC BY)
                • Монгол Википедиа (CC BY-SA)
                • CC-100 — Common Crawl вэб корпус (statmt.org)
                • tugstugi/mongolian-nlp — мэдээний корпус, товчилсон үгсийн \
                жагсаалт (GitHub)
                • opendata.burtgel.gov.mn — хүний нэр, газар нутгийн нэрийн \
                нээлттэй өгөгдөл
                • UniMorph khk — үг зүйн өгөгдөл (CC BY-SA)
                """)
                .font(.callout)
            }
        }
        .navigationTitle("Тухай")
    }
}
