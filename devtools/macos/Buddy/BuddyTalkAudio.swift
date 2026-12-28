import AVFoundation
import Speech

// The sound of talking back and forth (BuddyTalk.swift has the rules). The microphone and the loudspeaker are the ones of a
// voice call (CallAudio), which takes the buddy's own voice out of what it hears.

/// The microphone and the loudspeaker. A trial puts recorded sound here instead.
protocol TalkSound: AnyObject {
    /// 20 ms of 16 kHz sound, on any thread.
    var onVoice: @Sendable ([Int16]) -> Void { get set }
    var onBroken: @Sendable () -> Void { get set }
    func start()
    /// The microphone is let go at once.
    func stop()
    /// 48 kHz. Only a little ahead of time, or the oldest is lost.
    func play(_ s: [Int16])
    func hush()
}
extension CallAudio: TalkSound {}

/// Turns one sentence into words. A trial may put prepared words here instead.
@MainActor protocol TalkScribe: AnyObject {
    /// Words so far; the final words ("" when there are none); it stopped by itself without any.
    var onHeard: (String) -> Void { get set }
    var onWords: (String) -> Void { get set }
    func begin(_ before: [[Int16]])
    func take(_ piece: [Int16])
    /// The sentence is over: the final words are wanted.
    func settle()
    func drop()
}

/// macOS's speech recognition, one request for each sentence: nothing is sent while nobody speaks.
@MainActor final class AppleScribe: TalkScribe {
    var onHeard: (String) -> Void = { _ in }, onWords: (String) -> Void = { _ in }
    /// macOS refuses every sentence until this is put right.
    var onOff: () -> Void = {}
    private let recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?, turn = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: CallSound.rate, channels: 1)!

    init() { recognizer = SFSpeechRecognizer(locale: Locale(identifier: Lang.current == .vi ? "vi-VN" : "en-US")) }
    var available: Bool { recognizer?.isAvailable == true }
    /// False: the sound of each sentence goes to Apple.
    var here: Bool { recognizer?.supportsOnDeviceRecognition == true }

    func begin(_ before: [[Int16]]) {
        drop()
        guard let recognizer else { return }
        let r = SFSpeechAudioBufferRecognitionRequest(), mine = turn
        r.shouldReportPartialResults = true
        r.addsPunctuation = true
        r.taskHint = .dictation
        if here { r.requiresOnDeviceRecognition = true }
        request = r
        for p in before { take(p) }
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString, final = result?.isFinal ?? false, failed = error != nil, off = error.flatMap(VoiceFlow.Problem.init) == .dictationOff
            Task { @MainActor in
                guard let self, self.turn == mine else { return }
                if off { self.onOff() } else if let text, !final { self.onHeard(text) } else if final || failed { self.onWords(text ?? "") }
            }
        }
    }
    func take(_ piece: [Int16]) {
        guard let request, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(piece.count)), let to = b.floatChannelData?[0] else { return }
        b.frameLength = AVAudioFrameCount(piece.count)
        for (i, v) in piece.enumerated() { to[i] = Float(v) / 32768 }
        request.append(b)
    }
    func settle() { request?.endAudio() }
    func drop() { turn += 1; request?.endAudio(); task?.cancel(); request = nil; task = nil }
}

/// Makes the sound of one sentence: the voice kit for Vietnamese, else the macOS voice, as NowSpeaker does.
enum TalkVoice {
    static let times = 3, rate = CallSound.rate * Double(times)

    @MainActor static func make(_ text: String) async -> [Int16]? {
        let words = NowSpeaker.fit(NowSpeaker.plain(text))
        guard !words.isEmpty else { return nil }
        var lang = NowSpeaker.language(of: words)
        if Lang.current == .vi, lang != "en" { lang = "vi" }   // a few short words are easily taken for another language
        if lang.hasPrefix("vi"), let (data, r) = try? await URLSession.shared.data(for: NowSpeaker.request(words)), (r as? HTTPURLResponse)?.statusCode == 200, let s = wav(data) { return s }
        return Task.isCancelled ? nil : await mac(words, lang)
    }

    /// 16-bit WAV of any rate, as 48 kHz mono.
    static func wav(_ d: Data) -> [Int16]? {
        let b = [UInt8](d)
        func n(_ at: Int, _ size: Int) -> Int { (0..<size).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) } }
        guard b.count > 44, d.prefix(4) == Data("RIFF".utf8) else { return nil }
        var at = 12, channels = 1, from = 0.0
        while at + 8 <= b.count {
            let name = String(decoding: b[at..<at + 4], as: UTF8.self), size = n(at + 4, 4), body = at + 8
            if name == "fmt ", body + 16 <= b.count {
                guard n(body, 2) == 1 || n(body, 2) == 0xFFFE, n(body + 14, 2) == 16 else { return nil }
                channels = max(1, n(body + 2, 2)); from = Double(n(body + 4, 4))
            } else if name == "data" {
                let end = min(b.count, body + size), step = channels * 2
                guard from > 0, end - body >= step else { return nil }
                return stretch(stride(from: body, to: end - step + 1, by: step).map { Int16(bitPattern: UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8) }, from)
            }
            at = body + size + size % 2
        }
        return nil
    }

    private static func stretch(_ s: [Int16], _ from: Double) -> [Int16] {
        guard from != rate, s.count > 1 else { return s }
        return (0..<Int(Double(s.count) * rate / from)).map { i in
            let x = Double(i) * from / rate, k = min(Int(x), s.count - 2), part = min(1, x - Double(k))
            return Int16(Double(s[k]) * (1 - part) + Double(s[k + 1]) * part)
        }
    }

    @MainActor private static func mac(_ words: String, _ lang: String) async -> [Int16]? {
        let synth = AVSpeechSynthesizer(), u = AVSpeechUtterance(string: words), got = Pieces()
        u.voice = AVSpeechSynthesisVoice(language: lang) ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        let out: [Int16] = await withCheckedContinuation { c in
            synth.write(u) { b in
                guard let p = b as? AVAudioPCMBuffer, p.frameLength > 0 else { return got.finish(c) }
                got.add(p)
            }
        }
        _ = synth   // kept until it has finished
        return out.isEmpty ? nil : stretch(out, got.rate)
    }
    private final class Pieces: @unchecked Sendable {
        var all: [Int16] = [], rate = 22_050.0, over = false
        func add(_ p: AVAudioPCMBuffer) {
            rate = p.format.sampleRate
            let n = Int(p.frameLength)
            if let f = p.floatChannelData?[0] { all += (0..<n).map { Int16(max(-1, min(1, f[$0])) * 32767) } }
            else if let i = p.int16ChannelData?[0] { all += UnsafeBufferPointer(start: i, count: n) }
        }
        func finish(_ c: CheckedContinuation<[Int16], Never>) { if !over { over = true; c.resume(returning: all) } }
    }
}

/// Plays sentences one after another, about 120 ms ahead, so that stopping is heard at once.
final class TalkMouth: @unchecked Sendable {
    /// Loudness 0…1 of what is playing, and the sentence it belongs to. On the mouth's own thread.
    var onLevel: @Sendable (Double) -> Void = { _ in }
    var onSentence: @Sendable (Int) -> Void = { _ in }
    /// Everything up to this sentence has been heard, and its echo is gone.
    var onQuiet: @Sendable (Int) -> Void = { _ in }

    private let q = DispatchQueue(label: "talk.mouth", qos: .userInteractive), sound: TalkSound
    private var line: [(id: Int, s: [Int16])] = [], at = 0, clock: DispatchSourceTimer?, sent = 0.0, since = 0.0, latest = 0
    private static let piece = Int(TalkVoice.rate / 50), ahead = 0.12

    init(_ sound: TalkSound) { self.sound = sound }

    func say(_ s: [Int16], id: Int) { q.async { [self] in line.append((id, s)); if clock == nil { begin() } } }
    func hush() { q.async { [self] in end(); line = []; at = 0; sound.hush() } }

    private func begin() {
        since = ProcessInfo.processInfo.systemUptime; sent = 0
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: q)
        t.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.pump() }
        clock = t; t.resume()
    }
    private func end() { clock?.cancel(); clock = nil; onLevel(0) }

    private func pump() {
        let now = ProcessInfo.processInfo.systemUptime - since
        while sent < now + Self.ahead {
            guard let first = line.first else {
                if now >= sent + 0.2 { end(); onQuiet(latest) }
                return
            }
            // The next sentence was late: it starts now, not in the past.
            if at == 0 { sent = max(sent, now); latest = first.id; onSentence(first.id) }
            let part = Array(first.s[at..<min(at + Self.piece, first.s.count)])
            sound.play(part); onLevel(CallSound.level(part))
            at += part.count; sent += Double(part.count) / TalkVoice.rate
            if at >= first.s.count { line.removeFirst(); at = 0 }
        }
    }
}
