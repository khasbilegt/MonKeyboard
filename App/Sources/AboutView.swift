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
                LabeledContent("Бүтээгч", value: "Khasbilegt Tserenbyambaa")
            }

            Section("Нууцлал") {
                Text("""
                MonKeyboard таны бичсэн зүйлийг бидэн рүү ч, өөр хэн рүү ч \
                илгээдэггүй. Апп, гар хоёрт сүлжээний код байхгүй. Таны үгс, \
                товчлол, бичсэнээс сурсан зүйлс утсан дээр тань хадгалагдана. \
                iCloud нөөцлөлтийг асаавал тэдгээр нь таны өөрийн iCloud-д мөн \
                хадгалагдах бөгөөд бид түүнийг харах боломжгүй.
                """)
                .font(.callout)
                NavigationLink("Нууцлалын бодлого") { PrivacyPolicyView() }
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
                • UniMorph khk — үг зүйн өгөгдөл (CC BY-SA 3.0)
                • FrequencyWords, OpenSubtitles 2018 — англи үгсийн жагсаалт \
                (CC BY-SA 4.0)
                • Unicode CLDR — эможигийн түлхүүр үгс (Unicode License v3)
                """)
                .font(.callout)
            }

            Section("Нээлттэй эхийн сан") {
                Text("""
                KenLM, © Kenneth Heafield (LGPL 2.1+) — өгүүлбэрийн утгаар үг \
                санал болгох хэлний загварыг уншина. Дотор нь Google-ийн \
                double-conversion, StringPiece (BSD) болон Milo Yip-ийн itoa \
                (MIT) орсон.
                """)
                .font(.callout)
            }
        }
        .navigationTitle("Тухай")
    }
}
