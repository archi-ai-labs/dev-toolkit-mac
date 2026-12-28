import AppKit
import Combine

/// How loud it is, on its own so that only the sign is drawn again ten times a second.
@MainActor final class TalkMeter: ObservableObject { @Published var level = 0.0 }

/// Talking back and forth: joins the rules (TalkFlow), the sound and the chat. Every sentence goes through the chat's own
/// `send()`, as if typed and sent, so everything that needs a yes there needs the same button here.
@MainActor final class TalkMode: ObservableObject {
    @Published private(set) var flow = TalkFlow()
    /// The sentence being read aloud, or the last one.
    @Published private(set) var saying = ""
    /// Recognized on this Mac; false: the sound of what you say goes to Apple.
    @Published private(set) var soundHere = false
    @Published private(set) var picking = false
    /// The model on this Mac it can talk with, when there is one and the chat uses something else.
    @Published private(set) var local: LocalProvider?
    let meter = TalkMeter()

    /// A trial puts its own here.
    var makeSound: () -> TalkSound = { CallAudio(times: TalkVoice.times) }
    var makeScribe: () -> TalkScribe = { AppleScribe() }
    var voice: @MainActor (String) async -> [Int16]? = TalkVoice.make
    /// Asks macOS. Set by the chat.
    var allowed: (PermKind, @escaping @MainActor (Bool) -> Void) -> Void = PermissionCard.shared.allowing(.talk)
    /// A call is on: the microphone is taken.
    var busyElsewhere: () -> Bool = { false }
    var onLap: (TalkLap) -> Void = { _ in }

    private unowned let chat: BuddyChat
    private var sound: TalkSound?, mouth: TalkMouth?, scribe: TalkScribe?
    private var ear = TalkEar(), before: [[Int16]] = [], room = 0.0, metered = 0.0
    private var watching: AnyCancellable?, away: [NSObjectProtocol] = []
    private var lateWords: Task<Void, Never>?, quiet: Task<Void, Never>?, stuck: Task<Void, Never>?, warm: Task<Void, Never>?, starting: Task<Void, Never>?
    /// The answer being read: the line it follows, what is waiting for its sound, and what was put in the mouth.
    private var question: UUID?, reader = TalkReader(), line: [String] = [], making: Task<Void, Never>?, told: [Int: String] = [:], next = 0, last = -1, heard = -1
    private var lap = TalkLap(), prompt: ((Bool) -> String)?, picked: String?
    private static let tail = 25   // half a second kept from before a sentence is noticed

    init(_ chat: BuddyChat) { self.chat = chat }

    private static var ai: TalkAI { get { UserDefaults.standard.string(forKey: "buddy.talk.ai").flatMap(TalkAI.init) ?? .here } set { UserDefaults.standard.set(newValue.rawValue, forKey: "buddy.talk.ai") } }
    private static var toldAbout: [String] { get { UserDefaults.standard.stringArray(forKey: "buddy.talk.told") ?? [] } set { UserDefaults.standard.set(newValue, forKey: "buddy.talk.told") } }

    var answerer: String { chat.modelName }
    /// Where the words go, in a few words.
    var place: String { chat.provider.stays ? L("on this Mac", "trên máy này") : chat.provider is OfflineProvider ? L("no AI", "không dùng AI") : chat.provider is PortProvider ? L("through the AI port", "qua Cổng AI") : chat.provider.company }

    // MARK: On and off

    /// The button in the chat. Never called by anything but a press.
    func start() {
        guard !flow.on || isFailed, chat.free, starting == nil, !busyElsewhere() else { return }
        chat.voice.shutDown(); NowSpeaker.shared.stop()
        starting = Task { [weak self] in
            await LocalAI.shared.checkAll()
            guard let self, !Task.isCancelled else { return }
            self.starting = nil
            guard self.chat.free, !self.busyElsewhere() else { return }
            self.begin()
        }
    }
    private var isFailed: Bool { if case .failed = flow.state { true } else { false } }

    private func begin() {
        if prompt == nil { let p = chat.prompt; prompt = p; chat.prompt = { p($0) + "\n\n" + TalkAI.manner } }
        findLocal(); lend()
        let s = makeScribe(); scribe = s
        soundHere = (s as? AppleScribe)?.here ?? false
        saying = ""; picking = false
        chat.aloud = true
        watch()
        send(.start(told: Self.toldAbout.contains(place(of: chat.provider))))
        if (s as? AppleScribe)?.available == false { send(.refused(.unavailable)) } else if !chat.ready { send(.refused(.noAnswerer)) }
    }

    func stop() {
        starting?.cancel(); starting = nil
        guard chat.aloud else { return }
        send(.stop)
        watching = nil; away.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); DistributedNotificationCenter.default().removeObserver($0) }; away = []
        if chat.busy, chat.run == nil { chat.stop() }
        if let prompt { chat.prompt = prompt }; prompt = nil
        chat.lend(nil); picked = nil
        scribe = nil
        chat.aloud = false
    }

    func agree() {
        let k = place(of: chat.provider)
        if !Self.toldAbout.contains(k) { Self.toldAbout += [k] }
        send(.agree)
    }
    /// After it closed the microphone by itself.
    func again() { if isFailed { begin() } }
    func resume() { send(.resolved) }

    // MARK: Which AI

    private func findLocal() {
        local = nil
        guard !chat.saved.stays else { return }
        for e in [LocalEngine.omlx, .ollama] {
            if let m = TalkAI.model(saved: BuddySettings.lastModel(e.rawValue), elsewhere: BuddySettings.lastModel(e.other.rawValue), have: LocalAI.shared.names(e)) {
                local = LocalProvider(engine: e, model: m); return
            }
        }
    }
    /// Only for as long as the talk lasts: the chat's own choice is not touched.
    private func lend() { chat.lend(Self.ai == .here ? local : nil); picked = chat.provider.pick }
    private func place(of p: ChatProvider) -> String { TalkAI.told(company: p.company, soundHere: soundHere) }

    var usesLocal: Bool { Self.ai == .here && local != nil }
    var chatModel: String { chat.savedName }
    func pick() { if local != nil { picking.toggle() } }
    /// Changing it starts over, so that the notice for the new one comes first when it has not been shown.
    func use(_ ai: TalkAI) {
        picking = false
        guard (ai == .here) != usesLocal else { return }
        if chat.busy { chat.stop() }
        send(.stop); Self.ai = ai; begin()
    }

    // MARK: The rules, carried out

    private func send(_ e: TalkFlow.Event) {
        let was = flow.state
        for effect in flow.on(e) { carry(effect) }
        guard flow.state != was else { return }
        ear.guarded = flow.state == .speaking
        quiet?.cancel(); quiet = nil; stuck?.cancel(); stuck = nil
        switch flow.state {
        case .listening:
            quiet = later(60) { $0.send(.quiet) }
        case .hearing: watchWords("")
        case .waiting: check()
        default: break
        }
    }

    private func carry(_ e: TalkFlow.Effect) {
        switch e {
        case .ask:
            allowed(.microphone) { [weak self] ok in
                guard let self else { return }
                guard ok else { return self.send(.refused(.noMic)) }
                self.allowed(.speech) { ok in self.send(ok ? .allowed : .refused(.noSpeech)) }
            }
        case .open: open(); warmUp()
        case .close, .rest: close()
        case .hear:
            // What was said before it was noticed goes along, or the first word is lost.
            scribe?.begin(before)
        case .settle:
            let now = Self.now
            lap = TalkLap(quiet: now - ear.silence, sure: now)
            scribe?.settle()
            // The final words come a moment later; past that, what was heard is the answer.
            lateWords?.cancel(); lateWords = later(1) { $0.send(.words("")) }
        case .drop: lateWords?.cancel(); scribe?.drop()
        case .send(let words): ask(words)
        case .hush: hush(); if chat.busy { chat.stop() }
        }
    }

    private func open() {
        let s = makeSound(), m = TalkMouth(s)
        sound = s; mouth = m; ear = TalkEar(); before = []
        s.onVoice = { [weak self, weak s] piece in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let s, self.sound === s { self.take(piece) } } }
        }
        s.onBroken = { [weak self, weak s] in DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let s, self.sound === s { self.send(.broke) } } } }
        m.onLevel = { [weak self] l in DispatchQueue.main.async { MainActor.assumeIsolated { if self?.flow.state == .speaking { self?.show(l) } } } }
        m.onSentence = { [weak self, weak m] i in DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let m, self.mouth === m { self.sounding(i) } } } }
        m.onQuiet = { [weak self, weak m] i in DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let m, self.mouth === m { self.heard = max(self.heard, i); self.settleAnswer() } } } }
        s.start()
    }
    private func close() {
        hush()
        sound?.onVoice = { _ in }; sound?.stop(); sound = nil; mouth = nil
        scribe?.drop(); before = []
        [lateWords, quiet, stuck, warm].forEach { $0?.cancel() }
        meter.level = 0
    }

    /// 20 ms from the microphone. It goes to the recognizer only while someone speaks.
    private func take(_ piece: [Int16]) {
        let l = TalkEar.loudness(piece); room = room * 0.95 + l * 0.05
        before.append(piece); if before.count > Self.tail { before.removeFirst() }
        if flow.state == .hearing { scribe?.take(piece) }
        if [.listening, .hearing, .settling].contains(flow.state) { show(CallSound.level(piece)) }
        // Nothing said while it thinks counts: the sentence is on its way.
        guard flow.state != .thinking else { return }
        switch ear.take(l) {
        case .began?: send(.voice(true))
        case .ended?: send(.voice(false))
        case nil: break
        }
    }
    private func show(_ l: Double) {
        let now = Self.now
        if now - metered > 0.1 { metered = now; meter.level = l }
    }

    private func words(_ t: String) { let was = flow.words; send(.heard(t)); if flow.words != was, flow.state == .hearing { watchWords(flow.words) } }
    /// No new word for a while although the room is loud: a fan, a television. The sentence is over all the same.
    private func watchWords(_ now: String) {
        stuck?.cancel()
        stuck = later(now.isEmpty ? 5 : 2.5) { t in
            guard t.flow.state == .hearing, t.flow.words == now else { return }
            t.ear.over(room: t.room); t.send(.voice(false))
        }
    }

    // MARK: The answer

    private func ask(_ words: String) {
        lap.words = Self.now
        hush(); saying = ""; reader = TalkReader()
        let typed = chat.draft
        let count = chat.lines.count
        chat.draft = words; chat.send()
        // What was half typed before stays in the box, unless the chat gave the question back.
        if chat.draft.isEmpty || chat.draft == words { chat.draft = typed }
        question = chat.lines.count > count ? chat.lines[count].id : nil
        look()
    }

    private func watch() {
        scribe?.onHeard = { [weak self] in self?.words($0) }
        scribe?.onWords = { [weak self] in self?.send(.words($0)) }
        (scribe as? AppleScribe)?.onOff = { [weak self] in self?.send(.refused(.dictationOff)) }
        watching = chat.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated { self?.look() } }
        away.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); DistributedNotificationCenter.default().removeObserver($0) }
        // Asleep, locked or handed to someone else: it does not go on listening.
        let bye: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
        away = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification]
            .map { NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main, using: bye) }
            + [DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: bye)]
    }

    /// The lines that came after the question.
    private var answer: ArraySlice<BuddyChat.Line> {
        guard let question, let i = chat.lines.firstIndex(where: { $0.id == question }) else { return [] }
        return chat.lines[(i + 1)...]
    }
    private var writing: Bool { chat.busy || answer.contains(where: \.looking) }

    private func look() {
        // Another AI was picked by saying so: the words would go somewhere the notice did not name.
        if let picked, chat.provider.pick != picked { return stop() }
        // A task: its plan, its yes and its questions are the chat's, with the keyboard.
        if chat.run != nil { return stop() }
        if flow.state == .waiting { return check() }
        guard flow.state == .thinking || flow.state == .speaking else { return }
        let text = answer.filter { $0.who != .me }.map { l in
            ([l.text] + l.facts.prefix(4).map { "\($0.label): \($0.value)." }).filter { !$0.isEmpty }.joined(separator: "\n")
        }.joined(separator: "\n")
        for piece in reader.take(NowSpeaker.plain(text), whole: !writing) {
            if lap.sentence < lap.words { lap.sentence = Self.now }
            line.append(piece)
        }
        make(); settleAnswer()
    }

    /// One sentence at a time gets its sound, while the one before is being read.
    private func make() {
        guard making == nil, !line.isEmpty, mouth != nil else { return }
        let text = line.removeFirst(), id = next
        next += 1; told[id] = text
        making = Task { [weak self] in
            let s = await self?.voice(text)
            guard let self, !Task.isCancelled else { return }
            self.making = nil
            if let s, !s.isEmpty { self.last = id; self.mouth?.say(s, id: id) }
            self.make(); self.settleAnswer()
        }
    }
    private func sounding(_ id: Int) {
        guard let t = told[id] else { return }
        saying = t
        guard flow.state == .thinking else { return }
        lap.sound = Self.now + 0.06   // the loudspeaker starts 60 ms after the first piece
        onLap(lap); send(.sounding)
    }
    private func hush() {
        making?.cancel(); making = nil; line = []; told = [:]; last = next - 1; heard = last
        mouth?.hush()
    }

    /// Written, read and heard to the end: your turn, or the button's.
    private func settleAnswer() {
        guard flow.state == .thinking || flow.state == .speaking, !writing, line.isEmpty, making == nil, heard >= last else { return }
        send(.answered(needsYou: needsYou))
    }
    /// The same things that wait for a press in the chat.
    var needsYou: Bool {
        answer.contains { l in
            l.offers.contains { $0.state == .open } || l.draft.map { $0.state == .open && $0.habit.offer != nil } ?? false
                || l.picks.contains { p in switch p.act { case .login, .key, .outside, .habit: true; default: false } }
        }
    }
    private func check() { if !needsYou, !writing { send(.resolved) } }
    var asking: [BuddyChat.Line] { answer.filter { $0.who == .buddy } }

    // MARK: The first answer is not the slow one

    /// The voice and the model on this Mac are loaded while you say your first sentence. Nothing is sent to a company for it.
    private func warmUp() {
        warm?.cancel()
        let voice = voice
        warm = Task { @MainActor [weak self] in
            let v = Task { @MainActor in _ = await voice(L("Yes.", "Dạ.")) }
            guard let self, let p = self.chat.provider as? LocalProvider, self.chat.keyName == nil,
                  let r = try? p.chatRequest([ChatTurn(role: .user, text: "…")], key: "", system: self.chat.prompt(false)),
                  let (bytes, _) = try? await LocalAI.session.bytes(for: r) else { return await v.value }
            do { for try await _ in bytes.lines { break } } catch {}
            bytes.task.cancel()
            await v.value
        }
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }
    private func later(_ s: Double, _ what: @escaping @MainActor (TalkMode) -> Void) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(s)) } catch { return }
            if let self { what(self) }
        }
    }
}
