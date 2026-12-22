import SwiftUI
import MonKeyboardKit

/// The swipe playground: an example sentence to swipe, word by word, with the
/// real keyboard extension typing into a real text field. Every swipe the
/// keyboard commits while a session runs is stored with the word it was
/// supposed to be — see `SwipeRecordingStore` for the handshake and
/// `swipe-bench` for what the recordings are for.
@MainActor
final class SwipePlaygroundModel: ObservableObject {
    let store = SwipeRecordingStore.shared()
    let prompts = SwipePromptStore()

    @Published var promptIndex = 0
    @Published var text = ""
    @Published private(set) var session: SwipeSession?
    @Published private(set) var sessions: [SwipeSession] = []
    @Published private(set) var sampleCounts: [UUID: (total: Int, correct: Int)] = [:]
    @Published private(set) var correctionCount = 0
    /// The session that just ended, for the summary card.
    @Published private(set) var finished: (session: SwipeSession, samples: [SwipeSample])?

    var promptCount: Int { prompts.prompts.count }
    var prompt: String {
        let list = prompts.prompts
        guard !list.isEmpty else { return "" }
        return list[min(max(promptIndex, 0), list.count - 1)]
    }
    var targets: [String] { SwipeSession.words(of: prompt) }
    var isRecording: Bool { session != nil }
    var hasPrevious: Bool { promptIndex > 0 }
    var hasNext: Bool { promptIndex + 1 < promptCount }

    /// Every word in the field, the trailing one included. A swipe writes its
    /// word with the space still owed, so "finished means followed by a
    /// space" left the target one word behind after every swipe (build 109).
    /// Counting the trailing word means the highlight moves on as soon as a
    /// word lands, which is right for swipes and only slightly early for a
    /// word being tapped out letter by letter.
    var committedWords: [String] {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map { SwipeSession.normalize(String($0)) }
            .filter { !$0.isEmpty }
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
        // Start on a sentence the user has not done yet, by count of sessions.
        reload()
        promptIndex = promptCount == 0 ? 0 : sessions.count % promptCount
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
        guard let store, !isRecording, !targets.isEmpty else { return }
        let session = SwipeSession(prompt: prompt)
        store.save(session)
        self.session = session
        finished = nil
        text = ""
        publishTarget()
        // Keep the prompt alive through a pause to think, but only so long:
        // in Split View the app stays in front while the user types in
        // another one. A suspended or killed app stops renewing by itself.
        lastChange = Date()
        renewal = Timer.scheduledTimer(
            withTimeInterval: SwipeRecordingStore.promptLifetime / 4, repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording,
                      Date().timeIntervalSince(self.lastChange) < Self.longestPause else { return }
                self.publishTarget()
            }
        }
    }

    private static let longestPause: TimeInterval = 300
    private var lastChange = Date()
    private var renewal: Timer?

    private func endRenewal() {
        renewal?.invalidate()
        renewal = nil
    }

    /// Called on every text change while recording: tell the keyboard which
    /// word comes next. The session itself ends only when the field loses
    /// focus or the stop button is pressed — nothing is inferred from the
    /// text, so a half-typed last word cannot end it and an extra swipe past
    /// the end is simply not labelled.
    func textChanged() {
        guard isRecording else { return }
        lastChange = Date()
        publishTarget()
    }

    func stop() {
        guard var session, let store else { return }
        endRenewal()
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
        endRenewal()
        SwipeRecordingStore.setActivePrompt(nil, in: AppGroup.sharedDefaults)
        self.session = nil
        store.delete(sessionID: session.id)
        text = ""
        reload()
    }

    func select(prompt index: Int) {
        guard !isRecording, prompts.prompts.indices.contains(index) else { return }
        promptIndex = index
        finished = nil
        text = ""
    }

    func nextPrompt() {
        guard hasNext else { return }
        select(prompt: promptIndex + 1)
    }

    func previousPrompt() {
        guard hasPrevious else { return }
        select(prompt: promptIndex - 1)
    }

    /// The list changed under us (an edit or a delete): keep the index valid.
    func promptsChanged() {
        if promptIndex >= promptCount { promptIndex = max(0, promptCount - 1) }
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
        // Past the last word there is nothing to label: withdraw the prompt
        // rather than tag stray swipes with the final word. Deleting back
        // re-publishes it.
        let prompt: SwipeRecordingStore.ActivePrompt? = index < targets.count
            ? .init(sessionID: session.id, target: targets[index]) : nil
        SwipeRecordingStore.setActivePrompt(prompt, in: AppGroup.sharedDefaults)
    }
}

struct SwipePlaygroundView: View {
    @StateObject private var model = SwipePlaygroundModel()
    @EnvironmentObject private var appModel: AppModel
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingPrompts = false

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
            // sentence, then the field.
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        // A Button, not a NavigationLink: inside a List row a
                        // link also draws the cell's own disclosure chevron.
                        Button {
                            showingPrompts = true
                        } label: {
                            HStack(spacing: 4) {
                                Text("Жишээ өгүүлбэр \(model.promptIndex + 1)/\(model.promptCount)")
                                    .font(.headline)
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isRecording)
                        Spacer(minLength: 8)
                        actions
                    }
                    // Fixed at the buttons' height, so the header never
                    // changes size as they change.
                    .frame(height: 36)
                    .animation(.snappy, value: model.isRecording)

                    paragraph
                        .font(.body)
                        .lineSpacing(4)
                        .contentShape(Rectangle())
                        .onTapGesture { focused = false } // tap outside the field ends the session

                    // A TextEditor, not a growing TextField: a fixed height
                    // that scrolls inside, so a long sentence never pushes
                    // the card around under the keyboard.
                    TextEditor(text: $model.text)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .scrollContentBackground(.hidden)
                        .frame(height: 118)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.fill.quaternary, in: .rect(cornerRadius: 14))
                        .overlay(alignment: .topLeading) {
                            if model.text.isEmpty {
                                Text(model.isRecording ? "Чирж бичнэ…" : "Энд товшоод бичлэг эхлүүлнэ…")
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                                    .allowsHitTesting(false)
                            }
                        }
                        .onChange(of: model.text) { _, _ in model.textChanged() }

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
                    Text("Тодруулсан үгийг чирж бичнэ. Буруу гарвал үргэлжлүүлж болно — зөв үг аль хэдийн тэмдэглэгдсэн. Устгаад дахин чирвэл бас бичлэг болно. Талбараас гарахад (эсвэл улаан товчоор) бичлэг дуусна.")
                } else {
                    Text("Талбарт товшоод (эсвэл улаан товчийг дараад) өгүүлбэрийг үг үгээр чирж бичнэ. Үг бүрийн чирэлт, гарын таамаг, зөв үг гурвуулаа хадгалагдана — зөвхөн энэ утсан дээр.")
                }
            }

            if let finished = model.finished {
                Section("Дүн") {
                    SessionSummaryRow(session: finished.session, samples: finished.samples)
                    if model.hasNext {
                        Button("Дараагийн өгүүлбэр", systemImage: "arrow.right.circle") { model.nextPrompt() }
                    }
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
                Text("Файлууд App Group доторх SwipeRecordings хавтаст .jsonl хэлбэрээр хадгалагдана. Дээрх хуваалцах товчоор бүгдийг нэг zip файлаар илгээнэ.")
            }
        }
        .navigationTitle("Чирэлтийн тохируулга")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showingPrompts) {
            SwipePromptsListView(model: model)
        }
        .toolbar {
            if let store = model.store, !store.exportURLs().isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    SwipeShareLink(store: store, contents: .everything)
                }
            }
        }
        // Focus is the session: gaining it (a tap in the field, or the record
        // button) starts one, losing it (tap outside, scroll, the stop button)
        // ends one. Cancel and stop drop focus first and then settle the
        // session themselves, so the focus change finds nothing left to stop.
        .onChange(of: focused) { _, isFocused in
            if isFocused {
                if !model.isRecording { model.start() }
            } else if model.isRecording {
                model.stop()
            }
        }
        .onChange(of: model.isRecording) { _, recording in
            if !recording { focused = false }
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear { model.reload(); appModel.refreshKeyboardStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.reload() }
            // The app may be killed in the background without another word, so
            // this is the last sure moment to stop labelling swipes.
            if phase == .background, model.isRecording { model.stop() }
        }
        .onDisappear {
            // Leaving the screen mid-session must not leave the keyboard
            // labelling everyday typing with a stale prompt.
            if model.isRecording { model.stop() }
        }
    }

    /// Previous / next sentence and record while idle; cancel and stop while
    /// recording. One Liquid Glass capsule holding icon buttons, as on the
    /// home screen.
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
                if model.hasPrevious {
                    Button("Өмнөх", systemImage: "chevron.left") { model.previousPrompt() }
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                }
                if model.hasNext {
                    Button("Дараагийнх", systemImage: "chevron.right") { model.nextPrompt() }
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                }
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

    /// The sentence as one wrapping text, each word coloured by its state.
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
                    // the field below, and inlining it here made a sentence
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

/// The example sentences: pick one, reorder, add, edit, delete.
struct SwipePromptsListView: View {
    @ObservedObject var model: SwipePlaygroundModel
    @Environment(\.dismiss) private var dismiss
    @State private var editing: PromptEdit?
    @State private var editMode: EditMode = .inactive

    private struct PromptEdit: Identifiable {
        var id: Int { index ?? -1 }
        var index: Int?   // nil = new
        var text: String
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(model.prompts.prompts.enumerated()), id: \.offset) { index, prompt in
                    Button {
                        model.select(prompt: index)
                        dismiss()
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 24, alignment: .trailing)
                            Text(prompt)
                                .lineLimit(2)
                                .foregroundStyle(.primary)
                            Spacer()
                            if index == model.promptIndex {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            model.prompts.remove(at: IndexSet(integer: index))
                            model.promptsChanged()
                        } label: { Label("Устгах", systemImage: "trash") }
                        Button {
                            editing = PromptEdit(index: index, text: prompt)
                        } label: { Label("Засах", systemImage: "pencil") }
                        .tint(.orange)
                    }
                }
                .onDelete { offsets in
                    model.prompts.remove(at: offsets)
                    model.promptsChanged()
                }
                .onMove { source, destination in
                    model.prompts.move(from: source, to: destination)
                }
            } footer: {
                Text("\(model.promptCount) өгүүлбэр. Товшвол сонгоно; зүүн тийш шударвал засах, устгах.")
            }
            if model.prompts.isCustomized {
                Section {
                    Button("Анхны өгүүлбэрүүдийг сэргээх", systemImage: "arrow.counterclockwise") {
                        model.prompts.restoreDefaults()
                        model.promptsChanged()
                    }
                }
            }
        }
        .navigationTitle("Жишээ өгүүлбэрүүд")
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, $editMode)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // EditButton() is system-localised and the app has no
                // Mongolian bundle, so it would read "Edit".
                if editMode == .active {
                    Button("Болсон", systemImage: "checkmark") { withAnimation { editMode = .inactive } }
                        .labelStyle(.iconOnly)
                } else {
                    Button("Эрэмбэлэх", systemImage: "arrow.up.arrow.down") {
                        withAnimation { editMode = .active }
                    }
                    .labelStyle(.iconOnly)
                    Button("Нэмэх", systemImage: "plus") { editing = PromptEdit(index: nil, text: "") }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .sheet(item: $editing) { edit in
            SwipePromptEditorView(text: edit.text, isNew: edit.index == nil) { text in
                if let index = edit.index {
                    model.prompts.update(at: index, to: text)
                } else {
                    model.prompts.add(text)
                }
            }
        }
    }
}

/// Add or edit one sentence, with a warning for words the swipe decoder
/// cannot produce at all.
struct SwipePromptEditorView: View {
    @State var text: String
    let isNew: Bool
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private var unswipeable: [String] { SwipePromptStore.unswipeableWords(in: text) }
    private var wordCount: Int { SwipeSession.words(of: text).count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextEditor(text: $text)
                        .focused($focused)
                        .frame(minHeight: 140)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(wordCount) үг")
                        if !unswipeable.isEmpty {
                            Text("Чирэх толинд алга (гар хэзээ ч зөв таахгүй): "
                                 + unswipeable.joined(separator: ", "))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Шинэ өгүүлбэр" : "Өгүүлбэр засах")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Цуцлах", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Хадгалах", systemImage: "checkmark") {
                        save(text)
                        dismiss()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(wordCount == 0)
                }
            }
            .onAppear { focused = true }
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

/// Recordings as one zip, built when the share sheet asks for it so that it
/// holds whatever has been recorded by then.
struct SwipeBundle: Transferable {
    let store: SwipeRecordingStore
    let contents: SwipeRecordingStore.BundleContents

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .zip) { bundle in
            SentTransferredFile(try bundle.store.makeBundle(bundle.contents))
        }
    }
}

struct SwipeShareLink: View {
    let store: SwipeRecordingStore
    let contents: SwipeRecordingStore.BundleContents

    var body: some View {
        ShareLink(item: SwipeBundle(store: store, contents: contents),
                  preview: SharePreview("Чирэлтийн бичлэг")) {
            Label("Хуваалцах", systemImage: "square.and.arrow.up")
        }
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
                    SwipeShareLink(store: store, contents: session.map { .session($0.id) } ?? .corrections)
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
