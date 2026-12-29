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
    @AppStorage(InputSettings.Keys.swipeTyping, store: AppGroup.sharedDefaults)
    private var swipeTyping = true
    @AppStorage(InputSettings.Keys.swipeRecordCorrections, store: AppGroup.sharedDefaults)
    private var swipeRecordCorrections = false
    @AppStorage(InputSettings.Keys.inputMode, store: AppGroup.sharedDefaults)
    private var inputMode = InputMode.cyrillic.rawValue
    @AppStorage(InputSettings.Keys.latinLiveCyrillic, store: AppGroup.sharedDefaults)
    private var latinLiveCyrillic = false
    @AppStorage(InputSettings.Keys.latinMarkedText, store: AppGroup.sharedDefaults)
    private var latinMarkedText = true
    @AppStorage(InputSettings.Keys.learnFromTyping, store: AppGroup.sharedDefaults)
    private var learnFromTyping = true
    @State private var learnedWordCount = 0
    @State private var hasLearned = false
    @State private var confirmingForget = false
    @State private var showingIntroduction = false
    @State private var confirmingClearEmoji = false
    @State private var emojiCleared = false

    private var isLatin: Bool { inputMode == InputMode.latin.rawValue }

    var body: some View {
        List {
            Section {
                Picker("Оролтын хувилбар", selection: $inputMode) {
                    Text("Кирилл").tag(InputMode.cyrillic.rawValue)
                    Text("Латин").tag(InputMode.latin.rawValue)
                }
                .pickerStyle(.segmented)
                if isLatin {
                    NavigationLink {
                        LatinMappingView()
                    } label: {
                        Label("Латин үсгийн харгалзаа", systemImage: "character.book.closed")
                    }
                    Toggle(isOn: $latinLiveCyrillic) {
                        Label("Шууд кирилл харуулах", systemImage: "character.cursor.ibeam")
                    }
                    Toggle(isOn: $latinMarkedText) {
                        Label("Бичиж буй үгийг тэмдэглэх", systemImage: "underline")
                    }
                }
            } header: {
                Text("Оролтын хувилбар")
            } footer: {
                if isLatin {
                    Text("Латин үсгээр бичсэн үг зай дарахад кирилл болж хувирна; "
                         + "англи үг латинаараа үлдэнэ. Шууд кирилл: бичиж байх үед "
                         + "латин үсгийн оронд таамагласан кирилл үгийг харуулна. "
                         + "Тэмдэглэх: бичиж буй үг доогуур зураастай түр үг байдлаар "
                         + "харагдана — зарим апп үүнийг дэмждэггүй бол унтраана.")
                } else {
                    Text("Кирилл үсгийн гар. Латин: кирилл гар мэддэггүй хүмүүст "
                         + "зориулж латин үсгээр бичихэд кирилл болгон хувиргана. "
                         + "Санал болгосон үгийн цэсийг хоёр тийш нь гүйлгэн хувилбарыг "
                         + "сольж болно.")
                }
            }

            Section("Бичвэр") {
                Toggle(isOn: $autocorrect) {
                    Label("Автозасвар", systemImage: "wand.and.sparkles")
                }
                Toggle(isOn: $autoCapitalize) {
                    Label("Автоматаар томоор эхлэх", systemImage: "textformat")
                }
                Toggle(isOn: $doubleSpacePeriod) {
                    Label("Давхар зай → цэг", systemImage: "space")
                }
            }

            Section {
                Toggle(isOn: $learnFromTyping) {
                    Label("Бичсэнээс суралцах", systemImage: "brain")
                }
                if hasLearned {
                    LabeledContent("Сурсан үг", value: "\(learnedWordCount)")
                    Button(role: .destructive) {
                        confirmingForget = true
                    } label: {
                        Label("Сурсан зүйлсийг арилгах", systemImage: "trash")
                    }
                }
            } header: {
                Text("Суралцах")
            } footer: {
                Text("Таны байнга бичдэг үгийг түрүүлж санал болгож, нэг үгийн "
                     + "араас ихэвчлэн бичдэг үг тань дараагийн үгээр гарч ирнэ. "
                     + "Толь бичигт байхгүй үгийг гурван удаа засуулалгүй бичвэл "
                     + "засахаа болино. Чирж бичсэн үгээ засвал тэр хөдөлгөөнийг "
                     + "тань мөн цээжилнэ. Бүгд энэ утсан дээр, нөөцлөлт асаасан бол "
                     + "таны iCloud-д хадгалагдана.")
            }
            .confirmationDialog(
                "Бичсэнээс сурсан бүх зүйл устана.",
                isPresented: $confirmingForget,
                titleVisibility: .visible
            ) {
                Button("Арилгах", role: .destructive) {
                    UserStore.shared()?.clearLearned()
                    learnedWordCount = 0
                    hasLearned = false
                }
                Button("Болих", role: .cancel) {}
            }
            .onAppear {
                learnedWordCount = UserStore.shared()?.learnedWordCount() ?? 0
                hasLearned = UserStore.shared()?.hasLearned() ?? false
            }

            Section {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("Нөөцлөлт", systemImage: "icloud")
                }
            } footer: {
                Text("Үгс, товчлол, сурсан зүйлсээ iCloud-д хадгалж, буцааж сэргээнэ.")
            }

            Section {
                Toggle(isOn: $swipeTyping) {
                    Label("Чирж бичих", systemImage: "hand.draw")
                }
                if swipeTyping {
                    Toggle(isOn: $swipeRecordCorrections) {
                        Label("Засварыг бичиж авах", systemImage: "arrow.uturn.backward.circle")
                    }
                }
            } header: {
                Text("Чирж бичих")
            } footer: {
                if swipeTyping {
                    Text("Буруу таньсан бол санал болгосон үгсийн баруун талын "
                         + "товчийг дараад зөв үгээ бичээрэй: дараагийн удаа санал "
                         + "болгоно. Засвар бичиж авах: чирсэн үгээ засах бүрд "
                         + "(санал сонгох, эсвэл устгаад дахин бичих) тэр чирэлт "
                         + "болон зөв үг хадгалагдана. Бүгд энэ утсан дээр, нөөцлөлт "
                         + "асаасан бол таны iCloud-д үлдэнэ.")
                } else {
                    Text("Товчлуурууд дээр хуруугаа чирээд үг бичнэ. Унтраавал "
                         + "товчлуур хооронд чирэх нь ердийн гулсалт болно.")
                }
            }

            Section {
                Toggle(isOn: $keySounds) {
                    Label("Товчлуурын дуу", systemImage: "speaker.wave.2")
                }
                Toggle(isOn: $keyHaptics) {
                    Label("Чичиргээ", systemImage: "iphone.radiowaves.left.and.right")
                }
            } header: {
                Text("Дуу ба чичиргээ")
            } footer: {
                Text("Чичиргээ ажиллахад Full Access шаардлагатай.")
            }

            Section {
                NavigationLink {
                    EmojiKeywordsView()
                } label: {
                    Label("Эможи түлхүүр үг", systemImage: "text.magnifyingglass")
                }
                Button(role: .destructive) {
                    confirmingClearEmoji = true
                } label: {
                    Label(emojiCleared ? "Цэвэрлэсэн" : "Сүүлд ашигласан эможи цэвэрлэх",
                          systemImage: emojiCleared ? "checkmark" : "clock.arrow.circlepath")
                }
                .disabled(emojiCleared)
                .confirmationDialog(
                    "Сүүлд ашигласан эможиг цэвэрлэх үү?",
                    isPresented: $confirmingClearEmoji,
                    titleVisibility: .visible
                ) {
                    Button("Цэвэрлэх", role: .destructive) {
                        EmojiRecents.clear(in: AppGroup.sharedDefaults)
                        emojiCleared = true
                    }
                }
            } header: {
                Text("Эможи")
            } footer: {
                Text("Түлхүүр үг: эможи хайлтад өөрийн үгээ нэмнэ (жишээ нь 🙏 — баярлалаа). "
                     + "Full Access-гүй үед гар өөрийн сүүлийн жагсаалтыг хадгалдаг тул энд "
                     + "цэвэрлэгдэхгүй, нэмсэн түлхүүр үгээ ч уншиж чадахгүй.")
            }

            Section {
                Button {
                    showingIntroduction = true
                } label: {
                    Label {
                        Text("Танилцуулга")
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                    }
                }
                // Text like the rows around it, not like a button.
                .tint(.primary)
                NavigationLink {
                    TipJarView()
                } label: {
                    Label("Талархал илгээх", systemImage: "heart")
                }
                NavigationLink {
                    FeedbackView()
                } label: {
                    Label("Санал хүсэлт", systemImage: "bubble.left.and.text.bubble.right")
                }
                NavigationLink {
                    AboutView()
                } label: {
                    Label("Тухай ба нууцлал", systemImage: "info.circle")
                }
                NavigationLink {
                    DeveloperView()
                } label: {
                    Label("Хөгжүүлэгч", systemImage: "hammer")
                }
            } header: {
                Text("MonKeyboard")
            } footer: {
                Text("MonKeyboard \(RootView.version) (\(RootView.build))")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
        .scrollIndicators(.hidden)
        .navigationTitle("Тохиргоо")
        // The first-launch welcome screen, on demand.
        .sheet(isPresented: $showingIntroduction) {
            WelcomeView(buttonTitle: "Хаах") { showingIntroduction = false }
        }
    }
}

/// Keyboard Lab, swipe tuning and touch diagnostics: tools for testing the
/// keyboard, kept out of the way of everyday settings.
struct DeveloperView: View {
    @AppStorage(InputSettings.Keys.swipeTyping, store: AppGroup.sharedDefaults)
    private var swipeTyping = true
    @AppStorage(InputSettings.Keys.debugOverlay, store: AppGroup.sharedDefaults)
    private var debugOverlay = false
    @AppStorage(InputSettings.Keys.voiceTyping, store: AppGroup.sharedDefaults)
    private var voiceTyping = true
    @State private var spaceTaps = SpaceTapLog()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            Section {
                NavigationLink {
                    KeyboardLabView()
                } label: {
                    Label("Keyboard Lab", systemImage: "keyboard.badge.eye")
                }
            } footer: {
                Text("Гараа апп дотор шууд туршиж үзнэ.")
            }
            if VoiceRecognizer.isBundled {
                Section {
                    Toggle(isOn: $voiceTyping) {
                        Label("Яриа таних", systemImage: "mic")
                    }
                } header: {
                    Text("Туршилт")
                } footer: {
                    // Without the permission, the home screen's card asks for it.
                    Text(voiceTyping && !VoicePermission.isAllowed()
                         ? "Микрофоны зөвшөөрлийг Нүүр хэсгийн картаас өгнө."
                         : "Зайн товчны баруун талд микрофон гарна. Дарж яриад, дахин дарж зогсооно. "
                            + "Яриаг утас дээр чинь таньдаг, дуу хаашаа ч илгээгдэхгүй, хадгалагдахгүй. "
                            + "Бүрэн эрх шаардана.")
                }
            }
            Section {
                NavigationLink {
                    SwipeTrailSettingsView()
                } label: {
                    Label("Чирэлтийн зураас", systemImage: "scribble.variable")
                }
                NavigationLink {
                    SwipePlaygroundView()
                } label: {
                    Label("Чирэлтийн тохируулга", systemImage: "record.circle")
                }
            } header: {
                Text("Чирж бичих")
            } footer: {
                Text(swipeTyping
                     ? "Зураас: хурууны мөр ямар харагдахыг тааруулна. Тохируулга: жишээ "
                        + "өгүүлбэрийг чирж бичээд гарын таамгийг шалгана."
                     : "Эхлээд Тохиргоо дотор «Чирж бичих»-ийг асаана.")
            }
            .disabled(!swipeTyping)
            Section {
                Toggle(isOn: $debugOverlay) {
                    Label("Мэдрэгчийн оношилгоо", systemImage: "hand.tap")
                }
            } footer: {
                Text("Гар дээр товчлуурын мэдрэгчийн үйл явдлыг шууд харуулна. Түр зуурын хөгжүүлэлтийн хэрэгсэл.")
            }
            Section {
                LabeledContent("Нийт даралт", value: spaceTaps.taps, format: .number)
                LabeledContent("Доод ирмэгт", value: spaceTaps.shareAtEdge, format: .percent.precision(.fractionLength(1)))
                LabeledContent("Нөхсөн зай", value: spaceTaps.restored, format: .number)
                LabeledContent("Буцаасан", value: spaceTaps.takenBack, format: .number)
                if spaceTaps.taps > 0 { SpaceTapBands(log: spaceTaps) }
                Button("Тооллогыг арилгах", role: .destructive) {
                    SpaceTapLog.clear(in: AppGroup.sharedDefaults)
                    spaceTaps = SpaceTapLog()
                }
                .disabled(spaceTaps == SpaceTapLog())
            } header: {
                Text("Зайн товч")
            } footer: {
                Text("Зайн товчны хаана нь дарж байгааг гарын доод ирмэгээс хэмжинэ. "
                     + "Ирмэгээс доош дарсныг iOS гарт дамжуулдаггүй тул энд тоологдохгүй. "
                     + "Зөвхөн тоо хадгална, бичсэн зүйл хадгалахгүй. Бүрэн хандалт шаардана.")
            }
        }
        .navigationTitle("Хөгжүүлэгч")
        .onAppear { spaceTaps = .load(from: AppGroup.sharedDefaults) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { spaceTaps = .load(from: AppGroup.sharedDefaults) }
        }
    }
}

/// Taps on the space bar by height, drawn the way the bar stands: the top band
/// first, the one along the keyboard's bottom edge last.
private struct SpaceTapBands: View {
    let log: SpaceTapLog

    var body: some View {
        let most = max(log.bands.max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(log.bands.indices.reversed(), id: \.self) { band in
                HStack(spacing: 8) {
                    Text("\(band * Int(SpaceTapLog.bandHeight))")
                        .frame(width: 24, alignment: .trailing)
                        .foregroundStyle(.secondary)
                    Capsule()
                        .fill(band == 0 ? Color.orange : Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .scaleEffect(x: CGFloat(log.bands[band]) / CGFloat(most), anchor: .leading)
                        .frame(height: 8)
                    Text(log.bands[band], format: .number)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        .font(.caption.monospacedDigit())
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { SettingsView() }
}
