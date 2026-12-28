import SwiftUI
import MonKeyboardKit

/// The Нүүр tab: setup until the keyboard is enabled, then a place to try it
/// and the way into the user's words.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var backups = BackupModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var trying: Bool
    /// The keyboard was just opened to learn about Full Access.
    @State private var checking = false

    var body: some View {
        List {
            if let file = backups.offered { restoreOffer(file) }

            if model.keyboardStatus.isEnabled {
                statusRow
            } else {
                Section { SetupCard() }
            }

            Section {
                TryItCard(focused: $trying)
            } footer: {
                if checking, !model.keyboardStatus.hasFullAccess {
                    Text("Бүрэн эрх олгосон бол 🌐 товчоор MonKeyboard руу шилжээрэй. "
                         + "Гар нээгдмэгц төлөв нь энд шинэчлэгдэнэ.")
                }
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
        .scrollIndicators(.hidden)
        .navigationTitle("MonKeyboard")
        .onAppear { model.refresh() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Back from Settings: open the keyboard, which is what tells the
            // app about Full Access (RootView has refreshed the status).
            guard phase == .active, model.checksFullAccess, model.selectedTab == .home else { return }
            // Once per visit to Settings: Full Access is optional, and whoever
            // declined it must not find the keyboard open every time.
            model.checksFullAccess = false
            model.refreshKeyboardStatus()
            checking = model.keyboardStatus.isEnabled && !model.keyboardStatus.hasFullAccess
            if checking { trying = true }
        }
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

    private var statusRow: some View {
        Section {
            Label {
                Text(model.keyboardStatus.hasFullAccess ? "Гар идэвхтэй · Бүрэн эрхтэй" : "Гар идэвхтэй")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))

            if !model.keyboardStatus.hasFullAccess {
                Button("Бүрэн эрх олгох", systemImage: "lock.open") {
                    model.openKeyboardSettings()
                }
            }
        } footer: {
            if !model.keyboardStatus.hasFullAccess {
                Text("Заавал биш. Таны үгс, товчлол, чичиргээ ажиллахад хэрэгтэй. "
                     + "Аль хэдийн олгосон бол доор MonKeyboard-оо нэг нээгээрэй.")
            }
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

/// Shown until the keyboard is enabled. MonKeyboard's own page in Settings
/// carries both the Keyboards switch and Full Access, so it is two steps.
private struct SetupCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image("BrandIcon")
                    .resizable()
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Гараа идэвхжүүлээрэй").font(.title3.bold())
                    Text("Хоёрхон алхам үлдлээ")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            step(1, "Тохиргоо → Keyboards", "MonKeyboard-г асаана")
            step(2, "Allow Full Access", "Заавал биш: таны үгс, чичиргээнд хэрэгтэй")
            Button(action: model.openKeyboardSettings) {
                Text("Тохиргоо нээх")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            Text("Бүрэн эрхээр гар таны үгс, товчлолыг уншиж, бичсэнээс суралцаж, чичиргээ өгнө. Бичсэн зүйл тань хаашаа ч илгээгдэхгүй.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(.tint)
                .frame(width: 26, height: 26)
                .background(.tint.opacity(0.12), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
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
