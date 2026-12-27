import AVFoundation
import AppKit
import Speech

// Talking instead of typing: the mic button in the chat (click to start, click to stop) and a key held down anywhere.
// The words land in the text box; nothing is sent until the person presses Return. (Talking back and forth, where each
// sentence is sent by itself, is BuddyTalk.swift.) Permissions are asked for on the
// first press, never at launch.

/// The rules, without a microphone: what each press, permission and recognition result leads to.
struct VoiceFlow: Equatable {
    enum State: Equatable { case idle, asking, listening, finishing, failed(Problem) }
    enum Problem: Equatable {
        case noMic, noSpeech, unavailable, heardNothing, broke
        /// Dictation is off in macOS, which then refuses every sentence although the app has the permission.
        case dictationOff

        /// What macOS says when it refuses, if it is something the person can put right.
        init?(_ e: Error) {
            let e = e as NSError
            guard e.domain == "kLSRErrorDomain", e.code == 201 else { return nil }
            self = .dictationOff
        }
    }
    enum Event: Equatable { case press, release, allowed, refused(Problem), heard(String), done(String), broke }
    enum Effect: Equatable { case ask, start, stop, put(String) }

    private(set) var state = State.idle
    /// What was heard so far.
    private(set) var words = ""
    /// The key or the button is still down (for the button: it was pressed once and not again).
    private(set) var held = false

    var listening: Bool { state == .listening || state == .finishing }

    mutating func on(_ e: Event) -> [Effect] {
        switch (e, state) {
        case (.press, .idle), (.press, .failed):
            held = true; words = ""; state = .asking
            return [.ask]
        case (.press, .listening), (.release, .listening):   // a second click on the button ends it, like letting go of the key
            held = false; state = .finishing
            return [.stop]
        case (.press, _): return []
        case (.release, .asking):
            // Let go while macOS was still asking: nothing starts once it answers.
            held = false
            return []
        case (.release, _): held = false; return []
        case (.allowed, .asking):
            guard held else { state = .idle; return [] }
            state = .listening
            return [.start]
        case (.refused(let p), .asking):
            held = false; state = .failed(p)
            return []
        case (.refused(let p), .listening), (.refused(let p), .finishing):
            held = false; state = .failed(p)
            return [.stop]
        case (.heard(let t), .listening), (.heard(let t), .finishing):
            words = t
            return [.put(t)]
        case (.done(let t), .listening), (.done(let t), .finishing):
            if !t.isEmpty { words = t }
            held = false
            state = words.isEmpty ? .failed(.heardNothing) : .idle
            return words.isEmpty ? [.stop] : [.stop, .put(words)]
        case (.broke, .listening), (.broke, .finishing), (.broke, .asking):
            held = false; state = words.isEmpty ? .failed(.broke) : .idle
            return words.isEmpty ? [.stop] : [.stop, .put(words)]
        default: return []
        }
    }

    static func says(_ p: Problem) -> String {
        switch p {
        case .noMic: L("Dev Buddy may not use the microphone. Allow it in System Settings › Privacy & Security › Microphone.", "Dev Buddy chưa được dùng micro. Cho phép trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Micro.")
        case .noSpeech: L("Dev Buddy may not use speech recognition. Allow it in System Settings › Privacy & Security › Speech Recognition.", "Dev Buddy chưa được dùng nhận dạng giọng nói. Cho phép trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Nhận dạng giọng nói.")
        case .unavailable: L("Speech recognition for this language is not available right now.", "Nhận dạng giọng nói cho ngôn ngữ này đang không dùng được.")
        case .dictationOff: L("Dictation is off in macOS, so I cannot hear words. Turn it on in System Settings › Keyboard › Dictation, then try again.", "macOS đang tắt Đọc chính tả nên tôi không nghe ra chữ. Bật trong Cài đặt hệ thống › Bàn phím › Đọc chính tả, rồi thử lại.")
        case .heardNothing: L("I heard nothing. Hold the key, or click the mic, and speak.", "Tôi chưa nghe thấy gì. Giữ phím, hoặc bấm micro, rồi nói.")
        case .broke: L("Listening stopped by itself. Try again.", "Đang nghe thì bị ngắt. Thử lại nhé.")
        }
    }
    /// The page in System Settings that fixes it, if one does.
    static func settings(_ p: Problem) -> URL? {
        switch p {
        case .noMic: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .noSpeech: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        case .dictationOff: URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation")
        default: nil
        }
    }
    /// At most this long in one go: a key that stays down by accident does not keep the microphone open.
    static let longest: Double = 60
}

/// The microphone and the recognizer around `VoiceFlow`.
@MainActor final class BuddyVoice: ObservableObject {
    @Published private(set) var flow = VoiceFlow()
    /// Recognized on this Mac; false: the sound goes to Apple. nil until the first time.
    @Published private(set) var local: Bool?
    /// The hold-to-talk key, as it is written in the hint. nil: another app holds it.
    @Published var key: String?
    /// The words heard so far, for the text box.
    var onText: (String) -> Void = { _ in }
    var onStart: () -> Void = {}
    /// Asks macOS (Permissions.allowed). Set by the chat; until then nothing is allowed.
    var allowed: (PermKind, @escaping @MainActor (Bool) -> Void) -> Void = { _, done in done(false) }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var limit: Task<Void, Never>?, late: Task<Void, Never>?

    /// Pictures and trials draw a state without touching the microphone.
    init(flow: VoiceFlow = VoiceFlow(), local: Bool? = nil, key: String? = nil) { self.flow = flow; self.local = local; self.key = key }

    func press() { if flow.state == .idle || isFailed { onStart() }; send(.press) }
    func release() { send(.release) }
    func toggle() { flow.listening ? release() : press() }
    func clear() { if isFailed { flow = VoiceFlow() } }
    private var isFailed: Bool { if case .failed = flow.state { true } else { false } }

    private func send(_ e: VoiceFlow.Event) {
        for effect in flow.on(e) {
            switch effect {
            case .ask: ask()
            case .start: start()
            case .stop: stop()
            case .put(let t): onText(t)
            }
        }
    }

    // MARK: Permissions: asked for here, on the first press

    private func ask() {
        let r = SFSpeechRecognizer(locale: Locale(identifier: Lang.current == .vi ? "vi-VN" : "en-US"))
        recognizer = r
        guard let r, r.isAvailable else { return send(.refused(.unavailable)) }
        local = r.supportsOnDeviceRecognition   // said before any sound flows
        allowed(.microphone) { [weak self] ok in
            guard let self else { return }
            guard ok else { return self.send(.refused(.noMic)) }
            self.allowed(.speech) { ok in self.send(ok ? .allowed : .refused(.noSpeech)) }
        }
    }

    // MARK: Listening

    private func start() {
        guard let r = recognizer else { return send(.broke) }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        local = r.supportsOnDeviceRecognition
        if r.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { return send(.refused(.noMic)) }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak req] buffer, _ in req?.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); return send(.broke) }
        request = req
        task = r.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString, final = result?.isFinal ?? false, failed = error != nil, problem = error.flatMap(VoiceFlow.Problem.init)
            Task { @MainActor in
                guard let self else { return }
                if let problem { self.send(.refused(problem)) } else if let text, final { self.send(.done(text)) } else if let text { self.send(.heard(text)) } else if failed { self.send(.broke) }
            }
        }
        limit?.cancel()
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(VoiceFlow.longest))
            if !Task.isCancelled { self?.release() }
        }
    }

    private func stop() {
        limit?.cancel(); limit = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        if flow.state == .finishing {
            // The last words come a moment after the sound ends; past two seconds, what was heard is the answer.
            late?.cancel()
            late = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, self.flow.state == .finishing else { return }
                self.send(.done(""))
            }
        } else {
            late?.cancel(); late = nil
            task?.cancel(); task = nil; request = nil
        }
    }

    /// The window closed or the buddy went away: the microphone is let go at once.
    func shutDown() {
        if flow.listening || flow.state == .asking { flow = VoiceFlow(); stop() }
        late?.cancel(); task?.cancel(); task = nil; request = nil
    }
}
