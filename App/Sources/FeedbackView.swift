import SwiftUI
import UIKit

/// Санал хүсэлт: an email or a GitHub issue, started with the versions a
/// report needs. The app sends nothing itself; the mail app or the browser
/// does, once the user has read the text and pressed send.
struct FeedbackView: View {
    @State private var kind = Feedback.Kind.bug
    @State private var mailUnavailable = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section("Юуны тухай вэ?") {
                Picker("Төрөл", selection: $kind) {
                    ForEach(Feedback.Kind.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                Text(kind.hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button {
                    openURL(Feedback.mailURL(kind)) { opened in mailUnavailable = !opened }
                } label: {
                    Label("И-мэйл бичих", systemImage: "envelope")
                }
                Button {
                    openURL(Feedback.issueURL(kind))
                } label: {
                    Label("GitHub дээр бичих", systemImage: "globe")
                }
            } footer: {
                Text("GitHub дээр бичсэн зүйл бүх хүнд харагдана, бичихэд бүртгэл хэрэгтэй.")
            }

            Section {
                LabeledContent("MonKeyboard", value: Feedback.appVersion)
                LabeledContent("iOS", value: Feedback.systemVersion)
                LabeledContent("Төхөөрөмж", value: Feedback.device)
            } header: {
                Text("Хамт бичигдэх мэдээлэл")
            } footer: {
                Text("Зөвхөн энэ гурвыг бэлдэж бичнэ. Гараар бичсэн зүйл, үгсийн сан тань "
                     + "орохгүй. Илгээхээсээ өмнө засаж, хасаж болно.")
            }
        }
        .navigationTitle("Санал хүсэлт")
        .alert("И-мэйл апп нээгдсэнгүй", isPresented: $mailUnavailable) {
            Button("Хаяг хуулах") { UIPasteboard.general.string = Feedback.address }
            Button("Болих", role: .cancel) {}
        } message: {
            Text("\(Feedback.address) хаяг руу бичээрэй.")
        }
    }
}

@MainActor
enum Feedback {
    static let address = "khasbilegt.ts@gmail.com"
    static let repository = "https://github.com/khasbilegt/MonKeyboard"

    enum Kind: CaseIterable {
        case bug, idea, word

        var title: String {
            switch self {
            case .bug: "Алдаа"
            case .idea: "Санал"
            case .word: "Үг"
            }
        }

        var hint: String {
            switch self {
            case .bug: "Юу хийж байхад, ямар апп дотор, юу болсныг бичээрэй."
            case .idea: "Юу дутагдаж байна, юу өөр байвал дээр вэ?"
            case .word: "Буруу зассан, таньдаггүй эсвэл толь бичигт байх ёсгүй үгээ бичээрэй."
            }
        }
    }

    static let appVersion = "\(RootView.version) (\(RootView.build))"
    static var systemVersion: String { UIDevice.current.systemVersion }

    /// The model code ("iPhone16,1"): iOS gives apps no marketing name.
    static let device: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    static func mailURL(_ kind: Kind) -> URL {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        parts.queryItems = [URLQueryItem(name: "subject", value: "MonKeyboard: \(kind.title)"),
                            URLQueryItem(name: "body", value: details)]
        return parts.url!
    }

    static func issueURL(_ kind: Kind) -> URL {
        var parts = URLComponents(string: repository + "/issues/new")!
        parts.queryItems = [URLQueryItem(name: "title", value: "\(kind.title): "),
                            URLQueryItem(name: "body", value: details)]
        return parts.url!
    }

    /// Below the room to write in.
    private static var details: String {
        "\n\n\n---\nMonKeyboard \(appVersion)\niOS \(systemVersion)\n\(device)\n"
    }
}

#Preview {
    NavigationStack { FeedbackView() }
}
