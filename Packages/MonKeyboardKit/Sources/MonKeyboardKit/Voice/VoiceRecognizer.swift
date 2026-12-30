#if canImport(UIKit) && canImport(WebKit)
import os
import UIKit
import WebKit

/// Mongolian speech to text, on the phone, from inside the keyboard.
///
/// iOS gives a keyboard extension no working microphone of its own, and little
/// memory. A web view solves both: WebKit holds the microphone and runs the
/// recogniser (tinyasr, `Resources/voice.html`) in its own process, and only
/// text comes back here. The page and the model come from the app's bundle
/// through a private URL scheme; nothing is fetched from anywhere else.
@MainActor
public final class VoiceRecognizer: NSObject {

    public enum State: Equatable, Sendable {
        case idle
        /// Asked for the microphone, not hearing yet.
        case starting
        case listening
        /// The microphone is off; the last words are on their way.
        case finishing
    }

    public private(set) var state = State.idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((State) -> Void)?
    public var onUpdate: ((VoiceTranscript.Update) -> Void)?
    public var onFailure: ((String) -> Void)?
    /// Timings and memory, for the touch-diagnostics overlay.
    public var onDebug: ((String) -> Void)?

    /// Tap when silent mode keeps the tones quiet.
    public var playsHaptics: Bool {
        get { feedback.playsHaptics }
        set { feedback.playsHaptics = newValue }
    }

    /// Whether this build carries the model (`tools/voice/fetch.sh`).
    public nonisolated static var isBundled: Bool { VoiceFiles.names.allSatisfy { VoiceFiles.url($0) != nil } }

    /// Whether it can listen: the model is here and the user has allowed the
    /// microphone. Until then there is no microphone key; the app does the asking.
    public static var isAvailable: Bool { isBundled && VoicePermission.isAllowed() }

    private weak var host: UIView?
    private var webView: WKWebView?
    private var pageIsReady = false
    /// The starting tone is over. The microphone waits for it, so that the
    /// tone is neither recorded nor silenced by the recording.
    private var toneIsOver = false
    private var attempt = 0
    private let feedback = DictationFeedback()
    /// Tone and tap. Tests put their own here.
    lazy var play: (DictationFeedback.Cue, @escaping @MainActor () -> Void) -> Void = { [feedback] in
        feedback.play($0, then: $1)
    }
    private var transcript = VoiceTranscript()
    private var heartbeat: Timer?
    private var startedAt: CFTimeInterval = 0

    /// `host` must be on screen: WebKit slows down a page that isn't.
    public init(host: UIView) {
        self.host = host
    }

    public func start() {
        guard state == .idle else { return }
        transcript = VoiceTranscript()
        startedAt = CACurrentMediaTime()
        attempt += 1
        let mine = attempt
        toneIsOver = false
        state = .starting
        openPage()
        play(.begin) { [weak self] in
            guard let self, self.attempt == mine else { return }
            self.toneIsOver = true
            self.listenIfReady()
        }
    }

    /// Stop listening and wait for the last words; `state` then turns idle.
    public func stop() {
        switch state {
        case .starting: cancel()
        case .listening:
            state = .finishing
            run("stop()") { [play] in play(.end) {} }
        case .idle, .finishing: break
        }
    }

    /// Stop at once; nothing more is reported.
    public func cancel() {
        guard state != .idle else { return }
        run("cancel()") { [play] in play(.end) {} }
        finish()
    }

    /// Give back the memory, about 100 MB of it in WebKit's process.
    public func unload() {
        cancel()
        webView?.configuration.userContentController.removeAllScriptMessageHandlers()
        webView?.removeFromSuperview()
        webView = nil
        pageIsReady = false
    }

    // MARK: - The page

    private func openPage() {
        guard webView == nil, let host else { return }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.setURLSchemeHandler(VoiceFiles(), forURLScheme: VoiceFiles.scheme)
        configuration.userContentController.add(WeakMessageHandler(self), name: "voice")
        // In the window and not quite invisible, or WebKit treats it as hidden.
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        view.uiDelegate = self
        view.navigationDelegate = self
        host.insertSubview(view, at: 0)
        webView = view
        view.load(URLRequest(url: VoiceFiles.page))
    }

    /// `then` runs once the script has: after stop(), the microphone is off.
    private func run(_ script: String, then: (@MainActor () -> Void)? = nil) {
        guard let webView else { then?(); return }
        webView.evaluateJavaScript(script + "; undefined") { _, _ in then?() }
    }

    private func listenIfReady() {
        guard state == .starting, pageIsReady, toneIsOver else { return }
        run("start()")
        heartbeat?.invalidate()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.run("beat()") }
        }
    }

    private func finish() {
        heartbeat?.invalidate()
        heartbeat = nil
        state = .idle
    }

    private func fail(_ reason: String) {
        debug("failed: \(reason)")
        guard state != .idle else { return }
        finish()
        play(.failure) {}
        onFailure?(reason)
    }

    private static let log = Logger(subsystem: "com.oneline.mongolian", category: "voice")

    /// Timings and states only, never what was said.
    private func debug(_ line: String) {
        let elapsed = Int((CACurrentMediaTime() - startedAt) * 1000)
        let entry = "VOICE +\(elapsed)ms \(line) · \(MemoryFootprint.megabytes) MB"
        Self.log.info("\(entry, privacy: .public)")
        onDebug?(entry)
    }

    fileprivate func received(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "ready":
            pageIsReady = true
            debug("page, secure \(message["secure"] ?? "?"), mic \(message["microphone"] ?? "?")")
            listenIfReady()
        case "listening":
            debug("listening")
            if state == .starting { state = .listening }
        case "loaded":
            debug("model in \(message["ms"] ?? "?") ms, \(message["mb"] ?? "?") MB in WebKit")
        case "text":
            guard state == .listening || state == .finishing,
                  let json = message["json"] as? String, let update = transcript.apply(json) else { return }
            onUpdate?(update)
        case "stopped":
            debug("heard \(message["heard"] ?? "?") ms in \(message["spent"] ?? "?") ms")
            if state == .listening { play(.end) {} } // the page stopped by itself
            if state == .finishing || state == .listening { finish() }
        case "error":
            fail(message["text"] as? String ?? "?")
        default:
            break
        }
    }

    /// For tests: recognise 16 kHz mono samples instead of the microphone.
    func recognize(samples: [Float]) {
        guard state == .idle, pageIsReady else { return }
        transcript = VoiceTranscript()
        startedAt = CACurrentMediaTime()
        state = .listening
        let base64 = samples.withUnsafeBytes { Data($0) }.base64EncodedString()
        run("hearSamples('\(base64)').catch(e => fail(e.message))")
    }

    /// For tests: a microphone that is on, and a keyboard that has gone quiet.
    func listenWithoutHeartbeat() {
        state = .listening
        run("microphone = { stream: { getTracks: () => [] }, context: { close() {} } }; beat()")
    }

    /// For tests: load the page without listening.
    func prepare() { openPage() }
    var isReady: Bool { pageIsReady }
}

extension VoiceRecognizer: WKUIDelegate, WKNavigationDelegate {
    /// The app has asked for the microphone already; the page need not again.
    public func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone && origin.protocol == VoiceFiles.scheme ? .grant : .deny)
    }

    public func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(action.request.url?.scheme == VoiceFiles.scheme ? .allow : .cancel)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        fail(error.localizedDescription)
    }

    public func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        fail(error.localizedDescription)
    }

    /// iOS took WebKit's process, usually for its memory. The next start opens
    /// a new one.
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        fail("WebKit's process ended")
        unload()
    }
}

/// The content controller keeps its handler, which would keep the recogniser.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: VoiceRecognizer?
    init(_ target: VoiceRecognizer) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.received(message.body)
    }
}

/// Serves the page and the model to the web view, from the app's bundle. The
/// files are mapped, not read, and go out one part per request, so a 41 MB
/// model never counts against the keyboard's memory.
private final class VoiceFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "monkeyboard-voice"
    static let page = URL(string: "\(scheme)://app/voice.html")!
    nonisolated static let names = ["mn.tzf", "silero_vad.onnx", "tinyasr.wasm", "tinyasr-relaxed.wasm"]
    private static let partSize = 2 << 20
    private var open: [String: Data] = [:]

    nonisolated static func url(_ name: String) -> URL? {
        if name == "voice.html" { return Bundle.module.url(forResource: "voice", withExtension: "html") }
        guard names.contains(name) else { return nil }
        let file = name as NSString
        return SharedData.url("Voice/" + file.deletingPathExtension, file.pathExtension)
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let whole = contents(of: url.lastPathComponent) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let part = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "part" }?.value.flatMap { Int($0) }
        let from = min((part ?? 0) * Self.partSize, whole.count)
        let to = part == nil ? whole.count : min(from + Self.partSize, whole.count)
        let type = url.pathExtension == "html" ? "text/html" : "application/octet-stream"
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": type, "Content-Length": String(to - from), "Access-Control-Allow-Origin": "*",
        ])!)
        task.didReceive(whole.subdata(in: from..<to))
        task.didFinish()
        if from == whole.count { open[url.lastPathComponent] = nil } // the last part has gone
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    private func contents(of name: String) -> Data? {
        if let data = open[name] { return data }
        guard let url = Self.url(name), let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        open[name] = data
        return data
    }
}

/// What iOS counts against this process's memory limit.
enum MemoryFootprint {
    static var megabytes: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint >> 20) : 0
    }
}
#endif
