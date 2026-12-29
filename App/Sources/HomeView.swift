import AVFAudio
import SwiftUI
import UIKit
import MonKeyboardKit

/// The Нүүр tab: what is left to set up, a place to try the keyboard, and the
/// way into the user's words.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var backups = BackupModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var trying: Bool
    /// The keyboard was off: the card counts the steps until the last is done.
    /// Otherwise it asks for the one permission that is missing.
    @AppStorage("setup.fromTheStart") private var fromTheStart = false
    /// The keyboard was just opened to learn about Full Access.
    @State private var checking = false
    @State private var checks = 0
    @AppStorage(InputSettings.Keys.voiceTyping, store: AppGroup.sharedDefaults)
    private var voiceTyping = true
    @State private var microphone = AVAudioApplication.shared.recordPermission

    private var usesMicrophone: Bool { voiceTyping && VoiceRecognizer.isBundled }

    /// What the setup card asks for now; nothing is said when all is well.
    private var setupStep: SetupStep? {
        let status = model.keyboardStatus
        if !status.isEnabled { return .keyboard }
        if !status.hasFullAccess { return .fullAccess }
        // Without Full Access iOS gives a keyboard no microphone, so it is last.
        return usesMicrophone && microphone != .granted ? .microphone : nil
    }

    private var setupSteps: [SetupStep] {
        guard fromTheStart || !model.keyboardStatus.isEnabled else { return [] }
        return [.keyboard, .fullAccess] + (usesMicrophone && microphone != .granted ? [.microphone] : [])
    }

    var body: some View {
        List {
            if let file = backups.offered { restoreOffer(file) }

            if let setupStep {
                Section {
                    SetupCard(steps: setupSteps, current: setupStep, asksHere: asksHere, perform: performSetupStep)
                }
            }

            Section {
                TryItCard(focused: $trying)
            }

            if !backups.isEnabled, !backups.introduced, backups.offered == nil,
               backups.availability == .ready, model.keyboardStatus.isEnabled {
                Section {
                    NavigationLink {
                        BackupView()
                    } label: {
                        Label("Үгсээ iCloud-д нөөцлөх", systemImage: "icloud")
                    }
                } footer: {
                    Text("Нөөцлөөгүй бол аппаа устгахад үгс, товчлол тань хамт устна.")
                }
            }

            Section {
                HStack(spacing: 12) {
                    CountTile(count: model.words.count, title: "Миний үгс") { model.show(.words) }
                    CountTile(count: model.shortcuts.count, title: "Товчлол") { model.show(.shortcuts) }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                NavigationLink {
                    TipJarView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.title2)
                            .foregroundStyle(.pink)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Таалагдаж байна уу?").font(.headline)
                            Text("Талархал илгээх")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .contentMargins(.top, 12, for: .scrollContent) // clear of the large title
        .listSectionSpacing(16)
        .scrollIndicators(.hidden)
        .navigationTitle("MonKeyboard")
        .onAppear { model.refresh() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            microphone = AVAudioApplication.shared.recordPermission
            // Opening the keyboard is what tells the app about Full Access.
            guard phase == .active, model.selectedTab == .home,
                  model.needsKeyboardCheck() else { return }
            checks += 1
        }
        .onChange(of: setupStep, initial: true) { _, step in
            if step == .keyboard { fromTheStart = true } else if step == nil { fromTheStart = false }
        }
        .onChange(of: model.keyboardHasReported) { _, hasReported in
            if hasReported { checking = false }
        }
        .task(id: checks) {
            // Too slow to load, iOS puts another keyboard in its place. Ours
            // goes on loading, so a second try finds it ready.
            for pause in [0, 4] where checks > 0 {
                guard (try? await Task.sleep(for: .seconds(pause))) != nil, !model.keyboardHasReported,
                      !trying, model.selectedTab == .home, scenePhase == .active else { return }
                checking = true
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return } // a newer check has taken over
                checking = false
            }
        }
        .background { if checking { KeyboardProbe().frame(width: 1, height: 1) } }
    }

    /// A fresh install, and iCloud holds an earlier one's backup.
    private func restoreOffer(_ file: BackupFolder.File) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Нөөц олдлоо").font(.headline)
                    Text(file.date, format: .dateTime.year().month().day().hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "icloud.and.arrow.down").foregroundStyle(.tint)
            }
            Button(backups.activity ?? "Сэргээх") { backups.open(file) }
                .fontWeight(.semibold)
                .disabled(backups.activity != nil)
            Button("Хэрэггүй") { backups.declineOffer() }
                .foregroundStyle(.secondary)
        } footer: {
            Text("Дараа нь Тохиргоо → Нөөцлөлт хэсгээс ч сэргээж болно.")
        }
    }

    /// iOS asks for the microphone once; after a no, only Settings can change it.
    private var asksHere: Bool { setupStep == .microphone && microphone == .undetermined }

    private func performSetupStep() {
        guard asksHere else { return model.openKeyboardSettings() }
        trying = false // the keyboard looks for the answer when it next opens
        Task {
            _ = await AVAudioApplication.requestRecordPermission()
            microphone = AVAudioApplication.shared.recordPermission
            VoicePermission.record()
            fromTheStart = false // answered, and that was the last step
        }
    }
}

/// Type here to try the keyboard. A plain text field, so it uses whichever
/// keyboard is active; the globe key switches to MonKeyboard.
private struct TryItCard: View {
    @State private var text = ""
    @FocusState.Binding var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Туршиж үзэх").font(.headline)
                Spacer()
                actions
            }
            // Fixed at the buttons' height, so the header never changes size
            // as they come and go.
            .frame(height: 36)
            .animation(.snappy, value: focused)
            .animation(.snappy, value: text.isEmpty)

            TextField("Энд бичээд гараа туршаарай…", text: $text, axis: .vertical)
                .lineLimit(3...8)
                .focused($focused)
                .padding(12)
                .background(.fill.quaternary, in: .rect(cornerRadius: 14))
        }
        .padding(.vertical, 6)
    }

    @Namespace private var glass

    /// Clear and done as one Liquid Glass group: a circle with one button,
    /// a capsule with both. Each button carries its own glass, unioned into
    /// the one shape. Glass laid over the whole row instead made iOS 27 give
    /// the capsule's frame to the last button, so VoiceOver (and XCUITest)
    /// activated "done" at the capsule's centre, on the clear button.
    @ViewBuilder private var actions: some View {
        if !text.isEmpty || focused {
            GlassEffectContainer {
                HStack(spacing: 0) {
                    if !text.isEmpty {
                        Button("Арилгах", systemImage: "eraser") { text = "" }
                            .foregroundStyle(.secondary)
                            .frame(width: 40, height: 36)
                            .padding(.leading, 2)
                            .padding(.trailing, focused ? 0 : 2)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectUnion(id: "actions", namespace: glass)
                    }
                    if focused {
                        Button("Болсон", systemImage: "checkmark") { focused = false }
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                            .frame(width: 40, height: 36)
                            .padding(.trailing, 2)
                            .padding(.leading, text.isEmpty ? 2 : 0)
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .glassEffectUnion(id: "actions", namespace: glass)
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
            .transition(.scale.combined(with: .opacity))
        }
    }
}

private enum SetupStep: Hashable {
    case keyboard, fullAccess, microphone

    var title: String {
        switch self {
        case .keyboard: "Гараа асаагаарай"
        case .fullAccess: "Бүрэн эрх олгоорой"
        case .microphone: "Дуугаараа бичээрэй"
        }
    }

    var detail: String {
        switch self {
        case .keyboard: "Keyboards дотроос MonKeyboard\u{2011}г асаана."
        case .fullAccess:
            "Allow Full Access\u{2011}г асаавал таны үгс, товчлол, чичиргээ ажиллана. "
                + "Бичсэн зүйл тань хаашаа ч илгээгдэхгүй."
        case .microphone: "Яриаг тань утсан дээр чинь бичвэр болгоно."
        }
    }
}

/// The one thing left to do next. MonKeyboard's own page in Settings carries
/// both the Keyboards switch and Full Access, so one visit can finish two steps.
private struct SetupCard: View {
    /// None when only the one permission is missing.
    var steps: [SetupStep]
    var current: SetupStep
    /// The button brings up iOS's own question instead of Settings.
    var asksHere: Bool
    var perform: () -> Void

    private var position: Int { steps.firstIndex(of: current) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                icon.accessibilityHidden(true)
                Spacer()
                if !steps.isEmpty { progress }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(current.title).font(.title2.bold())
                Text(current.detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: perform) {
                // Not "allow": App Review wants that word left to iOS's question.
                Text(asksHere ? "Үргэлжлүүлэх" : "Тохиргоо нээх")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
        }
        .padding(.vertical, 8)
        .animation(.snappy, value: current)
    }

    @ViewBuilder private var icon: some View {
        if current == .keyboard {
            Image("BrandIcon").resizable().frame(width: 52, height: 52)
        } else {
            Image(systemName: current == .fullAccess ? "lock.open.fill" : "mic.fill")
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 52, height: 52)
                .background(.tint.opacity(0.12), in: .rect(cornerRadius: 14))
        }
    }

    private var progress: some View {
        HStack(spacing: 5) {
            ForEach(steps.indices, id: \.self) { index in
                Capsule()
                    .fill(index <= position ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.secondary))
                    .frame(width: index == position ? 20 : 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Алхам \(position + 1)/\(steps.count)")
    }
}

private struct CountTile: View {
    var count: Int
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count)")
                    .font(.title.bold())
                    .foregroundStyle(.primary)
                HStack {
                    Text(title)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack { HomeView() }
        .environmentObject(AppModel())
}

/// Brings up MonKeyboard for a moment, whichever keyboard was used last, so
/// that it can say whether it has Full Access (see KeyboardStatus). An
/// invisible field of its own, there only for that long: the one to type in
/// keeps the user's keyboard.
struct KeyboardProbe: UIViewRepresentable {
    /// MonKeyboard, or nil if iOS would bring up another keyboard, which has
    /// nothing to tell.
    @MainActor static var inputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage?.hasPrefix("mn") == true }
    }

    func makeUIView(context: Context) -> Field { Field() }
    func updateUIView(_ field: Field, context: Context) {}
    static func dismantleUIView(_ field: Field, coordinator: ()) { field.resignFirstResponder() }

    final class Field: UITextField {
        override var textInputMode: UITextInputMode? { KeyboardProbe.inputMode ?? super.textInputMode }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            isAccessibilityElement = false
            tintColor = .clear
            // Not while SwiftUI is updating: the keyboard changes the layout.
            Task { becomeFirstResponder() }
        }
    }
}
