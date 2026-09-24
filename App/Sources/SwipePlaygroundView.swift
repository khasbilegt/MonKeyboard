import SwiftUI
import MonKeyboardKit

/// The swipe playground: a paragraph to swipe, word by word, with the real
/// keyboard extension typing into a real text field. Every swipe the keyboard
/// commits while a session runs is stored with the word it was supposed to be
/// — see `SwipeRecordingStore` for the handshake and `swipe-bench` for what
/// the recordings are for.
@MainActor
final class SwipePlaygroundModel: ObservableObject {
    let store = SwipeRecordingStore.shared()

    @Published var promptIndex = 0
    @Published var text = ""
    @Published private(set) var session: SwipeSession?
    @Published private(set) var sessions: [SwipeSession] = []
    @Published private(set) var sampleCounts: [UUID: (total: Int, correct: Int)] = [:]
    @Published private(set) var correctionCount = 0
    /// The session that just ended, for the summary card.
    @Published private(set) var finished: (session: SwipeSession, samples: [SwipeSample])?

    var prompt: String { SwipePrompts.paragraphs[promptIndex % SwipePrompts.paragraphs.count] }
    var targets: [String] { SwipeSession.words(of: prompt) }
    var isRecording: Bool { session != nil }

    /// Words in the field that are finished (followed by whitespace); the
    /// last token is still being composed unless the text ends in whitespace.
    var committedWords: [String] {
        let tokens = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map { SwipeSession.normalize(String($0)) }
            .filter { !$0.isEmpty }
        guard let last = text.unicodeScalars.last else { return [] }
        if CharacterSet.whitespacesAndNewlines.contains(last) { return tokens }
        return Array(tokens.dropLast())
    }

    /// Index of the word the next swipe should produce.
    var currentIndex: Int { min(committedWords.count, targets.count) }

    enum WordState: Equatable { case pending, current, correct, wrong }

    func state(of index: Int) -> WordState {
        let committed = committedWords
        if index < committed.count {
            return committed[index] == targets[index] ? .correct : .wrong
        }
        return index == committed.count && isRecording ? .current : .pending
    }

    init() {
        // Start on a paragraph the user has not done yet, by count of sessions.
        reload()
        promptIndex = sessions.count % SwipePrompts.paragraphs.count
    }

    func reload() {
        guard let store else { return }
        sessions = store.sessions()
        var counts: [UUID: (Int, Int)] = [:]
        for session in sessions {
            let samples = store.samples(in: session.id)
            counts[session.id] = (samples.count, samples.filter(\.wasCorrect).count)
        }
        sampleCounts = counts
        correctionCount = store.samples(in: nil).count
    }

    func start() {
        guard let store else { return }
        let session = SwipeSession(prompt: prompt)
        store.save(session)
        self.session = session
        finished = nil
        text = ""
        publishTarget()
    }

    /// Called on every text change while recording: tell the keyboard which
    /// word comes next, and finish when the paragraph is done.
    func textChanged() {
        guard isRecording else { return }
        if committedWords.count >= targets.count {
            stop()
        } else {
            publishTarget()
        }
    }

    func stop() {
        guard var session, let store else { return }
        SwipeRecordingStore.setActivePrompt(nil, in: AppGroup.sharedDefaults)
        session.endedAt = Date()
        store.save(session)
        self.session = nil
        let samples = store.samples(in: session.id)
        if samples.isEmpty {
            store.delete(sessionID: session.id) // nothing swiped; keep the list clean
        } else {
            finished = (session, samples)
        }
        reload()
    }

    /// Abandon without keeping anything.
    func cancel() {
        guard let session, let store else { return }
        SwipeRecordingStore.setActivePrompt(nil, in: AppGroup.sharedDefaults)
        self.session = nil
        store.delete(sessionID: session.id)
        text = ""
        reload()
    }

    func nextPrompt() {
        promptIndex = (promptIndex + 1) % SwipePrompts.paragraphs.count
        finished = nil
        text = ""
    }

    func delete(_ session: SwipeSession) {
        store?.delete(sessionID: session.id)
        reload()
    }

    func deleteCorrections() {
        store?.deleteCorrections()
        reload()
    }

    private func publishTarget() {
        guard let session else { return }
        let index = currentIndex
        guard index < targets.count else { return }
        SwipeRecordingStore.setActivePrompt(
            .init(sessionID: session.id, target: targets[index]), in: AppGroup.sharedDefaults
        )
    }
}

struct SwipePlaygroundView: View {
    @StateObject private var model = SwipePlaygroundModel()
    @EnvironmentObject private var appModel: AppModel
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            if model.store == nil {
                Section {
                    Label("Хадгалах газар алга — App Group хүрэхгүй байна.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } else if !appModel.keyboardStatus.hasFullAccess {
                Section {
                    Label("Гарт Бүрэн эрх (Full Access) хэрэгтэй — үгүй бол бичлэг хадгалагдахгүй.",
                          systemImage: "lock")
                        .foregroundStyle(.orange)
                }
            }

            // One card, styled like the home screen's try-it card: headline
            // row with the actions as a stitched Liquid Glass group, the
            // paragraph, then the field.
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Догол мөр \(model.promptIndex + 1)/\(SwipePrompts.paragraphs.count)")
                            .font(.headline)
                        Spacer()
                        actions
                    }
                    // Fixed at the buttons' height, so the header never
                    // changes size as they change.
                    .frame(height: 36)
                    .animation(.snappy, value: model.isRecording)

                    paragraph
                        .font(.body)
                        .lineSpacing(4)

                    TextField("Энд чирж бичнэ…", text: $model.text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .disabled(!model.isRecording)
                        .onChange(of: model.text) { _, _ in model.textChanged() }
                        .padding(12)
                        .background(.fill.quaternary, in: .rect(cornerRadius: 14))

                    if model.isRecording {
                        Text("\(model.currentIndex)/\(model.targets.count) үг")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                if model.isRecording {
                    Text("Тодруулсан үгийг чирж бичнэ. Буруу гарвал үргэлжлүүлж болно — зөв үг аль хэдийн тэмдэглэгдсэн. Устгаад дахин чирвэл бас бичлэг болно.")
                } else {
                    Text("Бичлэг эхлүүлээд догол мөрийг үг үгээр чирж бичнэ. Үг бүрийн чирэлт, гарын таамаг, зөв үг гурвуулаа хадгалагдана — зөвхөн энэ утсан дээр.")
                }
            }

            if let finished = model.finished {
                Section("Дүн") {
                    SessionSummaryRow(session: finished.session, samples: finished.samples)
                    Button("Шинэ догол мөр", systemImage: "arrow.right.circle") { model.nextPrompt() }
                }
            }

            Section {
                if model.sessions.isEmpty && model.correctionCount == 0 {
                    Text("Бичлэг алга.").foregroundStyle(.secondary)
                }
                ForEach(model.sessions) { session in
                    NavigationLink {
                        SessionDetailView(session: session, store: model.store)
                    } label: {
                        sessionRow(session)
                    }
                }
                .onDelete { offsets in
                    for index in offsets { model.delete(model.sessions[index]) }
                }
                if model.correctionCount > 0 {
                    NavigationLink {
                        SessionDetailView(session: nil, store: model.store)
                    } label: {
                        HStack {
                            Label("Засварууд", systemImage: "arrow.uturn.backward")
                            Spacer()
                            Text("\(model.correctionCount)").foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Бичлэгүүд")
            } footer: {
                Text("Файлууд App Group доторх SwipeRecordings хавтаст .jsonl хэлбэрээр хадгалагдана. Дээрх хуваалцах товчоор Mac руу илгээнэ.")
            }
        }
        .navigationTitle("Чирэлтийн тохируулга")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let store = model.store, !store.exportURLs().isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(items: store.exportURLs()) {
                        Label("Хуваалцах", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .onAppear { model.reload(); appModel.refreshKeyboardStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.reload() }
        }
        .onDisappear {
            // Leaving the screen mid-session must not leave the keyboard
            // labelling everyday typing with a stale prompt.
            if model.isRecording { model.stop() }
        }
    }

    /// Next-paragraph and record while idle; cancel and stop while recording.
    /// One Liquid Glass capsule holding icon buttons, as on the home screen.
    private var actions: some View {
        HStack(spacing: 0) {
            if model.isRecording {
                Button("Болих", systemImage: "xmark") {
                    focused = false
                    model.cancel()
                }
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 36)
                Button("Зогсоож хадгалах", systemImage: "stop.fill") {
                    focused = false
                    model.stop()
                }
                .fontWeight(.semibold)
                .foregroundStyle(.red)
                .frame(width: 40, height: 36)
            } else {
                Button("Дараагийнх", systemImage: "arrow.right") { model.nextPrompt() }
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 36)
                Button("Бичлэг эхлүүлэх", systemImage: "record.circle") {
                    model.start()
                    focused = true
                }
                .fontWeight(.semibold)
                .foregroundStyle(.red)
                .frame(width: 40, height: 36)
                .disabled(model.store == nil)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 2)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    /// The paragraph as one wrapping text, each word coloured by its state.
    private var paragraph: Text {
        let words = model.prompt.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
        var index = 0
        var result = Text("")
        for (position, word) in words.enumerated() {
            let normalized = SwipeSession.normalize(word)
            var piece = Text(word)
            if !normalized.isEmpty {
                switch model.state(of: index) {
                case .pending:
                    piece = piece.foregroundColor(.secondary)
                case .current:
                    piece = piece.foregroundColor(.accentColor).bold().underline()
                case .correct:
                    piece = piece.foregroundColor(.green)
                case .wrong:
                    // Just the colour: what the keyboard wrote is visible in
                    // the field below, and inlining it here made a paragraph
                    // with several misses unreadable.
                    piece = piece.foregroundColor(.red)
                }
                index += 1
            }
            result = position < words.count - 1 ? Text("\(result)\(piece) ") : Text("\(result)\(piece)")
        }
        return result
    }

    private func sessionRow(_ session: SwipeSession) -> some View {
        let counts = model.sampleCounts[session.id] ?? (0, 0)
        return VStack(alignment: .leading, spacing: 2) {
            Text(session.prompt)
                .lineLimit(1)
                .font(.subheadline)
            HStack {
                Text(session.startedAt, format: .dateTime.day().month().hour().minute())
                Spacer()
                Text("\(counts.correct)/\(counts.total) зөв")
                    .monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

private struct SessionSummaryRow: View {
    let session: SwipeSession
    let samples: [SwipeSample]

    var body: some View {
        let correct = samples.filter(\.wasCorrect).count
        let top3 = samples.filter { ($0.recordedRank ?? 99) <= 3 }.count
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                stat("Чирэлт", "\(samples.count)")
                stat("Зөв", "\(correct)", samples.isEmpty ? "" : percent(correct, samples.count))
                stat("Топ-3", "\(top3)", samples.isEmpty ? "" : percent(top3, samples.count))
            }
            let misses = samples.filter { !$0.wasCorrect }
            if !misses.isEmpty {
                Text(misses.map { "\($0.label) → \($0.committed)" }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func percent(_ part: Int, _ whole: Int) -> String {
        "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
    }

    private func stat(_ title: String, _ value: String, _ detail: String = "") -> some View {
        let number = Text(value).font(.title2.bold()).monospacedDigit()
        let share = Text(detail.isEmpty ? "" : " \(detail)").font(.footnote).foregroundColor(.secondary)
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(number)\(share)")
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One session's samples, or the passive corrections when `session` is nil.
struct SessionDetailView: View {
    let session: SwipeSession?
    let store: SwipeRecordingStore?
    @State private var samples: [SwipeSample] = []

    var body: some View {
        List {
            if let session {
                Section {
                    Text(session.prompt).font(.subheadline)
                    SessionSummaryRow(session: session, samples: samples)
                }
            }
            Section(session == nil ? "Засварууд" : "Үгс") {
                ForEach(samples) { sample in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Image(systemName: sample.wasCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(sample.wasCorrect ? .green : .red)
                            Text(sample.label).bold()
                            if !sample.wasCorrect {
                                Text("→ \(sample.committed)").foregroundStyle(.red)
                            }
                            Spacer()
                            if session == nil {
                                Text(sample.source == .picked ? "сонгосон" : "дахин бичсэн")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(sample.candidates.map(\.word).joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("\(sample.points.count) цэг · \(sample.duration, format: .number.precision(.fractionLength(2))) с")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .navigationTitle(session == nil ? "Засварууд" : "Бичлэг")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let store {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: store.samplesURL(for: session?.id)) {
                        Label("Хуваалцах", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .onAppear { samples = store?.samples(in: session?.id) ?? [] }
    }
}

#Preview {
    NavigationStack { SwipePlaygroundView() }
        .environmentObject(AppModel())
}
