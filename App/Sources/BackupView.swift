import MonKeyboardKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Declared in App/Info.plist.
    static let monKeyboardBackup = UTType(exportedAs: "com.oneline.mongolian.backup-file")
}

struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.monKeyboardBackup]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Тохиргоо → Нөөцлөлт: iCloud backups on or off, the ones there are, and the
/// same thing as a file.
struct BackupView: View {
    @ObservedObject private var backups = BackupModel.shared
    @Environment(\.openURL) private var openURL
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false

    var body: some View {
        List {
            Section {
                // Off while iCloud is out of reach, or it would look as if
                // backups were being made. The choice itself is kept.
                Toggle(isOn: .init(get: { backups.isEnabled && backups.availability != .unavailable },
                                   set: { backups.isEnabled = $0 })) {
                    Label("iCloud-д нөөцлөх", systemImage: "icloud")
                }
                .disabled(backups.availability != .ready)
                if backups.availability == .unavailable {
                    // The app's own page: Apple has no public link to the
                    // iCloud one, and rejects apps that use the private one.
                    // Coming back refreshes the state (RootView).
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Label("Тохиргоо нээх", systemImage: "gear")
                    }
                }
                if backups.isEnabled, backups.availability == .ready {
                    LabeledContent("Сүүлд") { lastBackup }
                    Button { backups.backUp() } label: {
                        Label("Одоо нөөцлөх", systemImage: "arrow.clockwise.icloud")
                    }
                    .disabled(backups.activity != nil)
                }
            } footer: {
                if backups.availability == .unavailable {
                    Text("iCloud нөөцлөлт одоогоор ажиллахгүй байна. Тохиргоог нээгээд "
                         + "эхний хуудас руу нь буцаж, таны нэр → iCloud → iCloud Drive "
                         + "асаалттай эсэхийг шалгаарай. "
                         + "Доорх «Файлд хадгалах» iCloud-гүй ч ажиллана.")
                } else {
                    Text("Нэмсэн, хассан үг, товчлол, бичсэнээс сурсан зүйлс, чирэлтийн "
                         + "бичлэг, тохиргоо тань зөвхөн таны iCloud-д хадгалагдана. "
                         + "Аппаа устгасан ч үлдэнэ. Аппыг нээх, хаахад шинэчлэгддэг тул "
                         + "хааяа нэг нээгээрэй.")
                }
            }

            if !backups.files.isEmpty {
                Section {
                    ForEach(backups.files) { file in
                        Button { backups.open(file) } label: {
                            LabeledContent {
                                Text(backups.isMine(file) ? "Энэ апп" : "Өмнөх эсвэл өөр төхөөрөмж")
                            } label: {
                                Text(file.date, format: .dateTime.year().month().day().hour().minute())
                            }
                        }
                        .tint(.primary)
                        .swipeActions {
                            Button("Устгах", systemImage: "trash", role: .destructive) { backups.delete(file) }
                        }
                    }
                    .disabled(backups.activity != nil)
                } header: {
                    Text("Сэргээх")
                } footer: {
                    Text("Нөөцөө сонгоно. Утсан дээр байгаа үг, бичлэг устахгүй, нэмэгдэнэ.")
                }
            }

            Section {
                Button {
                    Task {
                        document = await backups.makeFile()
                        exporting = document != nil
                    }
                } label: {
                    Label("Файлд хадгалах", systemImage: "square.and.arrow.up")
                }
                Button { importing = true } label: {
                    Label("Файлаас сэргээх", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Файл")
            }
            .disabled(backups.activity != nil)
        }
        .navigationTitle("Нөөцлөлт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if backups.activity != nil {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .monKeyboardBackup,
                      defaultFilename: "MonKeyboard-\(Self.today)") { _ in document = nil }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.monKeyboardBackup]) { result in
            if case .success(let url) = result { backups.open(importing: url) }
        }
        .task {
            backups.introduced = true
            await backups.refresh()
        }
    }

    @ViewBuilder private var lastBackup: some View {
        if let activity = backups.activity {
            Text(activity)
        } else if let file = backups.latestOwn {
            if backups.uploading.contains(file.id) {
                Text("iCloud руу илгээж байна…")
            } else {
                Text(file.date, format: .dateTime.month().day().hour().minute())
            }
        } else {
            Text("Хараахан үгүй")
        }
    }

    private static var today: String {
        Date().formatted(.iso8601.year().month().day())
    }
}

/// Confirmation and results, once for the whole app: a restore can start from
/// the home screen or from Нөөцлөлт.
struct BackupDialogs: ViewModifier {
    @ObservedObject var backups: BackupModel
    @EnvironmentObject private var app: AppModel

    func body(content: Content) -> some View {
        content
            .alert("Энэ нөөцийг сэргээх үү?",
                   isPresented: .init(get: { backups.pending != nil }, set: { if !$0 { backups.pending = nil } }),
                   presenting: backups.pending) { pending in
                Button("Сэргээх") { backups.restore(pending, into: app) }
                Button("Болих", role: .cancel) {}
            } message: { pending in
                Text(Self.summary(pending.backup))
            }
            .alert(backups.notice?.text ?? "",
                   isPresented: .init(get: { backups.notice != nil }, set: { if !$0 { backups.notice = nil } })) {
                Button("OK") {}
            }
    }

    static func summary(_ backup: UserBackup) -> String {
        let counts = [
            (backup.words.count, "нэмсэн үг"), (backup.removedWords.count, "хассан үг"),
            (backup.shortcuts.count, "товчлол"), (backup.learnedWords.count, "сурсан үг"),
            (backup.sessionCount, "чирэлтийн бичлэг"),
        ].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        let date = backup.createdAt.formatted(.dateTime.year().month().day().hour().minute())
        let settings = backup.settings.isEmpty ? "" : " Тохиргоо тань нөөц дэх шигээ болно."
        return "\(date)\n\(counts).\nУтсан дээр байгаа үг, бичлэг устахгүй.\(settings)"
    }
}
