// Talking with the buddy on its own (Buddy/BuddyTalk*.swift), with the app's real chat window, beside the installed app.
//   (nothing)      the chat window with the real microphone, to try it yourself
//   --turns        six turns with made-up speech in place of the microphone and known words in place of the recognizer;
//                  the model and the voice are real. Nothing is heard and no permission is asked.
//   --recognize    the same through macOS's speech recognition: asks for that permission, and sends the made-up speech to Apple
//   --pictures DIR every state of the screen, drawn into files
import AppKit
import SwiftUI

UserDefaults.standard.register(defaults: ["appLanguage": "vi", "buddy.theme": "warm", "buddy.character": "cat3d", "buddy.keepChat": false, "buddy.holidays": false,
                                          "buddy.provider": "cli:claude:claude-haiku-5-5", "buddy.model.local": "gemma-chat:latest"])
if let a = ProcessInfo.processInfo.environment["OMLX"] { UserDefaults.standard.register(defaults: [LocalAI.addressKey: a]) }
setvbuf(stdout, nil, _IOLBF, 0)

/// A microphone that hears a quiet room, what is put in it, and a little of what the buddy says (an echo not quite removed).
final class Recorded: TalkSound, @unchecked Sendable {
    var onVoice: @Sendable ([Int16]) -> Void = { _ in }, onBroken: @Sendable () -> Void = {}
    private let q = DispatchQueue(label: "recorded", qos: .userInteractive)
    private var clock: DispatchSourceTimer?, say: [Int16] = [], echo: [Int16] = []
    /// When the last loud sound of the made-up speech went in, and when the buddy's own voice was last played.
    private(set) var spoke = 0.0, played = 0.0, hushed = 0.0, open = false
    func start() {
        open = true
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: q); t.schedule(deadline: .now(), repeating: .milliseconds(20))
        t.setEventHandler { [self] in
            var p = (0..<320).map { _ in Int16.random(in: -90...90) }
            if !say.isEmpty { let n = min(320, say.count); for i in 0..<n { p[i] = say[i] }; say.removeFirst(n); if TalkEar.loudness(p) > 300 { spoke = ProcessInfo.processInfo.systemUptime } }
            let n = min(320, echo.count); for i in 0..<n { p[i] = Int16(clamping: Int(p[i]) + Int(echo[i]) / 25) }; echo.removeFirst(n)
            onVoice(p)
        }
        clock = t; t.resume()
    }
    func stop() { clock?.cancel(); clock = nil; open = false }
    func play(_ s: [Int16]) { q.async { [self] in played = ProcessInfo.processInfo.systemUptime; echo += stride(from: 0, to: s.count, by: 3).map { s[$0] } } }
    func hush() { q.async { [self] in hushed = ProcessInfo.processInfo.systemUptime; echo = [] } }
    func speak(_ s: [Int16]) { q.async { [self] in say = stride(from: 0, to: s.count, by: 3).map { s[$0] } } }
}
/// Writes down words it was given.
@MainActor final class Known: TalkScribe {
    var onHeard: (String) -> Void = { _ in }, onWords: (String) -> Void = { _ in }, words = ""
    private(set) var begun = 0
    func begin(_ before: [[Int16]]) { begun += 1; onHeard(words) }
    func take(_ piece: [Int16]) {}
    func settle() { let w = words; DispatchQueue.main.async { self.onWords(w) } }
    func drop() {}
}

@MainActor final class Trial: NSObject, NSApplicationDelegate {
    let chat = BuddyChat(), args = CommandLine.arguments
    var window: ChatPanel?, sound = Recorded(), known = Known(), laps: [TalkLap] = [], bad = 0

    func applicationDidFinishLaunching(_ n: Notification) {
        BuddyTheme.now = BuddySettings.theme
        chat.talking.onLap = { [weak self] l in self?.laps.append(l); print("  " + l.line) }
        if let i = args.firstIndex(of: "--pictures") { return pictures(URL(fileURLWithPath: args[i + 1])) }
        if args.contains("--turns") || args.contains("--recognize") { Task { await turns(real: args.contains("--recognize")) }; return }
        let w = ChatPanel(title: "Talk trial"), area = NSScreen.main!.visibleFrame
        w.appearance = BuddyTheme.now.appearance
        w.contentView = ChatHost(rootView: view { NSApp.terminate(nil) })
        w.onEscape = { [unowned self] in chat.aloud ? chat.talking.stop() : NSApp.terminate(nil) }
        w.setFrameOrigin(CGPoint(x: area.midX - 210, y: area.midY - 300))
        chat.shown = true; window = w
        w.makeKeyAndOrderFront(nil)
    }
    func view(_ close: @escaping () -> Void) -> some View {
        BuddyChatView(chat: chat, brief: BriefModel(), close: close, act: {}, dismiss: {}, options: {}, addKey: {}, models: {}, pick: { [unowned self] in chat.look = $0; BuddySettings.look = $0 })
    }

    // MARK: Turns

    func wait(_ s: Double, _ until: () -> Bool) async -> Bool {
        let end = ProcessInfo.processInfo.systemUptime + s
        while !until() { if ProcessInfo.processInfo.systemUptime > end { return false }; try? await Task.sleep(for: .milliseconds(10)) }
        return true
    }
    func check(_ ok: Bool, _ what: String) { print((ok ? "ok   " : "FAIL ") + what); if !ok { bad += 1 } }

    func turns(real: Bool) async {
        let t = chat.talking, asks = ["Tối nay ăn gì cho nhẹ bụng?", "Giải thích RAM là gì cho người không rành máy.", "Còn ổ cứng thì khác gì?", "Làm sao để ngủ ngon hơn?", "Thủ đô của nước Úc là gì?", "Kể cho tôi một chuyện vui ngắn."]
        t.makeSound = { [unowned self] in sound }
        if !real { t.makeScribe = { [unowned self] in known } }
        t.allowed = { k, done in k == .speech && real ? Permissions.allowed(k, done) : done(true) }
        var speech: [[Int16]] = []
        for a in asks { if let s = await TalkVoice.make(a) { speech.append(s) } }
        guard speech.count == asks.count else { print("no voice to make the questions with"); exit(1) }
        UserDefaults.standard.removeObject(forKey: "buddy.talk.told"); UserDefaults.standard.removeObject(forKey: "buddy.talk.ai")
        t.start()
        _ = await wait(10) { t.flow.state == .notice }
        check(t.flow.state == .notice && !sound.open, "first time: the notice, microphone closed")
        print("answers: \(t.answerer), \(t.place)")
        t.agree()
        check(await wait(60) { t.flow.state == .listening } && sound.open, "agreed: listening")
        try? await Task.sleep(for: .seconds(6))   // as long as a person takes to begin; the model and the voice load meanwhile
        for (i, a) in asks.enumerated() {
            print("\(i + 1). \(a)")
            known.words = a
            sound.speak(speech[i])
            guard await wait(30, { t.flow.state == .speaking }) else { check(false, "turn \(i + 1) got no spoken answer (\(t.flow.state))"); break }
            if real { print("  heard: \(t.flow.words)") }
            if i == 5 {
                // Cut in after a second and a half of its answer.
                try? await Task.sleep(for: .milliseconds(1500))
                guard t.flow.state == .speaking else { check(false, "the answer was too short to cut in"); break }
                let from = ProcessInfo.processInfo.systemUptime
                known.words = "Thôi, đủ rồi."
                sound.speak(speech[4])
                let ok = await wait(3) { t.flow.state == .hearing }
                try? await Task.sleep(for: .milliseconds(50))
                check(ok && sound.hushed > from, String(format: "cut in: quiet %.2f s after you begin", sound.hushed - from))
                _ = await wait(30) { t.flow.state == .speaking }
                let stop = ProcessInfo.processInfo.systemUptime
                t.stop()
                check(!sound.open && !t.flow.on && !chat.aloud, String(format: "stopped while speaking: microphone closed in %.0f ms", (ProcessInfo.processInfo.systemUptime - stop) * 1000))
                try? await Task.sleep(for: .milliseconds(400))
                check(sound.played < stop + 0.05, "nothing more is played")
            } else {
                check(await wait(60) { t.flow.state == .listening }, "turn \(i + 1): answered aloud, listening again")
                try? await Task.sleep(for: .milliseconds(1200))
                check(t.flow.state == .listening, "turn \(i + 1): it did not hear itself")
            }
        }
        check(chat.provider.pick == BuddySettings.provider, "the chat has its own AI back")
        for l in chat.lines { print("    \(l.who == .me ? "›" : " ") \(l.text.replacingOccurrences(of: "\n", with: " ").prefix(150))") }
        let mid = { (v: [Double]) in v.isEmpty ? 0 : v.sorted()[v.count / 2] }
        print(String(format: "middle of %d turns: end %.2f, words %.2f, model %.2f, voice %.2f, total %.2f (%.2f to %.2f)", laps.count, mid(laps.map(\.parts.end)), mid(laps.map(\.parts.words)),
                     mid(laps.map(\.parts.model)), mid(laps.map(\.parts.voice)), mid(laps.map(\.total)), laps.map(\.total).min() ?? 0, laps.map(\.total).max() ?? 0))
        print(bad == 0 ? "all passed" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }

    // MARK: Pictures

    func pictures(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let t = chat.talking
        t.makeSound = { [unowned self] in sound }; t.makeScribe = { [unowned self] in known }; t.allowed = { _, done in done(true) }
        t.voice = { _ in [Int16](repeating: 4000, count: 48_000 * 4) }
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: ChatPanel.size), styleMask: .borderless, backing: .buffered, defer: false)
        func shot(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(350))
            guard let v = w.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
        }
        Task {
            for theme in ["warm", "smoke"] {
                UserDefaults.standard.set(theme, forKey: "buddy.theme"); UserDefaults.standard.removeObject(forKey: "buddy.talk.told")
                BuddyTheme.now = BuddySettings.theme
                w.appearance = BuddyTheme.now.appearance
                w.contentView = ChatHost(rootView: view {}.id(theme)); w.setFrameOrigin(CGPoint(x: -5000, y: -5000)); w.orderFrontRegardless()
                await shot(theme + "-0-chat")
                t.start(); _ = await wait(10) { t.flow.state == .notice }; await shot(theme + "-1-notice")
                t.agree(); t.pick(); await shot(theme + "-2-listening-pick"); t.pick()
                known.words = "Tối nay ăn gì cho nhẹ bụng?"
                let hum = [Int16](repeating: 0, count: 48_000 * 2).indices.map { Int16(3000 * sin(Double($0) / 30)) }
                sound.speak(hum); _ = await wait(3) { t.flow.state == .hearing }; await shot(theme + "-3-hearing")
                _ = await wait(20) { t.flow.state == .thinking }; await shot(theme + "-4-thinking")
                _ = await wait(30) { t.flow.state == .speaking }; await shot(theme + "-5-speaking")
                _ = await wait(60) { t.flow.state == .listening }
                known.words = "Cho bạn to lên chút"
                sound.speak(hum); _ = await wait(20) { t.flow.state == .thinking }
                chat.lines.append(.init(who: .buddy, text: "Mình đổi cỡ nhân vật thành Vừa nhé?", offers: [.init(change: .size(.medium))]))
                _ = await wait(60) { t.flow.state == .waiting }; await shot(theme + "-6-waiting")
                check(!sound.open, "waiting for a press: microphone closed")
                known.words = "ừ"; sound.speak(hum); try? await Task.sleep(for: .seconds(1))
                check(t.flow.state == .waiting && chat.lines.contains { $0.offers.contains { $0.state == .open } }, "a spoken yes approves nothing")
                t.resume(); check(t.flow.state == .listening && sound.open, "left alone: listening again")
                t.stop(); chat.clear()
            }
            exit(bad == 0 ? 0 : 1)
        }
    }
}

let app = NSApplication.shared, trial = MainActor.assumeIsolated { Trial() }
app.delegate = trial
app.setActivationPolicy(.accessory)
app.run()
