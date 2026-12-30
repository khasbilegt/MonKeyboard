import MonKeyboardKit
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
                MonKeyboard таны бичсэн, хэлсэн зүйлийг бидэн рүү ч, өөр хэн \
                рүү ч илгээдэггүй. Апп, гар хоёрт сүлжээний код байхгүй. Таны үгс, \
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
                licence("Licences/unicode", title: "Unicode CLDR: лиценз")
            }

            Section("Нээлттэй эхийн сан") {
                Text("""
                KenLM, © Kenneth Heafield (LGPL 2.1+) — өгүүлбэрийн утгаар үг \
                санал болгох хэлний загварыг уншина. Дотор нь Google-ийн \
                double-conversion, StringPiece (BSD) болон Milo Yip-ийн itoa \
                (MIT) орсон.
                """)
                .font(.callout)
                Text("""
                tinyasr, dkaraush (Apache 2.0) — яриаг утсан дээр тань бичвэр \
                болгох сан, монгол хэлний загвар. Загварыг голчлон YODAS v3 \
                (ESPnet, CC BY) ярианы сангаар сургасан.
                """)
                .font(.callout)
                Text("""
                Silero VAD, © Silero Team (MIT) — яриа хаана эхэлж, хаана \
                дууссаныг таньна.
                """)
                .font(.callout)
                licence("Licences/kenlm", title: "KenLM: LGPL, BSD, MIT лиценз")
                licence("Voice/tinyasr-LICENSE", title: "tinyasr: Apache 2.0 лиценз")
                licence("Voice/silero-vad-LICENSE", title: "Silero VAD: MIT лиценз")
            }
        }
        .navigationTitle("Тухай")
    }

    /// The two in `Voice` come with the speech model (tools/voice/fetch.sh); a
    /// build without the model has neither.
    @ViewBuilder
    private func licence(_ file: String, title: String) -> some View {
        if let url = SharedData.url(file, "txt") {
            NavigationLink(title) { LicenceView(title: title, url: url) }
        }
    }
}

/// A licence's own text, word for word. Paragraph by paragraph: the LGPL is
/// too long for one `Text`.
private struct LicenceView: View {
    let title: String
    let url: URL

    private var paragraphs: [String] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "").components(separatedBy: "\n\n")
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                }
            }
            .font(.footnote)
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
