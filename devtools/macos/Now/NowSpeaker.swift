import AVFoundation
import AppKit
import NaturalLanguage

/// Reads text aloud. Vietnamese goes to the voice kit (archi-tts-lite, run by the NOW server at /api/tts/speak) when
/// it is downloaded; other languages, and Vietnamese before the kit is there or when the server is off, use the
/// macOS voice for the text's language. One sound at a time: a new one, or `stop()`, ends the one playing.
@MainActor
final class NowSpeaker: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = NowSpeaker()
    /// Posted when a sound starts or ends, so buttons that show "playing" can repaint.
    static let changed = Notification.Name("NowSpeaker.changed")
    enum Via: String { case kit, mac }

    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var task: URLSessionDataTask?
    private var turn = 0
    private var finished: ((Result<Via, SpeakFailure>) -> Void)?
    /// Who asked for the sound now playing (or being made); nil when quiet.
    private(set) var owner: String?

    struct SpeakFailure: Error { let message: String }

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Plays `text`, or stops it when `owner` is already playing (a speaker button pressed twice).
    func toggle(_ text: String, owner: String, voice: String? = nil, language: String? = nil) {
        if self.owner == owner { stop(); return }
        speak(text, owner: owner, voice: voice, language: language)
    }

    /// `kitOnly`: report a missing or failing kit instead of reading with the macOS voice (the Settings test).
    func speak(_ text: String, owner: String, voice: String? = nil, language: String? = nil, kitOnly: Bool = false,
               done: ((Result<Via, SpeakFailure>) -> Void)? = nil) {
        stop()
        let words = Self.fit(Self.plain(text))
        guard !words.isEmpty else { done?(.failure(SpeakFailure(message: L("Nothing to read.", "Không có gì để đọc.")))); return }
        turn += 1
        let mine = turn
        self.owner = owner
        finished = done
        NotificationCenter.default.post(name: Self.changed, object: self)
        let lang = language ?? Self.language(of: words)
        guard lang.hasPrefix("vi") || kitOnly else { return mac(words, lang) }

        task = URLSession.shared.dataTask(with: Self.request(words, voice: voice)) { data, response, error in
            let http = response as? HTTPURLResponse
            let isWav = http?.statusCode == 200 && (http?.value(forHTTPHeaderField: "Content-Type") ?? "").hasPrefix("audio/")
            let message = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            Task { @MainActor in
                guard mine == self.turn else { return }   // stopped, or another sound took over
                self.task = nil
                if isWav, let data, let p = try? AVAudioPlayer(data: data) {
                    self.player = p
                    p.delegate = self
                    p.play()
                    return
                }
                if (error as? URLError)?.code == .cancelled { return }
                if kitOnly {
                    self.end(.failure(SpeakFailure(message: message ?? L("The NOW server is not answering.", "NOW server không trả lời."))))
                } else {
                    self.mac(words, lang)
                }
            }
        }
        task?.resume()
    }

    /// Asks the voice kit for `words` as a WAV.
    nonisolated static func request(_ words: String, voice: String? = nil) -> URLRequest {
        var req = URLRequest(url: URL(string: NowClient.base + "/api/tts/speak")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 180   // a long answer: about a quarter of its reading time, plus the first start
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["text": words]
        if let voice, !voice.isEmpty { body["voice"] = voice }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return req
    }

    func stop() {
        turn += 1
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        if owner != nil {
            owner = nil
            NotificationCenter.default.post(name: Self.changed, object: self)
        }
        finished = nil
    }

    private func mac(_ words: String, _ lang: String) {
        let u = AVSpeechUtterance(string: words)
        u.voice = AVSpeechSynthesisVoice(language: lang) ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        synth.speak(u)
    }

    private func end(_ result: Result<Via, SpeakFailure>) {
        let done = finished
        finished = nil
        player = nil
        owner = nil
        NotificationCenter.default.post(name: Self.changed, object: self)
        done?(result)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in if self.player === player { self.end(.success(.kit)) } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if self.owner != nil, self.player == nil, self.task == nil { self.end(.success(.mac)) } }
    }

    // MARK: Text

    /// "vi", "en"…, from the words themselves; Vietnamese when unsure and the text has Vietnamese letters.
    nonisolated static func language(of text: String) -> String {
        let r = NLLanguageRecognizer()
        r.processString(String(text.prefix(800)))
        if let l = r.dominantLanguage { return l.rawValue }
        return text.range(of: "[ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệịỉĩọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]", options: [.regularExpression, .caseInsensitive]) != nil ? "vi" : "en"
    }

    /// Markdown as it would be said: no code blocks, marks, link targets or table rules.
    nonisolated static func plain(_ md: String) -> String {
        var s = md
        let rules: [(String, String)] = [
            ("```[\\s\\S]*?(```|$)", " "),                 // code blocks are not read
            ("!?\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),          // [text](url) → text
            ("https?://\\S+", ""),                          // bare addresses
            ("`([^`]*)`", "$1"),
            ("(?m)^\\s{0,3}(#{1,6}|>|[-*+]|\\d+[.)])\\s+", ""),
            ("(?m)^\\s*\\|?[-:| ]{3,}\\|?\\s*$", ""),         // table rules
            ("(?m)^[ \\t]*\\|[ \\t]*|[ \\t]*\\|[ \\t]*$", ""),  // a row's outer bars
            ("[ \\t]*\\|[ \\t]*", ", "),                   // cells: a pause between them
            ("(\\*\\*|__|\\*|_|~~)(\\S[^\\n]*?\\S|\\S)\\1", "$2"),
            ("[ \\t]+", " "),
            ("(?m)^ $", ""),
            ("\\n{2,}", "\n"),
        ]
        for (pattern, with) in rules {
            s = s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// At most 4,000 characters (the voice takes 4,096), cut after a sentence when one ends in the last quarter.
    nonisolated static func fit(_ text: String, max: Int = 4000) -> String {
        guard text.count > max else { return text }
        let chars = Array(text.prefix(max + 1))
        var i = max - 1
        while i > max * 3 / 4 {
            if ".!?…".contains(chars[i]), chars[i + 1].isWhitespace { return String(chars[...i]) }
            i -= 1
        }
        return String(chars[..<max])
    }
}
