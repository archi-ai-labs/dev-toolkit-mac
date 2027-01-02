import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// The experiment's switches. Everything is off until the person turns it on in Settings › Experimental.
enum BuddySettings {
    private static let d = UserDefaults.standard
    static var on: Bool { get { d.bool(forKey: "buddy.on") } set { d.set(newValue, forKey: "buddy.on") } }
    static var agent: Bool { get { d.bool(forKey: "buddy.agent") } set { d.set(newValue, forKey: "buddy.agent") } }
    /// The first-steps talk was offered once. /start offers it again.
    static var welcomed: Bool { get { d.bool(forKey: "buddy.welcomed") } set { d.set(newValue, forKey: "buddy.welcomed") } }
    /// `ChatProvider.pick`: the company and its model.
    static var provider: String {
        get {
            ChatProviders.other = other
            // Nothing picked yet, from before there was a choice: a Claude key already in place keeps answering.
            let saved = d.string(forKey: "buddy.provider") ?? (keyName("claude") != nil ? ClaudeModel.opus.rawValue : nil)
            return ChatProviders.find(saved).pick
        }
        set { d.set(newValue, forKey: "buddy.provider") }
    }
    /// How hard it thinks, where the AI takes it.
    static var effort: Effort { get { d.string(forKey: "buddy.effort").flatMap(Effort.init) ?? .auto } set { d.set(newValue.rawValue, forKey: "buddy.effort") } }
    /// The OpenAI-compatible server: its address (up to /v1) and model.
    static var other: (address: String, model: String) {
        get { (d.string(forKey: "buddy.other.address") ?? "", d.string(forKey: "buddy.other.model") ?? "") }
        set { d.set(newValue.address, forKey: "buddy.other.address"); d.set(newValue.model, forKey: "buddy.other.model"); ChatProviders.other = newValue }
    }
    /// The models a connection listed last time ("id<tab>name"), so the list shows at once.
    static func models(_ id: String) -> [String] { d.stringArray(forKey: "buddy.models." + id) ?? [] }
    static func setModels(_ m: [String], _ id: String) { d.set(m, forKey: "buddy.models." + id) }
    /// The model last used with each connection.
    static func lastModel(_ id: String) -> String? { d.string(forKey: "buddy.model." + id).flatMap { $0.isEmpty ? nil : $0 } }
    static func setLastModel(_ m: String?, _ id: String) { d.set(m ?? "", forKey: "buddy.model." + id) }
    /// The models asked, and how often (see ModelUse).
    static var modelsUsed: [ModelUse] {
        get { d.data(forKey: "buddy.modelsUsed").flatMap { try? JSONDecoder().decode([ModelUse].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "buddy.modelsUsed") }
    }
    static var look: BuddyLook {
        get {
            let tint = d.integer(forKey: "buddy.tint")
            return BuddyLook(character: d.string(forKey: "buddy.character").flatMap(BuddyCharacter.init) ?? BuddyLook().character, tint: BuddyArt.tints.contains(tint) ? tint : 0)
        }
        set { d.set(newValue.character.rawValue, forKey: "buddy.character"); d.set(newValue.tint, forKey: "buddy.tint") }
    }
    /// How its windows look: Settings › Experimental, or the panel.
    static var theme: BuddyTheme { get { d.string(forKey: "buddy.theme").flatMap(BuddyTheme.init) ?? .glass } set { d.set(newValue.rawValue, forKey: "buddy.theme") } }
    static var size: BuddySize { get { d.string(forKey: "buddy.size").flatMap(BuddySize.init) ?? .large } set { d.set(newValue.rawValue, forKey: "buddy.size") } }
    /// The strip of numbers beside the buddy.
    static var info: Bool { get { d.object(forKey: "buddy.info") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.info") } }
    static var infoItems: [InfoItem] { get { InfoItem.read(d.stringArray(forKey: "buddy.info.items")) } set { d.set(newValue.map(\.rawValue), forKey: "buddy.info.items") } }
    /// Rows that show only while their number is high.
    static var infoWait: Set<InfoItem> {
        get { Set((d.stringArray(forKey: "buddy.info.wait") ?? []).compactMap(InfoItem.init).filter(InfoItem.canWait.contains)) }
        set { d.set(newValue.map(\.rawValue).sorted(), forKey: "buddy.info.wait") }
    }
    static var infoStyle: InfoStyle { get { d.string(forKey: "buddy.info.style").flatMap(InfoStyle.init) ?? .usual } set { d.set(newValue.rawValue, forKey: "buddy.info.style") } }
    /// How the small table draws the Mac's numbers.
    static var infoDraw: InfoDraw { get { d.string(forKey: "buddy.info.draw").flatMap(InfoDraw.init) ?? .usual } set { d.set(newValue.rawValue, forKey: "buddy.info.draw") } }
    /// Whether it speaks up by itself, and about what.
    static var news: Bool { get { d.object(forKey: "buddy.news") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.news") } }
    static var topics: Set<NewsTopic> { get { NewsTopic.read(d.stringArray(forKey: "buddy.news.topics")) } set { d.set(newValue.map(\.rawValue).sorted(), forKey: "buddy.news.topics") } }
    static let toldKey = "buddy.news.told"
    /// The focus length used last, offered first next time.
    static var focusMinutes: Int { get { let m = d.integer(forKey: "buddy.focus.minutes"); return (1...180).contains(m) ? m : 25 } set { d.set(newValue, forKey: "buddy.focus.minutes") } }
    static let focusLengths = [15, 25, 45, 60]
    /// The quiet length used last, in minutes; 0 is until tomorrow morning.
    static var quietMinutes: Int { get { let m = d.object(forKey: "buddy.quiet.minutes") as? Int ?? 60; return quietLengths.contains(m) ? m : 60 } set { d.set(newValue, forKey: "buddy.quiet.minutes") } }
    static let quietLengths = [30, 60, 120, 0]
    static func quietName(_ m: Int) -> String {
        m == 0 ? L("until tomorrow morning", "tới sáng mai") : m < 60 ? L("\(m) min", "\(m) phút") : L("\(m / 60) h", "\(m / 60) giờ")
    }
    static func quietEnd(_ m: Int) -> Date { m == 0 ? BuddyManners.tomorrowMorning(Date()) : Date().addingTimeInterval(Double(m) * 60) }
    /// How lively it is: what it does unasked (BuddyEnergy.swift).
    static var energy: BuddyEnergy { get { d.string(forKey: "buddy.energy").flatMap(BuddyEnergy.init) ?? .standard } set { d.set(newValue.rawValue, forKey: "buddy.energy") } }
    /// Ports whose server going up or down it mentions.
    static var ports: [Int] {
        get { (d.array(forKey: "buddy.ports") as? [Int] ?? []).filter { (1...65535).contains($0) } }
        set { d.set(Array(Set(newValue.filter { (1...65535).contains($0) })).sorted().prefix(8).map { $0 }, forKey: "buddy.ports") }
    }
    /// Sits on top of the front window (lively only). Off until switched on.
    static var perch: Bool { get { d.bool(forKey: "buddy.perch") } set { d.set(newValue, forKey: "buddy.perch") } }
    /// Holiday hats and scenes, one switch. On until switched off.
    static var holidays: Bool { get { d.object(forKey: "buddy.holidays") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.holidays") } }
    static var holidayPlan: HolidayPlan {
        get { d.data(forKey: "buddy.holidayPlan").flatMap { try? JSONDecoder().decode(HolidayPlan.self, from: $0) } ?? HolidayPlan() }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "buddy.holidayPlan") }
    }
    static var pets: Int { get { d.integer(forKey: "buddy.pets") } set { d.set(newValue, forKey: "buddy.pets") } }
    /// What the person allowed for good in agent mode (AgentRun.key). Never typed words or anything heavy.
    static var allowed: [String] { get { d.stringArray(forKey: "buddy.allowed") ?? [] } set { d.set(Array(newValue.suffix(300)), forKey: "buddy.allowed") } }
    /// The reminders you set, kept across launches.
    static var reminders: [BuddyReminder] {
        get { d.data(forKey: "buddy.reminders").flatMap { try? JSONDecoder().decode([BuddyReminder].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "buddy.reminders") }
    }
    /// What the chat is told besides the talk, each with its own switch in Settings › Experimental.
    static var knowsMac: Bool { get { d.object(forKey: "buddy.knowsMac") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.knowsMac") } }
    static var changes: Bool { get { d.object(forKey: "buddy.changes") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.changes") } }
    static var keepChat: Bool { get { d.object(forKey: "buddy.keepChat") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.keepChat") } }
    static var instructions: String {
        get { d.string(forKey: "buddy.instructions") ?? "" }
        set { d.set(String(newValue.prefix(BuddyMind.longestInstructions)), forKey: "buddy.instructions") }
    }
    static var memory: [String] { get { d.stringArray(forKey: "buddy.memory") ?? [] } set { d.set(Array(newValue.suffix(BuddyMind.mostMemories)), forKey: "buddy.memory") } }
    /// Questions asked with one click. The defaults until the person writes their own.
    static func resetPresets() { d.removeObject(forKey: "buddy.presets") }
    static var presets: [String] {
        get { d.stringArray(forKey: "buddy.presets") ?? BuddyMind.presets }
        set { d.set(Array(newValue.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }.filter { !$0.isEmpty }.prefix(8)), forKey: "buddy.presets") }
    }
    /// The name of a Vault item, never its value.
    static func keyName(_ provider: String) -> String? { d.string(forKey: "buddy.vaultKey." + provider).flatMap { $0.isEmpty ? nil : $0 } }
    static func setKeyName(_ name: String?, _ provider: String) { d.set(name ?? "", forKey: "buddy.vaultKey." + provider) }
}

/// The conversation and the current task. The words are kept on this Mac between launches (`SavedChat`) unless that is
/// switched off; the task is never kept.
@MainActor final class BuddyChat: ObservableObject {
    struct Line: Identifiable {
        let id = UUID(); enum Who: String { case me, buddy, note }
        var who: Who; var text: String; var again = false; var mode = Mode.talk
        /// Settings the answer offers to change, as buttons under it.
        var offers: [Offer] = []
        /// What it looked up while answering, and the summary of its reasoning, above the answer (BuddyTools.swift).
        var steps: [ToolStep] = []
        var thought = ""
        var looking = false
        /// Buttons it offers under the answer: an app, a page, a file, a link. Nothing runs until pressed.
        var actions: [ActionOffer] = []
        /// Choices the chat itself offers: which AI to use, signing in, adding a key, short answers to press.
        var picks: [Pick] = []
        /// The Mac's numbers as cards above the answer, drawn by the app.
        var facts: [MacFact] = []
        /// A list the app drew under its own answer: ports, busy apps, what it can do.
        var card: AnswerCard?
        /// Today's habits under the answer, live, to tick right there.
        var today = false
        /// The app's own short words: something was done, or something is missing first.
        var mark: Mark?
        /// A new habit being put together: its parts and what became of it.
        var draft: Draft?
        /// A question the app asks under the answer, above its picks ("which habit did you mean?").
        var ask: String?
        /// Under a finished answer: who answered, and when ("gemma3:4b · 14:05").
        var by: String?
        enum Mark { case done, needs, set }

        /// The words and everything drawn with them, as Markdown: what Copy takes, and what is kept on this Mac.
        @MainActor var whole: String {
            [text, MacFacts.markdown(facts), card?.markdown ?? "", today ? BuddyPlan.shared.plan?.markdown ?? "" : ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
    }
    struct Draft: Equatable {
        var habit: HabitDraft, state = Offer.State.open
    }
    struct Pick: Identifiable, Equatable {
        enum Act: Equatable {
            case use(String), login(CLITool), key, settings, tasksOn, tour(Tour)
            /// Sends these words as if typed: a short answer or a next question.
            case say(String)
            /// The habit offer again, for the habit the person picked.
            case habit(offer: String)
            /// Switches weather, news or following on, then answers what was asked.
            case outside(OutsidePart, then: OutsideAsk)
            /// None of these: the question goes away.
            case none
        }
        /// The first-steps talk: try a question, pick a look, connect an AI, or stop.
        enum Tour: Equatable { case mac, look, ai, done }
        let id = UUID(); var label: String; var act: Act; var main = false
    }
    /// The small panel over the chat that picks the AI, its model and how hard it thinks.
    enum PickerPage { case main, ai, model }
    struct Offer: Identifiable {
        enum State { case open, done, skipped, failed }
        let id = UUID(); var change: BuddyChange; var state = State.open
    }
    enum Mode: String { case talk, task }

    @Published var lines: [Line] = []
    @Published var draft = ""
    @Published var mode = Mode.talk
    @Published private(set) var busy = false
    @Published private(set) var run: AgentRun?
    @Published private(set) var tick = 0              // redraws the progress: the run itself is not observable
    @Published var agentOn = BuddySettings.agent { didSet { if !agentOn { mode = .talk } } }
    @Published private(set) var provider = ChatProviders.find(BuddySettings.provider)
    @Published private(set) var keyName = BuddySettings.keyName(ChatProviders.find(BuddySettings.provider).id)
    /// What the app behind the chosen model on this Mac has: Ollama, or oMLX.
    @Published var here = LocalAI.shared.state(LocalProvider(pick: BuddySettings.provider)?.engine ?? .ollama)
    @Published var shown = false                      // the window is on screen
    @Published var look = BuddySettings.look
    @Published var choosing = false                   // the characters are shown in place of the conversation
    @Published var escapeWorks = false                // another app may hold the key
    @Published var granted = (screen: false, control: false)
    @Published var notice: BuddyNotice?               // something the buddy says by itself, while the chat is open
    @Published var effort = BuddySettings.effort { didSet { BuddySettings.effort = effort; Effort.now = effort } }
    @Published var picker: PickerPage?
    /// Claude Code's sign-in, as `claude auth status` tells it: nil until asked.
    @Published var claudeAccount: (signedIn: Bool, who: String)?
    @Published var modelsTick = 0

    let hands = MacHands()
    /// Twin: the same rules, working beside the person instead of with their mouse and keyboard.
    lazy var twin = TwinHands(base: hands)
    /// The task that runs works as Twin.
    @Published var twinRun = false
    /// The button that shows what Twin made, and the window it shows.
    private var twinResult: (id: ActionOffer.ID, at: (pid: pid_t, window: CGWindowID, app: String))?
    var onTwinMood: (Mood?) -> Void = { _ in }
    /// Talking instead of typing; the words land in `draft`, after what was already there.
    let voice: BuddyVoice
    private var voiceBase = ""
    /// Talking back and forth (BuddyTalkMode.swift); `aloud` while its screen is up.
    lazy var talking = TalkMode(self)
    @Published var aloud = false
    private(set) var savedName = ""
    private var lent = false
    /// The AI kept for the chat, whichever answers right now.
    var saved: ChatProvider { ChatProviders.find(BuddySettings.provider) }
    /// Another AI answers for a while. The choice in Settings stays; nil gives the chat its own back.
    func lend(_ p: ChatProvider?) {
        if !lent { savedName = modelName }
        guard lent || p != nil else { return }
        lent = p != nil
        provider = p ?? saved; keyName = BuddySettings.keyName(provider.id)
        if let e = (provider as? LocalProvider)?.engine { here = LocalAI.shared.state(e) }
    }
    var readKey: (String, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done(nil) }
    /// The same without Touch ID or a Keychain dialog: for reads nobody clicked for (the model list).
    var readKeyQuietly: (String, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done(nil) }
    /// The Mac's numbers as the strip has them, for answers with no AI.
    var readings: () -> BuddyReading = { BuddyReading() }
    var onAddKey: () -> Void = {}
    var openSettings: () -> Void = {}
    var onMood: (Mood?, _ flash: Mood?) -> Void = { _, _ in }
    /// The task began or ended: Esc is taken only in between.
    var onTask: (Bool) -> Void = { _ in }
    var onGrowth: () -> Void = {}
    /// The system prompt, built anew for every question: the readings change. `looks`: this answer has the Dev Buddy tools.
    var prompt: (_ looks: Bool) -> String = { ChatProviders.persona(tasks: false, looks: $0) }
    /// Runs one checked lookup (BuddyLookup).
    var lookup: (ToolCall) async -> (text: String, error: Bool) = { _ in ("", true) }
    /// Opens what a button names, once pressed.
    var perform: (ActionOffer) -> ActionOffer.State = { _ in .failed("") }
    /// The conversation just put away by "New conversation", for a few seconds.
    @Published private(set) var putAway: (lines: [Line], turns: [ChatTurn])?
    private var putAwayEnd: Task<Void, Never>?
    /// Carries out a change the person approved. nil: done; otherwise why it could not be.
    var change: (BuddyChange) -> String? = { _ in nil }
    private var turns: [ChatTurn] = []
    private var work: Task<Void, Never>?
    private var missed: (text: String, mode: Mode)?   // the question that got no answer
    private static let keptTurns = 40

    init(voice: BuddyVoice? = nil) {
        self.voice = voice ?? BuddyVoice()
        self.voice.allowed = PermissionCard.shared.allowing(.voice)
        Effort.now = effort
        if BuddySettings.keepChat, let s = SavedChat.load(SavedChat.place) { restore(s) }
        self.voice.onStart = { [weak self] in
            guard let self else { return }
            self.voiceBase = self.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : self.draft.trimmingCharacters(in: .whitespaces) + " "
        }
        self.voice.onText = { [weak self] t in if let self { self.draft = self.voiceBase + t } }
    }

    func restore(_ s: SavedChat) {
        lines = s.lines.compactMap { l in Line.Who(rawValue: l.who).map { Line(who: $0, text: l.text, mode: Mode(rawValue: l.mode) ?? .talk) } }
        // Answers kept by 1.28 and earlier from an AI tool on this Mac still hold their commands: taken out, and the last one's buttons drawn.
        for i in lines.indices where lines[i].who == .buddy && lines[i].text.contains("[[") {
            let split = BuddyMarks.split(lines[i].text)
            lines[i].text = split.shown
            if i == lines.count - 1 { dress(&lines[i], split) }
        }
        turns = Array(s.turns.compactMap { t in ChatTurn.Role(rawValue: t.role).map { ChatTurn(role: $0, text: t.text, here: t.here) } }.suffix(Self.keptTurns))
    }

    /// Writes the words down, or forgets them when keeping is off.
    func keep() {
        guard BuddySettings.keepChat else { return Self.forgetSaved() }
        let s = SavedChat(lines: lines.map { SavedChat.Line(who: $0.who.rawValue, text: $0.whole, mode: $0.mode.rawValue) },
                          turns: turns.map { SavedChat.Turn(role: $0.role.rawValue, text: $0.text, here: $0.here) })
        try? s.save(SavedChat.place)
    }
    static func forgetSaved() { try? FileManager.default.removeItem(at: SavedChat.place) }

    /// The person pressed a button under an answer.
    func take(_ offer: Offer.ID, yes: Bool) {
        guard let i = lines.firstIndex(where: { $0.offers.contains { $0.id == offer } }), let j = lines[i].offers.firstIndex(where: { $0.id == offer }),
              lines[i].offers[j].state == .open else { return }
        guard yes else { lines[i].offers[j].state = .skipped; return }
        if let why = change(lines[i].offers[j].change) { lines[i].offers[j].state = .failed; say(.note, why) } else { lines[i].offers[j].state = .done }
        keep()
    }

    /// "Apply all" under a group of offers: each in turn, as if pressed one by one.
    func takeAll(in line: Line.ID) {
        guard let i = lines.firstIndex(where: { $0.id == line }) else { return }
        for o in lines[i].offers where o.state == .open { take(o.id, yes: true) }
    }

    /// Create (or drop) the new habit drafted under an answer. Only a complete draft can be made.
    func takeDraft(in line: Line.ID, yes: Bool) {
        guard let i = lines.firstIndex(where: { $0.id == line }), let d = lines[i].draft, d.state == .open else { return }
        guard yes else { lines[i].draft?.state = .skipped; return }
        guard let offer = d.habit.offer else { return }
        if let why = change(.habit(offer: offer, title: "")) { lines[i].draft?.state = .failed; say(.note, why) } else { lines[i].draft?.state = .done }
        keep()
    }


    /// "Offline · 14:05" or "gemma3:4b · 14:05": who answered, and when.
    static func by(_ who: String, at: Date = Date()) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return who + " · " + f.string(from: at)
    }

    /// The text of the conversation goes along to the new model, except out of this Mac: what was said to a model here was
    /// said on the promise that it stays here.
    func choose(provider pick: String) {
        if !free { stop() }   // picking another AI mid-answer stops the answer instead of doing nothing
        let before = provider
        provider = ChatProviders.find(pick); BuddySettings.provider = provider.pick; keyName = BuddySettings.keyName(provider.id)
        if let e = (provider as? LocalProvider)?.engine { here = LocalAI.shared.state(e) }
        if !canTask { mode = .talk }
        // Groq's stand-in model is not a pick, so it is not kept.
        if let m = provider is GroqProvider ? (provider as? GroqProvider)?.model : modelID {
            BuddySettings.setLastModel(m, provider.id)
        }
        guard before.stays, !provider.stays, !turns.isEmpty || missed != nil else { return }
        turns = []
        if let m = missed { missed = nil; if draft.isEmpty { draft = m.text }; for i in lines.indices { lines[i].again = false } }
        say(.note, L("What you wrote before stays on this Mac. \(provider.company) starts fresh.", "Những gì bạn viết trước đó ở lại trên máy này. \(provider.company) bắt đầu lại từ đầu."))
    }

    /// Asks Ollama and oMLX what they have; the one in use is not kept waiting by the other.
    /// Someone who wanted a model on this Mac gets the first one as soon as there is one.
    func checkHere() async {
        let mine = (provider as? LocalProvider)?.engine ?? .ollama
        Task { [weak self] in
            let was = LocalAI.shared.state(mine.other)
            if await LocalAI.shared.check(mine.other) != was { self?.modelsTick += 1 }
        }
        let s = await LocalAI.shared.check(mine)
        guard (provider as? LocalProvider)?.engine ?? .ollama == mine else { return }   // another one was picked meanwhile
        if here != s { here = s }
        if free, let p = provider as? LocalProvider, p.model == nil, let first = LocalAI.shared.names(mine).first { choose(provider: LocalProvider(engine: mine, model: first).pick) }
    }

    /// There is something to answer with: a key, or a model on this Mac.
    var ready: Bool {
        switch provider {
        case is OfflineProvider: true
        case let t as ToolProvider: t.tool.path() != nil
        case let o as OtherProvider: !o.address.isEmpty && !o.model.isEmpty
        case is PortProvider: true
        case let l as LocalProvider: l.ready(here)
        default: keyName != nil
        }
    }

    /// Nothing is being answered or done, so the model may change.
    var free: Bool { !busy && run == nil }

    func choose(key name: String?) {
        BuddySettings.setKeyName(name, provider.id); keyName = name
        // oMLX asked for it: read it now, with Touch ID if the Vault wants it, and look again.
        if let name, provider is LocalProvider { readKey(name) { [weak self] _ in Task { await self?.checkHere() } } }
    }

    func checkAccess() { granted = (Permissions.granted(.screen), Permissions.granted(.accessibility)) }

    /// Return in the box, or the send button.
    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        if let run {
            guard case .waiting(.question) = run.state else { return }
            draft = ""
            say(.me, text)
            return run.answer(.text(text))
        }
        // "nhắc tôi 15:30 gọi anh A": set on this Mac, nothing sent anywhere.
        if mode == .talk, let reply = remind?(text) {
            draft = ""
            say(.me, text); self.reply(reply, .set)
            return
        }
        // A key pasted into the chat goes nowhere: the chat is kept on disk and sent to the AI.
        if BuddyRouter.looksLikeKey(text) {
            draft = ""
            return reply(L("Don't paste keys here. Add it to the Vault instead.", "Đừng dán khoá vào đây. Cất vào Két nhé."), .needs, picks: [Pick(label: L("Add a key", "Thêm khoá"), act: .key, main: true)])
        }
        // "đọc sách rồi": a habit done, logged with one press, before any AI and offline too.
        if mode == .talk, BuddySettings.changes, let h = HabitDone.match(text, habits: Habits.today()), let title = Habits.title(offer: HabitDone.offer(h)) {
            draft = ""
            say(.me, text)
            var l = Line(who: .buddy, text: h.identity.map { L("One more vote for “\($0)”.", "Thêm một phiếu cho “\($0)”.") } ?? "", mode: mode)
            l.offers = [Offer(change: .habit(offer: HabitDone.offer(h), title: title))]
            l.by = Self.by(L("On this Mac", "Trên máy này"))
            lines.append(l); onGrowth(); keep()
            return
        }
        // The weather, the news, what you follow: read by the app itself, no AI.
        if mode == .talk, let o = OutsideAsk.read(text) {
            draft = ""
            return answer(o, text)
        }
        // The answer to "what do you want to follow?", and only to that.
        if mode == .talk, choosingTopic {
            switch OutsideAsk.topic(text) {
            case .follow(let what): draft = ""; return answer(.follow(what), text)
            case .no:
                draft = ""
                say(.me, text)
                return reply(L("All right. Type /follow when you want to.", "Được, khi nào cần thì gõ /follow nhé."))
            case .other: break
            }
        }
        // Commands, setting up the AI, and with no AI the questions about the Mac: answered here.
        if mode == .talk || text.hasPrefix("/"), let route = BuddyRouter.route(text, offline: provider is OfflineProvider || !ready) {
            draft = ""
            return follow(route, text)
        }
        guard ready else { return }
        draft = ""
        // One box for both. With lookups, Claude tells a task from a question itself (do_on_mac); without them, a plain order does.
        if mode == .talk, canTask, !(provider is ClaudeProvider && BuddySettings.knowsMac), BuddyIntent.isTask(text) { mode = .task }
        ask(text)
    }
    /// Reads a reminder in what you wrote and sets it: the answer to show, or nil when it is not one.
    var remind: ((String) -> String?)?
    /// Starts the focus timer for so many minutes, or stops it (nil).
    var onFocus: ((Int?) -> Void)?
    /// Brings Dev Buddy's terminal window up.
    var openTerminal: () -> Void = {}
    /// Plays a holiday scene and says what became of it.
    var onScene: ((HolidayScene) -> HolidayAnswer)?

    /// Asks the question that got no answer once more, in place of the failed try.
    func again() {
        guard free, ready, let m = missed, let from = lines.lastIndex(where: { $0.who == .me }) else { return }
        lines.removeSubrange(from...)
        if m.mode == .talk || canTask { mode = m.mode }
        ask(m.text)
    }

    private func ask(_ text: String) {
        missed = nil
        for i in lines.indices where lines[i].again { lines[i].again = false }
        say(.me, text)
        if !(provider is OfflineProvider) { BuddySettings.modelsUsed = ModelUse.add(provider.pick, name: modelName, to: BuddySettings.modelsUsed) }
        busy = true; onMood(.thinking, nil)
        work = Task {
            // A task while chatting with another AI: Claude plans it, with the Claude key from the Vault.
            if mode == .task, !(provider is ClaudeProvider), let name = BuddySettings.keyName("claude") {
                let key: String? = await withCheckedContinuation { c in readKey(name) { c.resume(returning: $0) } }
                if Task.isCancelled { return }
                guard let key else { return end(L("Couldn't read \(name) from the Vault.", "Không đọc được \(name) từ Két."), missed: text) }
                return await plan(text, key)
            }
            if let t = provider as? ToolProvider { return await runTool(text, t) }
            if !provider.needsKey {
                // oMLX may have been given a key of its own.
                guard let keyName, provider is LocalProvider else { return await talk(text, "") }
                let key: String? = await withCheckedContinuation { c in readKey(keyName) { c.resume(returning: $0) } }
                return Task.isCancelled ? () : await talk(text, key ?? "")
            }
            guard let keyName else { return end(nil) }
            let key: String? = await withCheckedContinuation { c in readKey(keyName) { c.resume(returning: $0) } }
            if Task.isCancelled { return }
            if let key {
                guard let own = provider.usable(key) else {
                    return drop(key: L("\(keyName) is not an \(provider.company) key, so I didn't send it. Pick or add another one below.", "\(keyName) không phải khoá của \(provider.company) nên tôi không gửi đi. Chọn hoặc thêm khoá khác ở bên dưới."), text)
                }
                if mode == .task { await plan(text, own) }
                else if let claude = provider as? ClaudeProvider, BuddySettings.knowsMac { await look(text, own, claude) }
                else { await talk(text, own) }
            } else { end(L("Couldn't read \(keyName) from the Vault. Pick another key from the ⋯ menu.", "Không đọc được \(keyName) từ Két. Chọn khoá khác trong menu ⋯."), missed: text) }
        }
    }

    /// Stops an answer, or the task.
    func stop() {
        if let run { return run.stop() }
        guard busy else { return }
        work?.cancel()
        settle(stopped: true)
        end(L("Stopped.", "Đã dừng."))
    }

    /// No step is left spinning once the answer ends, whatever ended it.
    private func settle(stopped: Bool = false) {
        for i in lines.indices where lines[i].looking {
            lines[i].looking = false
            for j in lines[i].steps.indices where lines[i].steps[j].state == .running { lines[i].steps[j].state = stopped ? .stopped : .failed }
        }
        lines.removeAll { $0.who == .buddy && $0.text.isEmpty && $0.steps.isEmpty && $0.thought.isEmpty && $0.actions.isEmpty && $0.offers.isEmpty }
    }

    /// A button under an answer was pressed. It is checked again now, then opened.
    func press(_ id: ActionOffer.ID) {
        guard let i = lines.firstIndex(where: { $0.actions.contains { $0.id == id } }), let j = lines[i].actions.firstIndex(where: { $0.id == id }),
              lines[i].actions[j].state == .open else { return }
        if let t = twinResult, t.id == id { TwinHands.show(t.at); lines[i].actions[j].state = .done; return }
        lines[i].actions[j].state = perform(lines[i].actions[j])
    }

    /// "New conversation": a clean page. The old one can come back for 8 seconds, then it is gone, as Clear does.
    func startOver() {
        guard !busy, run == nil, !lines.isEmpty else { return }
        putAway = (lines, turns)
        lines = []; turns = []; missed = nil
        Self.forgetSaved()
        putAwayEnd?.cancel()
        putAwayEnd = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.putAway = nil }
        }
    }
    func bringBack() {
        guard let p = putAway, lines.isEmpty, !busy else { return }
        lines = p.lines; turns = p.turns; putAway = nil; putAwayEnd?.cancel()
        keep()
    }

    func clear() {
        guard !busy, run == nil else { return }
        lines = []; turns = []; missed = nil; putAway = nil
        Self.forgetSaved()
    }

    func shutDown() {
        voice.shutDown(); talking.stop()
        run?.stop(); work?.cancel()
        run = nil; busy = false; lines = []; turns = []; draft = ""
    }

    private func say(_ who: Line.Who, _ text: String) { lines.append(Line(who: who, text: text, mode: mode)); onGrowth() }

    /// `missed`: the question went unanswered, so the note offers to ask it again.
    private func end(_ note: String?, flash: Mood? = nil, missed text: String? = nil) {
        busy = false
        if let note { say(.note, note) }
        if let text, note != nil { missed = (text, mode); lines[lines.count - 1].again = true }
        if run == nil { mode = .talk }
        onMood(nil, flash)
        keep()
    }

    /// Forgets which key was chosen, so the key card comes back in place of the text box. The question is kept.
    private func drop(key note: String, _ text: String) {
        choose(key: nil)
        if draft.isEmpty { draft = text }
        end(note, flash: .worried)
    }

    // MARK: Talking

    private func talk(_ text: String, _ key: String) async {
        let here = provider.stays
        let asked = ChatTurn.outgoing(turns, here: here) + [ChatTurn(role: .user, text: text, here: here)]
        var answer = "", note: String?, bad = false, at: Int?, shownAt = 0.0, meter = AIMeter(), sent = false, ended = false
        let source = provider.id
        defer { if sent { AISpend.shared.add(meter, id: source, stays: here) } }   // a stopped answer was paid for too
        // A question about the Mac's numbers: the cards come at once, and the model is told not to read them out again.
        let cards = MacFacts.cards(BuddyRouter.questions(text), readings())
        if !cards.isEmpty { say(.buddy, ""); at = lines.count - 1; lines[lines.count - 1].facts = cards }
        let system = prompt(false) + (cards.isEmpty ? "" : "\n\n" + MacFacts.told(cards))
        do {
            let (bytes, response) = try await (here ? LocalAI.session : ClaudeBrain.session).bytes(for: try provider.chatRequest(asked, key: key, system: system))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 200 {
                var body = Data()
                for try await b in bytes { body.append(b); if body.count > 20_000 { break } }
                let why = provider.problem(status: status, body: body)
                if !provider.needsKey { await checkHere(); if Task.isCancelled { return } }   // the model may be gone
                return provider.needsKey && ChatProviders.refused(status) ? drop(key: why, text) : end(why, flash: .worried, missed: text)
            }
            sent = true
            reading: for try await line in bytes.lines {
                meter.take(line)
                if !ended {
                    switch provider.read(line: line) {
                    case nil: break
                    case .text(let t)?:
                        answer += t; stream(answer, &at, &shownAt)
                    case .end(let n)?:
                        note = n; ended = true
                        // The counts may follow the last words. A server that sends none and stays open is not waited for.
                        if !meter.done { let task = bytes.task; Task { try? await Task.sleep(for: .seconds(2)); task.cancel() } }
                    case .failed(let n)?: note = n; bad = true; break reading
                    }
                }
                if ended, meter.done { break reading }
            }
        } catch where ended {
        } catch {
            if Task.isCancelled { return }
            note = L("Couldn't reach \(provider.company): \(error.localizedDescription)", "Không kết nối được \(provider.company): \(error.localizedDescription)"); bad = true
            if !provider.needsKey { await checkHere(); if Task.isCancelled { return } }
        }
        if Task.isCancelled { return }
        write(answer, at, bad: bad)
        // Only whole exchanges are remembered, so the next question never follows half an answer. The model sees its commands.
        if !bad, !answer.isEmpty { turns = Array((asked + [ChatTurn(role: .assistant, text: answer, here: here)]).suffix(Self.keptTurns)) }
        if answer.isEmpty, note == nil { note = L("No answer came back. Try again.", "Không có câu trả lời. Hãy thử lại.") }
        end(note, flash: bad ? .worried : nil, missed: bad || answer.isEmpty ? text : nil)
    }

    /// The answer so far, on its line; the line begins with the first words there are to show.
    private func stream(_ answer: String, _ at: inout Int?, _ shownAt: inout Double) {
        // About 15 times a second is as fast as anyone reads; the rest would only redraw. Commands stay hidden.
        let now = ProcessInfo.processInfo.systemUptime
        if let at { if now - shownAt > 0.066 { lines[at].text = BuddyMarks.split(answer).shown; shownAt = now } } else {
            let words = BuddyMarks.split(answer).shown
            if !words.isEmpty { say(.buddy, words); at = lines.count - 1; onMood(.talking, nil) }
        }
    }

    /// The whole answer, on its line: the words without their commands, and under them what the commands stand for.
    /// `at`: the line it was streaming into; nil when it had no words to show, only commands.
    private func write(_ answer: String, _ at: Int?, bad: Bool) {
        let split = BuddyMarks.split(answer, habit: Habits.title, unknown: Habits.unknown)
        var at = at
        if let at { lines[at].text = split.shown } else if !bad, split != BuddyMarks.Split(shown: split.shown) { say(.buddy, split.shown); at = lines.count - 1 }
        guard let at else { return }
        if !bad { dress(&lines[at], split) }
        if !lines[at].text.isEmpty { lines[at].by = Self.by(modelName) }
    }

    // MARK: An AI tool on this Mac (its own sign-in)

    private func runTool(_ text: String, _ p: ToolProvider) async {
        guard let path = p.tool.path() else {
            return end(L("\(p.tool.name) isn't installed on this Mac.", "Máy này chưa cài \(p.tool.name)."), flash: .worried, missed: text)
        }
        let asked = ChatTurn.outgoing(turns, here: false)
        let run = ToolRun()
        let args = p.tool.arguments(prompt: CLITool.prompt(asked, text), system: prompt(false), model: p.model, effort: effort)
        var answer = "", note: String?, bad = false, at: Int?, shownAt = 0.0, meter = AIMeter()
        defer { if !meter.uses.isEmpty || !answer.isEmpty { AISpend.shared.add(meter, id: p.id) } }
        await withTaskCancellationHandler {
            do {
                reading: for try await line in try run.lines(path, args) {
                    meter.take(line)
                    switch p.read(line: line) {
                    case nil: continue
                    case .text(let t)?:
                        answer += t; stream(answer, &at, &shownAt)
                    case .end(let n)?: note = n; break reading
                    case .failed(let n)?: note = n; bad = true; break reading
                    }
                }
            } catch {
                note = L("Couldn't start \(p.tool.name): \(error.localizedDescription)", "Không chạy được \(p.tool.name): \(error.localizedDescription)"); bad = true
            }
        } onCancel: { run.stop() }
        if Task.isCancelled { return }
        let status = await Task.detached { run.finish() }.value
        let complaint = run.complaint
        if answer.isEmpty, note == nil {
            note = complaint.isEmpty ? L("No answer came back. Try again.", "Không có câu trả lời. Hãy thử lại.") : String(complaint.prefix(300))
            bad = true
        }
        if status != 0, answer.isEmpty { bad = true }
        answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        write(answer, at, bad: bad)
        if !bad, !answer.isEmpty { turns = Array((asked + [ChatTurn(role: .user, text: text), ChatTurn(role: .assistant, text: answer)]).suffix(Self.keptTurns)) }
        let out = bad && (CLITool.signedOut(note ?? "") || CLITool.signedOut(complaint))
        if out { note = L("\(p.tool.name) needs you to sign in.", "\(p.tool.name) cần bạn đăng nhập.") }
        end(note, flash: bad ? .worried : nil, missed: bad || answer.isEmpty ? text : nil)
        if out, lines.last?.who == .note { lines[lines.count - 1].picks = [Pick(label: L("Sign in", "Đăng nhập"), act: .login(p.tool), main: true)] }
    }

    // MARK: Answered here: commands, setting up, no AI

    private func reply(_ text: String, _ mark: Line.Mark? = nil, card: AnswerCard? = nil, picks: [Pick] = []) {
        var l = Line(who: .buddy, text: text, mode: mode); l.picks = picks; l.mark = mark; l.card = card
        lines.append(l); onGrowth(); keep()
    }

    private func follow(_ r: BuddyRoute, _ text: String) {
        switch r {
        case .command(let c):
            switch c {
            case .new: startOver()
            case .clear: clear()
            case .task:
                // "/task open Downloads": a task for sure, without waiting for the AI to tell.
                let rest = text.split(separator: " ", maxSplits: 1).dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                if canTask {
                    if rest.isEmpty || !ready && provider.canAct { reply(L("Type /task and what to do. Or just say it: I tell a task from a question.", "Gõ /task kèm việc cần làm. Hoặc cứ nói thẳng, tôi tự phân biệt việc với câu hỏi.")) }
                    else { mode = .task; ask(rest) }
                } else {
                    say(.me, text); cannotTask()
                }
            case .ai:
                // "/ai other localhost:1234 qwen3": a server that speaks the OpenAI format.
                let f = text.split(separator: " ").map(String.init)
                if f.count >= 4, f[1].lowercased() == "other", let base = OtherProvider.base(f[2]) {
                    BuddySettings.other = (base, f[3...].joined(separator: " "))
                    return use("other", said: text)
                }
                say(.me, text); setup()
            case .model: picker = .model
            case .focus:
                say(.me, text)
                switch FocusWords.minutes(text) {
                case nil: reply(L("Say how many minutes, 1 to 180: /focus 40", "Cho mình số phút, từ 1 tới 180: /focus 40"))
                case 0?: onFocus?(nil); reply(L("Focus timer stopped.", "Đã dừng hẹn giờ tập trung."), .done)
                case let m?: onFocus?(m); reply(L("Focusing for \(m) minutes.\n\n> The countdown is beside me. I keep tips for later.", "Tập trung \(m) phút nhé.\n\n> Đồng hồ ở cạnh mình, mẹo vặt để sau."), .set)
                }
            case .offline: use("offline", said: text)
            case .weather, .news, .follow: if let o = OutsideAsk.command(c, text) { answer(o, text, command: true) }
            case .scene:
                let rest = text.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
                if let s = HolidayWords.named(rest) { return follow(.scene(s), text) }
                say(.me, text); reply(L("Which one?", "Bạn muốn xem cảnh nào?"), card: OfflineAnswer.sceneCard)
            case .start: say(.me, text); welcome(again: true)
            case .help: say(.me, text); reply(OfflineAnswer.help, card: OfflineAnswer.helpCard(habits: Habits.store != nil))
            }
        case .use(let id): use(id, said: text)
        case .setup: say(.me, text); setup()
        case .terminal:
            say(.me, text); reply(L("The terminal is open.", "Terminal mở rồi nhé."), .done)
            openTerminal()
        case .scene(let s):
            say(.me, text)
            let a = onScene?(s) ?? .notNow
            var l = Line(who: .buddy, text: [.playing, .chatCloses].contains(a) ? HolidayWords.back(s) + " " + a.words : a.words, mode: mode)
            l.by = Self.by(L("On this Mac", "Trên máy này"))
            lines.append(l); onGrowth(); keep()
        case .mac(let qs):
            say(.me, text)
            let habits = Habits.store != nil
            var l = qs.isEmpty ? Line(who: .buddy, text: OfflineAnswer.cannot, mode: mode) : answered(qs)
            l.picks = qs.isEmpty
                ? OfflineAnswer.closest(text, habits: habits).map { Pick(label: $0, act: .say($0)) } + [Pick(label: L("Connect an AI", "Kết nối AI"), act: .use("setup"), main: true)]
                : OfflineAnswer.next(after: qs, habits: habits).map { Pick(label: $0, act: .say($0)) }
            l.by = L("Offline · nothing sent anywhere", "Ngoại tuyến · không gửi gì ra ngoài")
            lines.append(l); onGrowth(); keep()
        }
    }

    // MARK: Weather, news and following (BuddyOutside.swift): no AI, and nothing of it goes to one

    var outside: BuddyOutside?
    /// The line that asked what to follow. It counts only while it is the last one, with its choices still there.
    private var topicLine: UUID?
    var choosingTopic: Bool { lines.last.map { $0.id == topicLine && !$0.picks.isEmpty } ?? false }
    /// Switches a part on or off, with what goes with it (the strip). Set by the controller.
    var onOutside: (OutsidePart, Bool) -> Void = { BuddyOutside.set($0, $1) }

    /// `command`: a city typed after /weather is kept; one asked about in passing is not.
    func answer(_ o: OutsideAsk, _ text: String, said: Bool = true, command: Bool = false) {
        guard let outside else { return }
        if o == .choosing, choosingTopic { return }   // asked already, and still waiting
        if said { say(.me, text) }
        let part: OutsidePart = switch o { case .weather: .weather; case .news: .news; default: .follow }
        if !BuddyOutside.isOn(part) {
            if case .unfollow = o {} else {
                // The first time, who gets to know what is said before anything is sent.
                let city = part == .weather && o == .weather(nil) ? BuddyOutside.city?.name : nil
                return reply(L("\(part.name) is off. \(part.told)", "\(part.name) đang tắt. \(part.told)") + (city.map { L(" I'll start with \($0); /weather and a city changes it.", " Mình sẽ lấy \($0) trước; gõ /weather kèm tên thành phố để đổi.") } ?? ""), .needs,
                             picks: [Pick(label: L("Turn on \(part.name.lowercased())", "Bật \(part.name.lowercased())"), act: .outside(part, then: command && o != .weather(nil) && part == .weather ? .weather("/" + (Self.place(o) ?? "")) : o), main: true)])
            }
        }
        if o == .choosing || o == .following && outside.follows.isEmpty { return askTopic() }
        var wait = Line(who: .buddy, text: "", mode: mode)
        wait.looking = true
        let id = wait.id
        lines.append(wait); onGrowth()
        func done(_ change: (inout Line) -> Void) {
            guard let i = lines.firstIndex(where: { $0.id == id }) else { return }   // cleared meanwhile
            lines[i].looking = false; lines[i].text = ""
            change(&lines[i]); onGrowth(); keep()
        }
        let offline = L("I can't reach it now. Check the network and ask again.", "Mình chưa kết nối được. Kiểm tra mạng rồi hỏi lại nhé.")
        Task { [weak self] in
            guard let self else { return }
            let now = Date().timeIntervalSince1970
            switch o {
            case .weather(let typed):
                // "/Huế": typed after the command, before the part was on.
                let keep = command || typed?.hasPrefix("/") == true, place = typed.map { $0.hasPrefix("/") ? String($0.dropFirst()) : $0 }
                var w: Weather?, changed = false
                if let place, !place.isEmpty {
                    switch await BuddyOutside.find(place) {
                    case .offline: return done { $0.text = offline }
                    case .unknown: return done { $0.text = L("I don't know a place called “\(place)”.", "Mình không tìm thấy nơi nào tên “\(place)”.") }
                    case .found(let c):
                        if keep { changed = BuddyOutside.city != c; BuddyOutside.city = c; w = await outside.freshWeather() } else { w = await BuddyOutside.forecast(c) }
                    }
                } else {
                    guard BuddyOutside.city != nil else { return done { $0.text = L("Which city? Type /weather and its name.", "Bạn ở thành phố nào? Gõ /weather kèm tên nhé.") } }
                    w = await outside.freshWeather()
                }
                guard let w else { return done { $0.text = offline } }
                let a = w.answer(Date().timeIntervalSince1970, ahead: OutsideAsk.ahead(text))
                done {
                    $0.text = a.text + (changed ? L(" I'll keep to this city from now on.", " Từ giờ mình theo thành phố này.") : "")
                    $0.facts = a.facts; $0.card = a.card; $0.by = Self.by("Open-Meteo", at: Date(timeIntervalSince1970: w.at))
                }
            case .news:
                guard let n = await outside.readNews() else { return done { $0.text = offline } }
                guard !n.items.isEmpty else { return done { $0.text = L("Nothing new on the topics you picked in the last three days.", "Ba ngày qua chưa có tin nào về chủ đề bạn chọn.") } }
                done {
                    $0.text = L("The latest headlines. Press one to read it.", "Tin mới nhất đây. Bấm vào tin để đọc.")
                    $0.card = AnswerCard(rows: n.items.map { $0.row(now) }); $0.by = Self.by(L("From the news sites", "Từ các trang báo"), at: Date(timeIntervalSince1970: n.at))
                }
            case .choosing: break   // asked above
            case .following, .reading:
                await outside.readFollows()
                var all = outside.follows, only: Follow?
                if case .reading(let name) = o {
                    guard let i = Follow.named(name, in: all) else { return done { $0.text = L("You don't follow “\(name)”.", "Bạn không theo dõi “\(name)”.") } }
                    only = all[i]; all = [all[i]]
                }
                let n = all.reduce(0) { $0 + $1.fresh.count }
                outside.looked(only?.url)
                done {
                    let about = only.map { "\($0.name): " } ?? ""
                    $0.text = all.allSatisfy(\.latest.isEmpty) ? about + L("nothing to read yet.", "chưa có tin nào để đọc.")
                        : n > 0 ? about + L("\(n) new since you last looked.", "có \(n) tin mới từ lần xem trước.") : about + L("nothing new. The latest:", "chưa có gì mới. Gần nhất là:")
                    if about.isEmpty { $0.text = $0.text.prefix(1).uppercased() + $0.text.dropFirst() }
                    if let only { $0.picks = [Pick(label: L("Stop following", "Bỏ theo dõi"), act: .say("/follow stop \(only.name)"))] }
                    else if all.count < Follow.most { $0.picks = [Pick(label: L("Follow something else", "Theo dõi thêm"), act: .outside(.follow, then: .choosing))] }
                    $0.card = all.allSatisfy(\.latest.isEmpty) ? nil : Follow.card(all, now: now); $0.by = Self.by(L("Read by the app", "App tự đọc"), at: Date(timeIntervalSince1970: all.compactMap(\.readAt).min() ?? now))
                }
            case .follow(let what):
                let r = await outside.add(what)
                done {
                    switch r {
                    case .ok(let f):
                        $0.mark = .done
                        $0.text = L("Following \(f.name). I look every hour and speak up when there is something new. To read it any time: /follow.", "Đã theo dõi \(f.name). Mỗi giờ mình xem một lần, có tin mới thì báo. Muốn đọc lúc nào thì gõ /follow.")
                        $0.card = f.latest.isEmpty ? nil : AnswerCard(rows: f.latest.prefix(3).map { $0.row(now) })
                        $0.picks = [Pick(label: L("Stop following", "Bỏ theo dõi"), act: .say("/follow stop \(f.name)")),
                                    Pick(label: L("Follow something else", "Theo dõi thêm"), act: .outside(.follow, then: .choosing))]
                    case .already(let name):
                        $0.text = L("You already follow \(name).", "Bạn đang theo dõi \(name) rồi.")
                        $0.picks = [Pick(label: L("Read the latest", "Đọc tin gần nhất"), act: .outside(.follow, then: .reading(name)), main: true)]
                    case .full: $0.text = L("That's \(Follow.most) already, the most I follow. Stop one first.", "Đã đủ \(Follow.most) mục, bỏ bớt một mục trước nhé.")
                    case .notFeed: $0.text = L("There is no RSS or Atom feed at that address.", "Địa chỉ này không có nguồn tin RSS hay Atom.")
                    case .offline: $0.text = offline
                    case .empty: $0.text = L("Type a topic after /follow.", "Gõ chủ đề sau /follow nhé.")
                    }
                }
            case .unfollow(let what):
                let name = outside.drop(what)
                done {
                    $0.mark = name == nil ? nil : .done
                    $0.text = name.map { L("Stopped following \($0).", "Đã bỏ theo dõi \($0).") } ?? L("You don't follow “\(what)”.", "Bạn không theo dõi “\(what)”.")
                }
            }
        }
    }
    /// What to follow: examples to press, or a topic typed as it is. Nothing is sent until one is picked.
    private func askTopic() {
        reply(L("What do you want to follow? Type a topic, a feed link, or a GitHub project. \(OutsidePart.follow.told)", "Bạn muốn theo dõi gì? Gõ chủ đề, link RSS hoặc dự án GitHub. \(OutsidePart.follow.told)"),
              picks: Follow.examples.filter { Follow.named($0, in: outside?.follows ?? []) == nil }.map { Pick(label: $0, act: .say("/follow \($0)")) } + [Pick(label: L("Later", "Để sau"), act: .none)])
        topicLine = lines.last?.id
    }
    private static func place(_ o: OutsideAsk) -> String? { if case .weather(let c) = o { c } else { nil } }

    /// An answer with no AI: the words, the numbers as cards, and a list where there is one to show.
    private func answered(_ qs: [MacQuestion]) -> Line {
        let looks = Dictionary(uniqueKeysWithValues: Set(qs).compactMap { q in Self.lookup(q).map { (q, $0) } })
        let (cards, words) = OfflineAnswer.reply(qs, readings()) { looks[$0]?.text }
        var l = Line(who: .buddy, text: words, mode: mode)
        l.facts = cards
        let lists = qs.compactMap { looks[$0]?.card }
        if !lists.isEmpty { l.card = AnswerCard(rows: lists.flatMap(\.rows), tags: lists.flatMap(\.tags), note: lists.map(\.note).filter { !$0.isEmpty }.joined(separator: " ")) }
        l.today = qs.contains(.habits) && Habits.store != nil
        return l
    }

    /// The answers that read the Mac a little more than the strip does.
    static func lookup(_ q: MacQuestion) -> AnswerLook? {
        switch q {
        case .habits:
            BuddyPlan.shared.refresh()
            return BuddyPlan.shared.plan.map { AnswerLook(text: $0.headline + ".") } ?? AnswerLook(text: Habits.why("UNREADABLE"))
        case .devtools: return AnswerLook(text: OfflineAnswer.text(.devtools, BuddyReading()), card: OfflineAnswer.parts)
        case .ports:
            let l = Ports.list().filter { !$0.system }.sorted { $0.dev != $1.dev ? $0.dev : $0.port < $1.port }   // your own servers first
            guard !l.isEmpty else { return AnswerLook(text: L("No server is open on a port.", "Không có máy chủ nào đang mở cổng.")) }
            let rows = l.prefix(6).map { p in
                AnswerCard.Row(icon: p.local ? "laptopcomputer" : "network", title: ":\(p.port)",
                               detail: [p.name, p.info.repo ?? p.info.app ?? "", p.local ? L("this Mac only", "chỉ máy này") : L("open to the network", "mở ra mạng")].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            return AnswerLook(text: l.count == 1 ? L("One port is open.", "Đang mở 1 cổng.") : L("\(l.count) ports are open.", "Đang mở \(l.count) cổng."),
                              card: AnswerCard(rows: Array(rows), note: l.count > 6 ? L("\(l.count - 6) more on the Ports page.", "Còn \(l.count - 6) cổng nữa ở trang Cổng.") : ""))
        case .network:
            let n = SystemSampler.net()
            guard n.primary != nil else { return AnswerLook(text: L("This Mac is not on a network.", "Máy đang không nối mạng.")) }
            var rows = [AnswerCard.Row(icon: n.wifi == nil ? "cable.connector" : "wifi", title: L("Connection", "Kết nối"), value: n.kind)]
            if let w = n.wifi { rows.append(.init(icon: "speedometer", title: L("Link speed", "Tốc độ liên kết"), value: "\(Int(w.txRate)) Mbps")) }
            rows += n.addresses.prefix(3).map { .init(icon: "number", title: "IP \($0.label)", value: $0.ip) }
            if let r = n.router { rows.append(.init(icon: "wifi.router", title: "Router", value: r)) }
            if let d = n.dns.first { rows.append(.init(icon: "text.magnifyingglass", title: "DNS", value: d)) }
            return AnswerLook(text: L("Connected by \(n.kind).", "Đang nối mạng qua \(n.kind)."), card: AnswerCard(rows: rows))
        case .busy:
            guard let top = BuddyLookup.busiest(byMemory: false)?.filter({ $0.name != "ps" }).prefix(5), let first = top.first else { return nil }
            let most = max(first.cpu, 1)
            return AnswerLook(text: L("\(first.name) uses the most right now.", "\(first.name) đang dùng nhiều nhất."),
                              card: AnswerCard(rows: top.map { p in
                                  .init(icon: "cpu", title: p.name, detail: "RAM " + MacFacts.bytes(Double(p.kb) * 1024), value: "\(Int(p.cpu.rounded()))%", share: p.cpu / most)
                              }, note: L("CPU: 100% is one core.", "CPU: 100% là một nhân.")))
        case .apps:
            let names = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName)
            guard !names.isEmpty else { return nil }
            let unique = names.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            return AnswerLook(text: L("\(unique.count) apps are open.", "Đang mở \(unique.count) app."),
                              card: AnswerCard(tags: Array(unique.prefix(18)), note: unique.count > 18 ? L("and \(unique.count - 18) more", "và \(unique.count - 18) app nữa") : ""))
        default: return nil
        }
    }

    /// The ways to connect, as buttons: what is on this Mac first.
    func setup() {
        var picks: [Pick] = []
        for c in Connection.all where c.id != provider.id {
            switch c.kind {
            case .tool(let t): if t.checked, t.path() != nil { picks.append(Pick(label: c.name, act: .use(c.id))) }
            case .port: if (ToolCheck.portModels ?? 0) > 0 { picks.append(Pick(label: c.name, act: .use(c.id))) }
            case .key: picks.append(Pick(label: c.name, act: .use(c.id)))
            case .here: if !LocalAI.shared.names(c.engine).isEmpty || LocalAI.shared.state(c.engine) == .locked { picks.append(Pick(label: c.name, act: .use(c.id))) }
            case .server: if !BuddySettings.other.address.isEmpty { picks.append(Pick(label: c.name, act: .use(c.id))) }
            case .none: picks.append(Pick(label: c.name, act: .use(c.id)))
            }
        }
        if !picks.isEmpty { picks[0].main = true }
        reply(L("Which AI should answer?", "Chọn AI trả lời nhé:"), picks: picks)
    }

    /// Switches to a way of connecting, and says what is still missing, if anything.
    func use(_ id: String, said: String? = nil) {
        if let said { say(.me, said) }
        if id == "setup" { return setup() }
        if !free { stop() }   // another AI mid-answer: the answer stops, the pick goes through
        guard let c = Connection.all.first(where: { $0.id == id }) else { return }
        let last = BuddySettings.lastModel(id)
        switch c.kind {
        case .tool(let t):
            guard t.checked else { return reply(L("\(t.name) isn't supported yet.", "Chưa hỗ trợ \(t.name)."), .needs) }
            guard t.path() != nil else { return reply(L("\(t.name) isn't installed on this Mac.", "Máy này chưa cài \(t.name)."), .needs) }
            checkTools()
            choose(provider: ToolProvider(tool: t, model: last).pick)
            reply(L("Done: \(t.name) answers now, with your own plan.", "Xong: giờ \(t.name) trả lời, dùng gói của bạn."), .done)
        case .port:
            Task { [weak self] in
                await ToolCheck.port()
                guard let self else { return }
                let list = BuddySettings.models("port")
                guard ToolCheck.portModels != nil else { return self.reply(L("The AI port isn't running. Turn on NOW Server in the menu bar.", "Cổng AI chưa chạy. Bật Server NOW ở thanh menu."), .needs) }
                guard let m = last.flatMap({ list.contains($0) ? $0 : nil }) ?? list.first else {
                    return self.reply(L("The AI port has no model yet. Plug one in under the AI port tab.", "Cổng AI chưa có model. Cắm model ở tab Cổng AI."), .needs, picks: [Pick(label: L("Open Settings", "Mở Cài đặt"), act: .settings, main: true)])
                }
                self.choose(provider: PortProvider(model: m).pick)
                self.modelsTick += 1
                self.reply(L("Done: the AI port answers, with \(m). Change the model under the box.", "Xong: Cổng AI trả lời, dùng \(m). Đổi model ở nút dưới ô gõ."), .done)
            }
        case .key:
            choose(provider: id == "claude" ? (last ?? ClaudeModel.opus.rawValue) : id == "groq" ? GroqProvider(model: last).pick : OpenRouterProvider(model: last).pick)
            if keyName == nil {
                reply(L("\(c.name) needs an API key.", "\(c.name) cần khoá API."), .needs, picks: [Pick(label: L("Add a key", "Thêm khoá"), act: .key, main: true)])
            } else {
                reply(L("Done: \(c.name) answers now.", "Xong: giờ \(c.name) trả lời."), .done)
                loadModels()
            }
        case .here:
            let e = c.engine, have = LocalAI.shared.names(e)
            guard let m = LocalAI.start(saved: last, have: have, elsewhere: BuddySettings.lastModel(e.other.rawValue)) else {
                // The card under the chat says what is missing, and takes the key.
                // The model used last is gone: the card lists what there is, nothing is picked in its place.
                if LocalAI.shared.state(e) == .locked || !have.isEmpty { return choose(provider: LocalProvider(engine: e, model: last).pick) }
                let there = LocalAI.shared.names(e.other)
                return reply(L("\(e.name) isn't running, or has no model to chat with.", "\(e.name) chưa chạy hoặc chưa có mô hình trò chuyện."), .needs,
                             picks: there.isEmpty ? [] : [Pick(label: L("Use \(e.other.name)", "Dùng \(e.other.name)"), act: .use(e.other.rawValue), main: true)])
            }
            choose(provider: LocalProvider(engine: e, model: m).pick)
            reply(L("Done: \(m) answers, on this Mac.", "Xong: \(m) trả lời, ngay trên máy này."), .done)
        case .server:
            let o = BuddySettings.other
            guard !o.address.isEmpty, !o.model.isEmpty else {
                return reply(L("Type: /ai other <address> <model>, e.g. /ai other localhost:1234 qwen3", "Gõ: /ai other <địa chỉ> <mô hình>, VD: /ai other localhost:1234 qwen3"), .needs)
            }
            choose(provider: "other")
            reply(L("Done: \(o.model) at \(URL(string: o.address)?.host ?? o.address) answers now.", "Xong: \(o.model) ở \(URL(string: o.address)?.host ?? o.address) trả lời."), .done)
        case .none:
            choose(provider: "offline")
            reply(L("Offline: no AI. I answer simple things about this Mac.", "Ngoại tuyến: không dùng AI. Mình trả lời câu đơn giản về máy."), .done)
        }
    }

    func pressed(_ p: Pick) {
        switch p.act {
        case .use(let id): use(id)
        case .login(let t): Self.signIn(t)
        case .key: onAddKey()
        case .settings: openSettings()
        case .tasksOn:
            BuddySettings.agent = true; agentOn = true
            reply(L("Done. Just say what to do.", "Xong. Cứ nói việc cần làm."), .done)
        case .tour(let step): tour(step, from: p.id)
        case .outside(let part, let then):
            if let i = lines.lastIndex(where: { $0.picks.contains { $0.id == p.id } }) { lines[i].picks = [] }
            if !BuddyOutside.isOn(part) { onOutside(part, true) }
            answer(then, "", said: false)
        case .say(let words):
            guard free, run == nil else { return }
            if let i = lines.lastIndex(where: { $0.picks.contains { $0.id == p.id } }) { lines[i].picks = [] }
            draft = words; send()
        case .habit(let offer):
            guard let i = lines.lastIndex(where: { $0.picks.contains { $0.id == p.id } }) else { return }
            lines[i].picks = []; lines[i].ask = nil
            if let title = Habits.title(offer: offer) { lines[i].offers.append(Offer(change: .habit(offer: offer, title: title))) }
            else { say(.note, L("That one can't take this change either.", "Thói quen này cũng không đổi được như vậy.")) }
            keep()
        case .none:
            if let i = lines.lastIndex(where: { $0.picks.contains { $0.id == p.id } }) { lines[i].picks = []; lines[i].ask = nil }
        }
    }

    /// What the answer's marks become under it: buttons, the draft card, answers to press, and a question when an offer
    /// named a habit the person does not have.
    private func dress(_ l: inout Line, _ split: BuddyMarks.Split) {
        l.offers = split.changes.map { Offer(change: $0) }
        if let d = split.draft { l.draft = Draft(habit: d) }
        var picks = split.suggestions.map { Pick(label: $0, act: .say($0)) }
        if let u = split.unsure.first {
            let names = Habits.today().filter { $0.state != "paused" }.map(\.text)
            let near = BuddyMarks.near(u.habit, names)
            if !near.isEmpty {
                l.ask = L("I'm not sure which habit “\(u.habit)” is. Pick it:", "Mình chưa rõ “\(u.habit)” là thói quen nào. Chọn giúp mình:")
                picks = near.compactMap { n in BuddyMarks.retarget(u.offer, to: n).map { Pick(label: n, act: .habit(offer: $0)) } }
                    + [Pick(label: L("None of these", "Không phải cái nào"), act: .none)]
            }
        }
        l.picks = picks
    }


    // MARK: First steps

    /// Said once, the first time the chat opens on an empty page: what works right away, and one button for each next step.
    func welcome(again: Bool = false) {
        guard again || !BuddySettings.welcomed && lines.isEmpty && run == nil else { return }
        BuddySettings.welcomed = true
        reply(L("### Hi, I'm \(look.character.name)\nI keep your day's habits above, and answer about this Mac right away, no AI needed.",
                "### Chào bạn, mình là \(look.character.name)\nMình giữ lịch thói quen hôm nay ở phía trên, và trả lời ngay về máy này, chưa cần AI."),
              picks: [Pick(label: L("How is my Mac?", "Xem máy thế nào"), act: .tour(.mac), main: true),
                      Pick(label: L("Change character", "Đổi nhân vật"), act: .tour(.look)),
                      Pick(label: L("Skip", "Bỏ qua"), act: .tour(.done))])
    }

    private func tour(_ step: Pick.Tour, from pick: Pick.ID) {
        // A step is taken once: its buttons go, the words stay.
        if let i = lines.lastIndex(where: { $0.picks.contains { $0.id == pick } }) { lines[i].picks = [] }
        switch step {
        case .mac:
            say(.me, L("How is my Mac?", "Máy đang thế nào?"))
            lines.append(answered([.status])); onGrowth(); keep()
            nextStep()
        case .look:
            choosing = true
            nextStep()
        case .ai: setup()
        case .done:
            reply(L("Type / any time for commands. /start shows this again.", "Gõ / bất cứ lúc nào để xem lệnh. /start để xem lại phần này."))
        }
    }

    /// Without an AI only simple questions get answers: say so once, with the way to connect one.
    private func nextStep() {
        if provider is OfflineProvider {
            reply(L("To ask anything at all, connect an AI.", "Muốn hỏi gì cũng được thì kết nối một AI."),
                  picks: [Pick(label: L("Connect an AI", "Kết nối AI"), act: .tour(.ai), main: true), Pick(label: L("Later", "Để sau"), act: .tour(.done))])
        } else {
            reply(L("Ask me anything, or press a question below. Type / for commands.", "Hỏi mình gì cũng được, hoặc bấm câu hỏi bên dưới. Gõ / để xem lệnh."))
        }
    }
    /// Tasks are planned by Claude with your Claude key, whichever AI you chat with.
    var canTask: Bool { agentOn && (provider.canAct || BuddySettings.keyName("claude") != nil) }
    /// Why a task cannot be given now, with the one button that fixes it.
    private func cannotTask() {
        if !agentOn {
            reply(L("Giving tasks is off.", "Giao việc đang tắt."), .needs, picks: [Pick(label: L("Turn it on", "Bật giao việc"), act: .tasksOn, main: true)])
        } else {
            reply(L("Tasks are planned by Claude: add a Claude key once.", "Việc do Claude lập kế hoạch: thêm khoá Claude một lần."), .needs, picks: [Pick(label: L("Add a key", "Thêm khoá"), act: .key, main: true)])
        }
    }

    /// Opens Terminal with the tool's own sign-in: Dev Buddy never sees the password or the token.
    static func signIn(_ t: CLITool) {
        guard let path = t.path() else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("devtools-\(t.rawValue)-login.command")
        let line = ([path] + t.login).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
        try? ("#!/bin/zsh\n" + line + "\n").write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: The picker: AI, model, effort

    /// One line under a connection's name: whether it can answer now.
    func status(_ c: Connection) -> (ok: Bool, text: String) { _ = claudeAccount; return c.status() }

    /// The models of the connection in use: id and name.
    var models: [(id: String, name: String)] {
        _ = modelsTick
        let claude = ClaudeModel.allCases.map { (id: $0.rawValue, name: $0.name.replacingOccurrences(of: "Claude ", with: "")) }
        switch provider {
        case is ClaudeProvider: return claude
        case let t as ToolProvider: return t.tool == .claude ? claude : CLITool.models(BuddySettings.models(t.id).joined(separator: "\n"))
        case is PortProvider: return BuddySettings.models("port").map { ($0, $0) }
        case is GroqProvider:
            let l = BuddySettings.models("groq")
            return (l.isEmpty ? [GroqProvider.fallback] : l).map { ($0, $0) }
        case let l as LocalProvider: return LocalAI.shared.names(l.engine).map { ($0, $0) }
        case let o as OtherProvider: return o.model.isEmpty ? [] : [(o.model, o.model)]
        case is OpenRouterProvider:
            return [(OpenRouterProvider.free, L("Any free model", "Tự chọn mô hình miễn phí"))]
                + BuddySettings.models("openrouter").map { l in let f = l.split(separator: "\t", omittingEmptySubsequences: false); return (String(f[0]), f.count > 1 ? String(f[1]) : String(f[0])) }
        default: return []
        }
    }
    var modelID: String? {
        switch provider {
        case let c as ClaudeProvider: c.model.rawValue
        case let t as ToolProvider: t.model
        case let g as GroqProvider: g.model ?? GroqProvider.fallback
        case let p as PortProvider: p.model ?? BuddySettings.models("port").first
        case let l as LocalProvider: l.model
        case let o as OtherProvider: o.model
        case let o as OpenRouterProvider: o.model ?? OpenRouterProvider.free
        default: nil
        }
    }
    /// The pill's words: the model, or the connection when the tool picks its own.
    var modelName: String {
        if let id = modelID { return models.first { $0.id == id }?.name ?? ToolProvider.short(id, .claude) }
        return provider is OfflineProvider ? provider.name : Connection.of(provider).name
    }
    func choose(model id: String) {
        switch provider {
        case is ClaudeProvider: choose(provider: id)
        case let t as ToolProvider: choose(provider: ToolProvider(tool: t.tool, model: id).pick)
        case is GroqProvider: choose(provider: GroqProvider(model: id).pick)
        case is OpenRouterProvider: choose(provider: OpenRouterProvider(model: id).pick)
        case is PortProvider: choose(provider: PortProvider(model: id).pick)
        case let l as LocalProvider: choose(provider: LocalProvider(engine: l.engine, model: id).pick)
        default: break
        }
    }

    /// Up to four other models the person asks most, from every connection that can answer now.
    var often: [(use: ModelUse, by: Connection)] {
        let l = ModelUse.top(BuddySettings.modelsUsed, without: provider.pick).compactMap { u -> (use: ModelUse, by: Connection)? in
            let p = ChatProviders.find(u.pick), c = Connection.of(p)
            return p.pick == u.pick && status(c).ok ? (u, c) : nil
        }
        return Array(l.prefix(4))
    }

    /// Asks the tools what they have: Claude Code's sign-in, Antigravity's and Cursor's models. In the background.
    /// Once a launch, when the picker opens or a tool is chosen: never just because the chat opened.
    func checkTools() {
        ToolCheck.run { [weak self] in self?.claudeAccount = ToolCheck.claude; self?.modelsTick += 1 }
        Task { [weak self] in await ToolCheck.port(); self?.modelsTick += 1 }
    }
    /// Free models of the connection in use, as OpenRouter marks them.
    var freeModels: Set<String> {
        _ = modelsTick
        guard provider is OpenRouterProvider else { return [] }
        return Set(BuddySettings.models("openrouter").compactMap { l in l.hasSuffix("\t1") ? l.split(separator: "\t").first.map(String.init) : nil } + [OpenRouterProvider.free])
    }
    private var modelsAsked: Set<String> = []
    /// The real list of models of the connection in use, once a launch: OpenRouter's is public, Groq's needs its key.
    func loadModels() {
        switch provider {
        case is OpenRouterProvider:
            guard modelsAsked.insert("openrouter").inserted else { return }
            Task { [weak self] in
                guard let (data, r) = try? await ClaudeBrain.session.data(from: OpenRouterProvider.modelsURL), (r as? HTTPURLResponse)?.statusCode == 200 else { self?.modelsAsked.remove("openrouter"); return }
                let rows = OpenRouterProvider.catalog(data)
                if !rows.isEmpty { BuddySettings.setModels(rows, "openrouter") }
                self?.modelsTick += 1
            }
        case is PortProvider: checkPort()
        case is GroqProvider:
            guard modelsAsked.insert("groq").inserted else { return }
            checkGroq()
        case is ToolProvider: checkTools()
        default: break
        }
    }
    /// What the AI port has plugged in. Asked each time: it is on this Mac and answers at once.
    func checkPort() {
        Task { [weak self] in
            await ToolCheck.port()
            self?.modelsTick += 1
        }
    }
    /// Groq's models, read with the chosen key.
    func checkGroq() {
        guard provider is GroqProvider, let keyName else { modelsAsked.remove("groq"); return }
        readKeyQuietly(keyName) { [weak self] key in
            // Locked (needs Touch ID): ask again next time the list opens, by then a send may have unlocked it.
            guard let key else { self?.modelsAsked.remove("groq"); return }
            guard key.hasPrefix("gsk_") else { return }
            var r = URLRequest(url: URL(string: GroqProvider.base + "/models")!, timeoutInterval: 10)
            r.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
            Task { [weak self] in
                guard let (data, _) = try? await ClaudeBrain.session.data(for: r),
                      let list = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["data"] as? [[String: Any]] else { return }
                let ids = list.compactMap { $0["id"] as? String }.filter { !$0.contains("whisper") && !$0.contains("tts") && !$0.contains("guard") }.sorted()
                BuddySettings.setModels(ids, "groq")
                guard let self else { return }
                if (self.provider as? GroqProvider)?.model == nil, !ids.contains(GroqProvider.fallback), let first = ids.first { self.choose(model: first) }
                self.modelsTick += 1
            }
        }
    }
    /// What a short command prints, or nil after 8 seconds or a failure.
    nonisolated static func output(_ path: String, _ args: [String]) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.environment = ToolRun.environment(home: NSHomeDirectory(), path: path); p.currentDirectoryURL = ToolRun.room
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: stop)
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); stop.cancel()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    // MARK: Talking with lookups (Claude, while "knows the Mac" is on)

    /// One question answered in rounds: the model may look things up in Dev Buddy and offer buttons, then answers.
    /// Each lookup is a step shown above the answer. Only the words go into the talk kept for later questions.
    /// The answer's line is found by its id at every change: Stop or a new page may move or remove it meanwhile.
    private func look(_ text: String, _ key: String, _ claude: ClaudeProvider) async {
        var round = ToolRound(talk: ChatTurn.outgoing(turns, here: false), question: text)
        let cards = MacFacts.cards(BuddyRouter.questions(text), readings())
        // The same in every round of this question, so its thinking blocks stay valid.
        let system = prompt(true) + (cards.isEmpty ? "" : "\n\n" + MacFacts.told(cards))
        say(.buddy, "")
        lines[lines.count - 1].facts = cards
        let mine = lines[lines.count - 1].id
        func edit(_ change: (inout Line) -> Void) { if let i = lines.firstIndex(where: { $0.id == mine }) { change(&lines[i]) } }
        func here() -> Line? { lines.first { $0.id == mine } }
        edit { $0.looking = true }
        var said = "", note: String?, bad = false, shownAt = 0.0, thought = "", talking = false, handoff: String?
        let acting = agentOn && claude.canAct
        func show(_ force: Bool = false) {
            let now = ProcessInfo.processInfo.systemUptime
            guard force || now - shownAt > 0.066 else { return }
            let words = BuddyMarks.split(said).shown
            edit { $0.text = words }; shownAt = now
        }
        rounds: while true {
            var s = ClaudeStream(), thoughtAt = 0.0, words = "", thinking = false, meter = AIMeter()
            defer { if !meter.uses.isEmpty { AISpend.shared.add(meter, id: claude.id) } }   // each round is billed
            do {
                let (bytes, response) = try await ClaudeBrain.session.bytes(for: try claude.lookRequest(round.messages, key: key, system: system, last: round.last, acting: acting))
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 {
                    var body = Data()
                    for try await b in bytes { body.append(b); if body.count > 20_000 { break } }
                    if Task.isCancelled { return }
                    settle()   // an answer with nothing in it yet goes away
                    // A request the API does not take with lookups is answered once without them, rather than not at all.
                    if status == 400, round.round == 0 {
                        say(.note, L("Couldn't look things up in Dev Buddy this time, so this answer has none.", "Lần này không tra được Dev Buddy, nên câu trả lời không có tra cứu."))
                        return await talk(text, key)
                    }
                    let why = claude.problem(status: status, body: body)
                    return ChatProviders.refused(status) ? drop(key: why, text) : end(why, flash: .worried, missed: text)
                }
                streaming: for try await line in bytes.lines {
                    if Task.isCancelled { return }
                    meter.take(line)
                    for bit in s.take(line) {
                        switch bit {
                        case .text(let t):
                            if words.isEmpty, !said.isEmpty { said += "\n\n" }
                            words += t; said += t; show()
                            if !talking { talking = true; onMood(.talking, nil) }
                        case .thought(let t):
                            if !thinking, !thought.isEmpty { thought += "\n\n" }
                            thinking = true; thought += t
                            let now = ProcessInfo.processInfo.systemUptime
                            if now - thoughtAt > 0.2 { thoughtAt = now; let t = thought; edit { $0.thought = t } }
                        case .call(let id, let name):
                            edit { $0.steps.append(ToolStep(id: id, title: BuddyTools.title(name: name), icon: "ellipsis")) }
                        case .failed(let why): note = why; bad = true; break streaming
                        }
                    }
                }
            } catch {
                if Task.isCancelled { return }
                note = L("Couldn't reach \(claude.company): \(error.localizedDescription)", "Không kết nối được \(claude.company): \(error.localizedDescription)"); bad = true
            }
            if Task.isCancelled { return }
            show(true); let t = thought; edit { $0.thought = t }
            if bad { break rounds }
            switch round.next(s) {
            case .answer: break rounds
            case .refused: note = L("Claude declined to answer this.", "Claude từ chối trả lời câu này."); break rounds
            case .cut: note = ChatProviders.cutOff; break rounds
            case .stopped(let why): note = why; bad = true; break rounds
            case .look:
                // Something to do, not a question: no lookups, the plan comes next.
                if acting, let t = s.calls.lazy.compactMap({ c -> String? in
                    if case .success(.task(let t)) = BuddyTools.read(name: c.name, input: c.input, home: NSHomeDirectory()) { return t } else { return nil }
                }).first { handoff = t; break rounds }
                var results: [String: (text: String, error: Bool)] = [:]
                for c in s.calls {
                    func step(_ change: (inout ToolStep) -> Void) { edit { l in if let k = l.steps.firstIndex(where: { $0.id == c.id }) { change(&l.steps[k]) } } }
                    if let raw = c.unreadable {
                        let bad = (try? JSONSerialization.data(withJSONObject: ["INVALID_JSON": raw])).map { String(decoding: $0, as: UTF8.self) } ?? "INVALID_JSON"
                        results[c.id] = (bad, true); step { $0.state = .failed; $0.found = L("The request came back unreadable, so it was not run.", "Yêu cầu bị hỏng nên không chạy.") }
                        continue
                    }
                    switch BuddyTools.read(name: c.name, input: c.input, home: NSHomeDirectory()) {
                    case .failure(let p):
                        results[c.id] = (p.why, true)
                        step { $0.icon = "questionmark"; $0.state = .failed; $0.found = p.why }
                    case .success(let call):
                        step { $0.title = BuddyTools.title(call); $0.icon = BuddyTools.icon(call) }
                        if case .offer = call, (here()?.actions.count ?? 0) >= 3 {
                            results[c.id] = ("At most three buttons per answer; this one is not shown.", true)
                            step { $0.state = .failed; $0.found = L("Not shown: three buttons at most.", "Không hiện: tối đa ba nút.") }
                            continue
                        }
                        let r = await lookup(call)
                        if Task.isCancelled { return }
                        if case .offer(let o) = call, !r.error { edit { $0.actions.append(o) } }
                        let sent = r.error ? r.text : BuddyTools.result(r.text)
                        results[c.id] = (sent, r.error)
                        step { $0.state = r.error ? .failed : .done; $0.found = sent }
                    }
                }
                round.answered(s, results: results)
            }
        }
        if let task = handoff {
            edit { l in l.looking = false; l.text = BuddyMarks.split(said).shown; for i in l.steps.indices { l.steps[i].state = .done } }
            lines.removeAll { $0.id == mine && $0.text.isEmpty }
            mode = .task
            return await plan(task, key)
        }
        let split = BuddyMarks.split(said, habit: Habits.title, unknown: Habits.unknown)
        edit { l in
            l.looking = false; l.text = split.shown
            if !bad { dress(&l, split) }
            if !split.shown.isEmpty { l.by = Self.by(modelName) }
        }
        settle()
        if !bad, !said.isEmpty {
            turns = Array((ChatTurn.outgoing(turns, here: false) + [ChatTurn(role: .user, text: text), ChatTurn(role: .assistant, text: said)]).suffix(Self.keptTurns))
        }
        if said.isEmpty, note == nil { note = L("No answer came back. Try again.", "Không có câu trả lời. Hãy thử lại.") }
        end(note, flash: bad ? .worried : nil, missed: bad || said.isEmpty ? text : nil)
    }

    // MARK: Doing

    private func plan(_ task: String, _ key: String) async {
        let model = (provider as? ClaudeProvider)?.model ?? .opus
        do {
            let (status, data) = try await ClaudeBrain.send(try AgentAPI.planRequest(task: task, talk: ChatTurn.outgoing(turns, here: false), key: key, model: model), within: 90)
            if status == 200 { AISpend.shared.add(.of(data), id: "claude") }
            if Task.isCancelled { return }
            switch AgentAPI.readPlan(status: status, body: data) {
            case .failed(let why): ChatProviders.refused(status) ? drop(key: why, task) : end(why, flash: .worried, missed: task)
            case .question(let q):
                remember(task, q); write(q, nil, bad: false); end(nil)
            case .plan(let p):
                if let why = AgentRun.problem(with: p, hands: hands) { remember(task, why); say(.buddy, why); return end(nil) }
                offer(task, p, key, model)
            }
        } catch {
            if Task.isCancelled { return }
            end((error as? AgentProblem)?.text ?? error.localizedDescription, flash: .worried, missed: task)
        }
    }

    private func remember(_ asked: String, _ said: String) {
        turns = Array((turns + [ChatTurn(role: .user, text: asked), ChatTurn(role: .assistant, text: said)]).suffix(Self.keptTurns))
    }

    private func offer(_ task: String, _ p: AgentPlan, _ key: String, _ model: ClaudeModel) {
        begin(AgentRun(task: task, plan: p, brain: ClaudeBrain(key: key, model: model), hands: hands, memory: SavedMemory()))
    }

    /// Shows the plan and waits for the approval.
    func begin(_ r: AgentRun) {
        busy = false; mode = .task; checkAccess()
        r.onChange = { [weak self, weak r] in if let self, let r, self.run === r { self.changed(r) } }
        run = r
        onMood(.asking, nil); onGrowth()
    }

    /// The single approval.
    func approve(twin on: Bool = false) {
        guard let run, run.state == .ready, agentOn else { return }
        checkAccess()
        // After the grant it is pressed again: a task never starts by itself.
        guard granted.screen, granted.control else { return PermissionCard.shared.need(.tasks) { [weak self] _ in self?.checkAccess() } }
        if on { twin.reset(); run.use(twin) }
        twinRun = on
        onTask(true)
        run.approve()
    }

    private func changed(_ r: AgentRun) {
        tick += 1
        switch r.state {
        case .ready: break
        case .running: twinRun ? onTwinMood(.working) : onMood(.working, nil)
        case .waiting: onMood(.asking, nil); onGrowth(); if twinRun { onTwinMood(.asking) }
        case .ended(let e):
            run = nil; onTask(false); twinRun = false; mode = .talk
            let (text, mood): (String, Mood?) = switch e {
            case .done(let s): (s.isEmpty ? L("Done.", "Xong rồi.") : s, .happy)
            case .stopped: (L("Stopped. Nothing more will be done.", "Đã dừng, tôi không làm gì thêm."), nil)
            case .limit(let s), .failed(let s): (s + L(" Finished \(r.step) of \(r.plan.steps.count) steps.", " Xong \(r.step)/\(r.plan.steps.count) bước."), .worried)
            }
            remember(r.task, text)
            if case .done = e {
                say(.buddy, text)
                if r.hands === twin, let at = twin.result {
                    let o = ActionOffer(kind: .app, target: at.app, label: L("Open the result", "Mở kết quả"))
                    lines[lines.count - 1].actions = [o]; twinResult = (o.id, at)
                }
                onMood(nil, mood); keep()
            } else { end(text, flash: mood) }
        }
    }

    func refresh() { tick += 1 }
}

/// "Always allow", kept in the settings until Forget.
final class SavedMemory: AgentMemory {
    func knows(_ key: String) -> Bool { BuddySettings.allowed.contains(key) }
    func keep(_ key: String) { if !knows(key) { BuddySettings.allowed.append(key) } }
}

/// Owns the windows. Nothing exists while the switch is off: no window, no timer, no hotkey.
@MainActor final class BuddyController: NSObject {
    private var panel: BuddyPanel?, view: BuddyView?, talk: ChatPanel?, chat: BuddyChat?
    private var mini: BuddyPanel?
    private var watcher: NSObjectProtocol?, escape: HotKey?, clock: Timer?, talkKey: HotKey?, sendKey: HotKey?
    /// Hold to talk, from anywhere. Shown in the chat only when Dev Buddy got it.
    static let talkKeyName = "⌃⌥V"
    private var calling: AnyCancellable?, dayWatch: AnyCancellable?
    /// The card of what is left today, beside the chat (BuddyTodayView.swift).
    private let todayWindow = TodayWindow()
    private var options: MenuPanel?, optionsWatch: [Any] = [], optionsLeft: NSObjectProtocol?, optionsFromChat = false
    var readKey: (String, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done(nil) }
    var addKey: () -> Void = {}
    var openSettings: () -> Void = {}
    var openTerminal: () -> Void = {}
    var onChange: () -> Void = {}
    /// The strip and the bubble; nil while the buddy is off.
    private(set) var company: BuddyCompany?
    /// Reminders, focus, finished commands, the clipboard, ports, moods, hats, petting, drops, strolls (BuddyLife.swift).
    private(set) var life: BuddyLife?
    /// Hide with the buddy while another Mac's window is in front, and come back with it (Tools/StepBack.swift).
    var hides: [NSWindow] { [talk, todayWindow.window, options].compactMap { $0 as NSWindow? } }
    private var share: BuddyShare?
    private var brief: BuddyBrief?
    private var reader: BuddyReader?
    /// The buddy's own data on this Mac, last measured, and its growth in a week (BuddyStorage).
    private var storage: BuddyStorage?, storageWeek: Int64?, storageTimer: Timer?
    var decodedKind: (String) -> String? = { _ in nil }
    var openDecoded: (String) -> Void = { _ in }
    var translate: (String) -> Void = { _ in }
    var openInfo: (InfoItem) -> Void = { _ in }
    var openNotice: (BuddyNotice.Place) -> Void = { _ in }
    /// Take and hand in a reading now, instead of at the next tick.
    var wantFeed: () -> Void = {}

    var isOn: Bool { panel != nil }
    var outside: BuddyOutside? { company?.outside }

    /// Follows the saved switches. Called at launch and after every change.
    func apply() {
        BuddySettings.on ? start() : stop()
        chat?.agentOn = BuddySettings.agent
        if !BuddySettings.agent { chat?.run?.stop() }
    }

    /// The Vault's list changed.
    func refresh() { chat?.refresh() }

    func set(on: Bool) { BuddySettings.on = on; apply(); onChange() }
    func set(look: BuddyLook) { BuddySettings.look = look; view?.look = look; chat?.look = look; onChange() }
    func set(size: BuddySize) {
        BuddySettings.size = size
        if let panel, let view {
            let from = CGRect(origin: view.home ?? panel.frame.origin, size: panel.frame.size)
            view.land()
            let to = BuddyPlace.resized(from, to: size.window, area: (panel.screen ?? NSScreen.main)?.visibleFrame ?? from)
            view.zoom = size.zoom
            panel.setFrame(CGRect(origin: to, size: size.window), display: true)
            UserDefaults.standard.set([to.x, to.y], forKey: BuddyPlace.key)
            company?.place(); placeChat()
        }
        onChange()
    }
    func set(theme: BuddyTheme) {
        BuddySettings.theme = theme; BuddyTheme.now = theme
        let a = theme.appearance
        talk?.appearance = a; options?.appearance = a
        if let talk, let chat { talk.contentView = chatView(chat) }
        company?.restyle(); brief?.restyle(); reader?.restyle(); todayWindow.close(); placeToday()
        onChange()
    }
    static let mindKeys: Set<String> = ["buddyEnergy", "buddyPerch", "buddyPorts", "buddyUnmute", "buddyTheme", "buddyKnowsMac", "buddyChanges", "buddyKeepChat", "buddyInstructions", "buddyPresets", "buddyPresetsReset", "buddyForget", "buddyRemember"]
    /// Settings › Experimental: the look, what the chat knows and keeps, and the questions at hand.
    func set(mind b: [String: Any]) {
        if let e = (b["buddyEnergy"] as? String).flatMap(BuddyEnergy.init) { set(energy: e) }
        if let on = b["buddyPerch"] as? Bool { set(perch: on) }
        if let p = b["buddyPorts"] as? [Int] { set(ports: p) }
        if let c = (b["buddyUnmute"] as? String).flatMap(BuddyCue.init) { company?.unmute(c) }
        if let t = (b["buddyTheme"] as? String).flatMap(BuddyTheme.init) { set(theme: t) }
        if let on = b["buddyKnowsMac"] as? Bool { BuddySettings.knowsMac = on }
        if let on = b["buddyChanges"] as? Bool { BuddySettings.changes = on }
        if let on = b["buddyKeepChat"] as? Bool { set(keepChat: on) }
        if let s = b["buddyInstructions"] as? String { BuddySettings.instructions = s }
        if let p = b["buddyPresets"] as? [String] { BuddySettings.presets = p }
        if b["buddyPresetsReset"] != nil { BuddySettings.resetPresets() }
        if let f = b["buddyForget"] as? String { BuddySettings.memory = BuddySettings.memory.filter { $0 != f } }
        if let f = b["buddyRemember"] as? String { BuddySettings.memory = BuddyMind.remember(f, in: BuddySettings.memory) }
        chat?.objectWillChange.send()   // the questions at hand and the words about keeping are in the chat
        onChange()
    }
    func set(energy e: BuddyEnergy) { BuddySettings.energy = e; company?.level = e; life?.levelChanged(picked: true); onChange() }
    func set(perch on: Bool) { BuddySettings.perch = on; life?.levelChanged(); onChange() }
    func set(holidays on: Bool) { BuddySettings.holidays = on; if !on { view?.endScene() }; life?.levelChanged(); onChange() }
    func set(ports: [Int]) { BuddySettings.ports = ports; life?.portsChanged(); onChange() }
    /// nil: speak again now.
    func snooze(until t: Date?) { company?.snooze(until: t); life?.levelChanged(); onChange() }
    func focus(minutes: Int?) { life?.focus(minutes: minutes) }
    /// devtools://buddy/done: a command you ran is finished.
    func done(_ url: URL) { life?.done(url) }
    /// A text went into the clipboard history.
    func copied(_ text: String) { life?.copied(text) }
    /// Removes a reminder, with a way back.
    private func forget(_ r: BuddyReminder) {
        life?.forget(r.id)
        company?.answer(BuddyNotice(topic: nil, title: L("Reminder removed", "Đã xoá lời hẹn"), detail: r.what.isEmpty ? BuddyLife.when(Date(timeIntervalSince1970: r.at)) : r.what,
                                    button: L("Undo", "Hoàn tác"), place: .here, cue: .dropped),
                        main: { [weak self] in _ = self?.life?.restore(r) })
    }

    /// A call or slides in front, or this screen mirrored: others may be looking.
    static func presenting() -> Bool {
        if CGDisplayIsInMirrorSet(CGMainDisplayID()) != 0 { return true }
        let calls: Set<String> = ["us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.FaceTime", "com.cisco.webexmeetingsapp",
                                  "Cisco-Systems.Spark", "com.apple.iWork.Keynote", "com.microsoft.Powerpoint", "com.tinyspeck.slackmacgap.huddle"]
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(calls.contains) ?? false
    }

    func set(keepChat on: Bool) { BuddySettings.keepChat = on; on ? chat?.keep() : BuddyChat.forgetSaved(); onChange() }

    /// Who the buddy is, what it knows and how the Mac is doing, for the next answer.
    private func prompt(tasks: Bool, looks: Bool) -> String {
        BuddyMind.prompt(
            persona: ChatProviders.persona(tasks: tasks, looks: looks), guide: true, changes: BuddySettings.changes,
            instructions: BuddySettings.instructions, memory: BuddySettings.memory,
            settings: BuddyMind.settings(theme: BuddySettings.theme, size: BuddySettings.size, character: BuddySettings.look.character, strip: BuddySettings.info, items: BuddySettings.infoItems,
                                         style: BuddySettings.infoStyle, draw: BuddySettings.infoDraw, reminders: BuddySettings.news, topics: BuddySettings.topics),
            state: BuddySettings.knowsMac ? company?.state() : nil,
            // The habits go with "knows the Mac": off, the model is told nothing kept on this Mac.
            habits: BuddySettings.knowsMac ? Habits.context() : nil)
    }

    /// A change the person approved under an answer. Only what `BuddyChange` lists, through the same setters as the menu.
    private func take(_ c: BuddyChange) -> String? {
        guard BuddySettings.changes else { return L("Changes from the chat are switched off in Settings › Experimental.", "Đổi cài đặt từ chat đang tắt trong Cài đặt › Thử nghiệm.") }
        switch c {
        case .size(let s): set(size: s)
        case .character(let ch): set(look: BuddyLook(character: ch))
        case .strip(let on): set(info: on)
        case .stripStyle(let s): set(infoStyle: s)
        case .stripDraw(let d): BuddySettings.infoStyle = .card; set(infoDraw: d)   // it is a way to draw the table
        case .stripItem(let item, let on):
            guard let items = BuddyMind.items(BuddySettings.infoItems, item, on: on) else {
                return L("The strip shows 1 to \(InfoItem.most) items. Take one off first, in Settings › Experimental.", "Dải số liệu hiện từ 1 tới \(InfoItem.most) mục. Bỏ bớt một mục trước, trong Cài đặt › Thử nghiệm.")
            }
            set(infoItems: items)
        case .reminders(let on): set(news: on)
        case .reminder(let t, let on): set(topics: on ? BuddySettings.topics.union([t]) : BuddySettings.topics.subtracting([t]))
        case .remember(let f): BuddySettings.memory = BuddyMind.remember(f, in: BuddySettings.memory); onChange()
        case .forget(let f): BuddySettings.memory = BuddyMind.forget(f, in: BuddySettings.memory); onChange()
        case .theme(let t): set(theme: t)
        case .habit(let offer, _): return Habits.take(offer: offer)
        }
        return nil
    }

    /// A row's button in Settings › Experimental › AI: use it, sign in to the tool, or set it up in the chat.
    func settings(ai act: String, _ id: String) -> Bool {
        guard let c = Connection.all.first(where: { $0.id == id }) else { return false }
        switch act {
        case "login": if case .tool(let t) = c.kind { BuddyChat.signIn(t) }; return true
        case "use", "setup":
            if let chat { guard chat.free else { return false } }
            if !BuddySettings.on { BuddySettings.on = true; apply() }
            showChat(focus: true)
            if c.kind == .server, act == "setup" { chat?.draft = "/ai other " } else { chat?.use(id) }
            onChange()
            return true
        default: return false
        }
    }
    /// False while an answer or a task is under way.
    func set(model pick: String) -> Bool {
        if let chat { guard chat.free else { return false }; chat.choose(provider: pick) } else { BuddySettings.provider = ChatProviders.find(pick).pick }
        onChange()
        return true
    }
    func set(agent: Bool) { BuddySettings.agent = agent; apply(); onChange() }
    func set(info on: Bool) { BuddySettings.info = on; showInfo() }
    /// The weather row and the weather itself go together: picked on the strip, it is switched on.
    func set(infoItems items: [InfoItem]) {
        if items.contains(.weather), !BuddySettings.infoItems.contains(.weather) { BuddyOutside.set(.weather, true) }
        BuddySettings.infoItems = items; showInfo()
    }
    /// A part of the outside world. Weather takes a place on the strip when there is one free, and gives it back.
    func set(outside part: OutsidePart, _ on: Bool) {
        BuddyOutside.set(part, on)
        brief?.model.sync()
        if part == .weather {
            let items = BuddySettings.infoItems
            if on, !items.contains(.weather), items.count < InfoItem.most { BuddySettings.infoItems = items + [.weather] }
            if !on, items.contains(.weather) { let left = items.filter { $0 != .weather }; BuddySettings.infoItems = left.isEmpty ? [.clock] : left }
            return showInfo()
        }
        onChange()
    }
    func set(infoWait items: Set<InfoItem>) { BuddySettings.infoWait = items; showInfo() }
    func set(infoStyle style: InfoStyle) { BuddySettings.infoStyle = style; showInfo() }
    func set(infoDraw draw: InfoDraw) { BuddySettings.infoDraw = draw; showInfo() }
    func set(news on: Bool) { BuddySettings.news = on; if !on { company?.dismiss() }; onChange() }
    func set(topics: Set<NewsTopic>) { BuddySettings.topics = topics; onChange() }
    private func showInfo() { wantFeed(); company?.refresh(); placeChat(); onChange() }

    private func start() {
        guard panel == nil else { return }
        BuddyTheme.now = BuddySettings.theme
        let p = BuddyPanel(), v = BuddyView(frame: CGRect(origin: .zero, size: BuddyArt.size)), c = BuddyChat()
        p.contentView = v
        v.look = BuddySettings.look; v.zoom = BuddySettings.size.zoom
        p.setContentSize(BuddySettings.size.window)
        p.setFrameOrigin(BuddyPlace.restored(UserDefaults.standard.array(forKey: BuddyPlace.key) as? [Double], screens: Self.screens, size: BuddySettings.size.window))
        v.onPoke = { [weak self] in self?.toggleChat() }
        v.onMenu = { [weak self] _ in self?.openOptions() }
        let b = BuddyCompany(panel: p, view: v, chat: c)
        b.chatOpen = { [weak self] in self?.talk?.isVisible == true }
        b.open = { [weak self] i in if i == .weather { self?.toggleWeather() } else { self?.openInfo(i) } }
        b.go = { [weak self] in self?.openNotice($0) }
        b.menu = { [weak self] in self?.openOptions(.strip) }
        b.presenting = { Self.presenting() }
        b.onMuted = { [weak self] in self?.onChange() }
        let l = BuddyLife(company: b, view: v, panel: p, chat: c)
        l.decodedKind = { [weak self] in self?.decodedKind($0) }
        l.openDecoded = { [weak self] in self?.openDecoded($0) }
        l.translate = { [weak self] in self?.translate($0) }
        l.showChat = { [weak self] in self?.showChat(focus: true) }
        l.onChange = { [weak self] in BuddyToday.shared.refresh(); self?.onChange() }
        BuddyToday.shared.reminders = { [weak l] in l?.reminders ?? [] }
        BuddyToday.shared.forget = { [weak l] in l?.forget($0) }
        BuddyToday.shared.restore = { [weak l] in l?.restore($0) ?? false }
        // Shown or put away, all done, or a task that needs the screen: the card comes or goes.
        dayWatch = Publishers.Merge3(BuddyToday.shared.$open.map { _ in () }, BuddyToday.shared.$list.map(\.isEmpty).removeDuplicates().map { _ in () }, c.$run.map { $0 == nil }.removeDuplicates().map { _ in () })
            .receive(on: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated { self?.placeToday() } }
        l.onSceneOver = { [weak self] in if self?.sceneGround != nil { self?.sceneGround = nil; self?.placeChat() } }
        c.onScene = { [weak self] in self?.play($0) ?? .notNow }
        l.occupied = { [weak self] in self?.talk?.isVisible == true || self?.options?.isVisible == true || self?.share?.messages.visible == true || self?.brief?.visible == true || self?.reader?.visible == true }
        let s = BuddyShare(company: b)
        s.onChange = { [weak self] in self?.onChange() }
        l.sendFile = { [weak s] in s?.send($0) }
        s.messages.onChange = { [weak self] in self?.onChange(); self?.showMail() }
        BuddyTabs.shared.pick = { [weak self] t in
            switch t {
            case .ai: self?.showChat(focus: true)
            case .messages: self?.share?.messages.open()
            case .brief: self?.openBrief()
            }
        }
        s.messages.onOpen = { [weak self] in
            if self?.talk?.isVisible == true { self?.closeChat() }
            self?.brief?.close(); self?.reader?.close()
        }
        s.messages.spot = { [weak self] size in self?.chatSpot(size) }
        s.calls.avoid = { [weak self, weak s] in
            [s?.frame, s?.messages.frame, self?.brief?.frame, self?.reader?.frame, self?.todayWindow.frame, self?.talk?.isVisible == true ? self?.talk?.frame : nil].compactMap { $0 }
        }
        s.calls.onTalking = { [weak c] in c?.voice.shutDown() }
        // Ringing already: talking with the buddy ends, and its microphone with it.
        calling = s.calls.model.$stage.sink { [weak c] stage in MainActor.assumeIsolated { if stage != .over { c?.talking.stop() } } }
        c.talking.busyElsewhere = { [weak s] in s?.calls.live == true }
        share = s
        c.remind = { [weak l] in l?.remind($0) }
        let o = BuddyOutside()
        o.post = { [weak b] cue, title, detail in b?.post(cue, title: title, detail: detail) }
        o.onChange = { [weak self] in self?.onChange() }
        b.outside = o; c.outside = o
        c.openTerminal = { [weak self] in self?.openTerminal() }
        c.onOutside = { [weak self] part, on in self?.set(outside: part, on) }
        let n = BuddyBrief(o)
        n.spot = { [weak self] in self?.chatSpot($0) }
        n.onOpen = { [weak self] in
            if self?.talk?.isVisible == true { self?.closeChat() }
            if self?.share?.messages.visible == true { self?.share?.messages.close() }
            self?.reader?.close()
        }
        n.model.onSwitch = { [weak self] part, on in self?.set(outside: part, on) }
        n.model.onChange = { [weak self] in self?.company?.refresh(); self?.onChange() }
        brief = n
        let r = BuddyReader()
        r.spot = { [weak self] in self?.chatSpot($0) }
        r.onOpen = { [weak self] in
            if self?.talk?.isVisible == true { self?.closeChat() }
            if self?.share?.messages.visible == true { self?.share?.messages.close() }
            self?.brief?.close()
        }
        n.model.openHere = { [weak r, weak n] h, all in
            r?.model.backTo = L("Brief", "Bản tin")
            return r?.open(h, in: all) { n?.resume() } ?? false
        }
        AnswerCardView.openHere = { [weak self, weak r] h, all in
            r?.model.backTo = L("Chat", "Trò chuyện")
            return r?.open(h, in: all) { self?.showChat(focus: true) } ?? false
        }
        reader = r
        n.model.openTab = { [weak self] in self?.openBrief($0) }
        b.showWeather = { [weak self] in self?.openBrief(.weather) }
        // One topic with news: straight to it.
        b.showFollows = { [weak self, weak o] in
            let new = o?.follows.filter { !$0.fresh.isEmpty } ?? []
            self?.openBrief(.follow, page: new.count == 1 ? .topic(new[0].url) : .home)
        }
        c.onFocus = { [weak l] in l?.focus(minutes: $0) }
        life = l
        v.onCarry = { [weak b, weak l, weak n] _ in b?.place(); n?.place(); l?.carried() }
        v.onMoved = { [weak self] to in
            UserDefaults.standard.set([to.x, to.y], forKey: BuddyPlace.key)
            self?.company?.place(); self?.placeChat()
        }
        c.readKey = { [weak self] name, done in if let self { self.readKey(name, done) } else { done(nil) } }
        c.readKeyQuietly = { name, done in VaultMemory.quietSecret(name, done: done) }
        c.readings = { [weak b] in b?.now() ?? BuddyReading() }
        c.onAddKey = { [weak self] in self?.addKey() }
        c.openSettings = { [weak self] in self?.openSettings() }
        c.onMood = { [weak v] m, flash in v?.mood = m; if let flash { v?.react(flash, for: 3) } }
        c.onTask = { [weak self] on in self?.task(on) }
        c.onGrowth = { [weak self] in if self?.chat?.run != nil { self?.showChat(focus: false) } }
        c.prompt = { [weak self, weak c] looks in self?.prompt(tasks: c?.agentOn ?? false, looks: looks) ?? ChatProviders.persona(tasks: false, looks: looks) }
        c.lookup = { [weak self] call in await BuddyLookup.run(call) { self?.company?.state() ?? "No readings yet." } }
        c.perform = { BuddyLookup.perform($0) }
        c.change = { [weak self] in self?.take($0) }
        c.hands.stepAside = { [weak self] points in self?.stepAside(points) ?? {} }
        c.hands.holdEscape = { [weak self] on in self?.hold(escape: on) }
        c.onTwinMood = { [weak self] m in (self?.mini?.contentView as? BuddyView)?.mood = m }
        panel = p; view = v; chat = c; company = b
        talkKey = HotKey(id: 42, keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey),
                         released: { [weak self] in MainActor.assumeIsolated { self?.chat?.voice.release() } }) { [weak self] in
            MainActor.assumeIsolated { self?.holdToTalk() }
        }
        c.voice.key = talkKey == nil ? nil : Self.talkKeyName
        bindSendKey()
        showMail()
        weighData()
        storageTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.weighData() } }
        p.orderFrontRegardless()
        v.setTicking(true)
        wantFeed()
        Task { await c.checkHere() }   // for the list of models
        // Nobody can see it (display asleep, covered by a full-screen game): stop ticking.
        watcher = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: p, queue: .main) { [weak p, weak v] _ in
            MainActor.assumeIsolated { if let p, let v { v.setTicking(p.occlusionState.contains(.visible)) } }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func stop() {
        guard panel != nil else { return }
        closeOptions(); chat?.shutDown(); task(false); hideMini(); talkKey = nil; sendKey = nil
        storageTimer?.invalidate(); storageTimer = nil
        view?.setTicking(false); chat?.shown = false
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        NotificationCenter.default.removeObserver(self)
        life?.stop(); share?.stop(); share = nil; brief?.stop(); brief = nil; reader?.close(); reader = nil; ReadShelf.shared.forget(); company?.stop(); talk?.close(); panel?.close()
        life = nil; watcher = nil; company = nil; talk = nil; panel = nil; view = nil; chat = nil; calling = nil; dayWatch = nil; todayWindow.close()
    }

    private static var screens: [CGRect] { NSScreen.screens.map(\.visibleFrame) }

    @objc private func screensChanged() {
        guard let panel else { return }
        let at = view?.home ?? panel.frame.origin
        view?.land()
        panel.setFrameOrigin(BuddyPlace.restored([at.x, at.y], screens: Self.screens, size: BuddySettings.size.window))
        company?.place(); placeChat()
    }

    // MARK: The task: Esc and getting out of the way

    private func task(_ on: Bool) {
        // Twin works beside the person: their mouse, keyboard and Esc stay theirs; a tiny buddy shows it at work.
        let twin = on && chat?.twinRun == true
        hold(escape: on && !twin)
        on && !twin ? chat?.hands.touch.watch() : chat?.hands.touch.unwatch()
        twin ? showMini() : hideMini()
        clock?.invalidate(); clock = nil
        guard on else { return }
        // Give the keyboard back to the app the task is about.
        if !twin, let talk { talk.orderOut(nil); talk.orderFrontRegardless() }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.chat?.refresh() } }
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }

    private func hold(escape on: Bool) {
        escape = nil   // releases the key first
        if on { escape = HotKey(id: 41, keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in MainActor.assumeIsolated { self?.chat?.stop() } } }
        chat?.escapeWorks = escape != nil
    }

    /// The twin: a tiny copy beside the buddy while a Twin task runs. Clicks go through it.
    private func showMini() {
        guard mini == nil, let panel else { return }
        let zoom: CGFloat = BuddySettings.size == .large ? 0.5 : 0.25
        let size = CGSize(width: BuddyArt.size.width * zoom, height: BuddyArt.size.height * zoom)
        let p = BuddyPanel(), v = BuddyView(frame: CGRect(origin: .zero, size: BuddyArt.size))
        p.contentView = v
        v.look = BuddySettings.look; v.zoom = zoom
        p.setContentSize(size); p.ignoresMouseEvents = true
        let f = panel.frame, room = panel.screen?.visibleFrame ?? f
        p.setFrameOrigin(CGPoint(x: f.minX - size.width >= room.minX ? f.minX - size.width + 6 : f.maxX - 6, y: f.minY))
        v.mood = .working; v.setTicking(true)
        p.orderFrontRegardless()
        mini = p
    }

    private func hideMini() {
        (mini?.contentView as? BuddyView)?.setTicking(false)
        mini?.close(); mini = nil
    }

    private func stepAside(_ points: [CGPoint]) -> () -> Void {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let here = points.map { CGPoint(x: $0.x, y: top - $0.y) }   // top-left origin to AppKit's bottom-left
        let away = ([panel, talk, todayWindow.window].compactMap { $0 as NSPanel? } + (company?.windows ?? [])).filter { w in w.isVisible && (points.isEmpty ? w.isKeyWindow : here.contains { w.frame.contains($0) }) }
        away.forEach { $0.orderOut(nil) }
        return { [weak self] in if self?.isOn == true { away.forEach { $0.orderFrontRegardless() } } }
    }

    // MARK: Chat window

    /// A click on the buddy: the window shuts if open; else it opens on Messages when some wait, on Ask AI otherwise.
    private func toggleChat() {
        if let talk, talk.isVisible { return closeChat() }
        if share?.messages.visible == true { return share?.messages.close() ?? () }
        if let b = brief, b.visible { return b.close() }
        if let s = share, s.messages.unread > 0 { return s.messages.open() }
        showChat(focus: true)
    }

    /// The messages count on the buddy's shoulder and on the Messages tab.
    private func showMail() {
        let n = share?.messages.unread ?? 0, waiting = share?.messages.asking ?? false
        BuddyTabs.shared.unread = n; BuddyTabs.shared.waiting = waiting
        company?.mail(n, waiting: waiting) { [weak self] in self?.life?.stopWalk(); self?.share?.messages.open() }
    }

    func showChat(focus: Bool) {
        life?.stopWalk()   // the chat opens beside it, where it belongs
        if share?.messages.visible == true { share?.messages.close() }
        brief?.close(); reader?.close()
        guard let chat else { return }
        if talk == nil {
            let t = ChatPanel(title: L("Buddy", "Bạn nhỏ"))
            t.appearance = BuddyTheme.now.appearance
            t.contentView = chatView(chat)
            t.onEscape = { [weak self] in if self?.chat?.picker != nil { self?.chat?.picker = nil } else if self?.chat?.aloud == true { self?.chat?.talking.stop() } else { self?.closeChat() } }
            talk = t
        }
        chat.checkAccess(); chat.shown = true
        BuddyPlan.shared.appear(); BuddyToday.shared.refresh()
        chat.welcome()
        Task { await chat.checkHere() }
        placeChat()
        focus ? talk?.makeKeyAndOrderFront(nil) : talk?.orderFrontRegardless()
        placeToday()
        brief?.glance()
        company?.chatOpened()
    }

    /// The Brief tab: weather, news and what you follow.
    func openBrief(_ part: OutsidePart? = nil, page: BriefModel.Page = .home) { life?.stopWalk(); brief?.open(part, page: page) }
    /// The weather on the strip of numbers; pressed again, it goes.
    private func toggleWeather() { if let b = brief, b.visible { b.close() } else { openBrief(.weather) } }

    private func chatView(_ chat: BuddyChat) -> NSView {
        ChatHost(rootView: BuddyChatView(
            chat: chat, brief: brief?.model ?? BriefModel(), close: { [weak self] in self?.closeChat() }, act: { [weak self] in self?.company?.act() }, dismiss: { [weak self] in self?.company?.dismiss() },
            options: { [weak self] in self?.openOptions(chatOnly: true) }, addKey: { [weak self] in self?.addKey() },
            models: { [weak self] in self?.openOptions(.model, chatOnly: true) }, pick: { [weak self] in self?.set(look: $0) }, choose: { [weak self] in self?.company?.pick($0) })
            .id(BuddyTheme.now))
    }

    /// The key went down: the chat comes up on its talking screen and listens until the key is let go.
    private func holdToTalk() {
        // In a call the key does nothing: what you say goes to the other Mac.
        guard let chat, chat.run == nil, !chat.busy, !chat.voice.flow.listening, !chat.aloud, chat.ready, share?.calls.live != true else { return }
        chat.choosing = false
        if chat.free { chat.mode = .talk }
        if talk?.isVisible != true { showChat(focus: true) }
        chat.voice.press()
    }

    private func closeChat() { chat?.voice.shutDown(); chat?.talking.stop(); talk?.orderOut(nil); todayWindow.hide(); chat?.shown = false; company?.chatClosed() }

    /// The ground of a scene playing beside the open chat: the chat stands clear of it until it is over.
    private var sceneGround: CGRect?

    /// Plays a scene you asked for. With the chat open it plays beside it, the chat moving along a little when that makes
    /// room; with no room for both the chat closes first, after `wait` seconds, so that its answer can be read.
    private func play(_ scene: HolidayScene, wait: Double = 1.8) -> HolidayAnswer {
        guard let life, let view, let panel else { return .notNow }
        guard let talk, talk.isVisible else { return life.show(scene) }
        if view.staging { return .already }
        if Self.presenting() || StepBack.on { return .presenting }
        guard view.canPlay(asked: true) else { return .notNow }
        if let area = (panel.screen ?? NSScreen.main)?.visibleFrame,
           let b = HolidayRoom.beside(talk.frame, buddy: panel.frame, area: area, zoom: view.zoom, spot: { BesidePlace.chat(talk.frame.size, buddy: $0, strip: nil, area: area) }) {
            let a = life.show(scene, room: b.room)
            if a == .playing, b.chat != talk.frame.origin { sceneGround = b.room.clearing(panel.frame, zoom: view.zoom); placeChat() }
            return a
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            // Closed meanwhile, or something else was asked: that comes first.
            guard let self, self.chat?.busy == false, self.chat?.run == nil else { return }
            if self.talk?.isVisible == true { self.closeChat() }
            _ = self.life?.show(scene)
        }
        return .chatCloses
    }

    private func placeChat() {
        share?.messages.place(); brief?.place()
        guard let talk, let o = chatSpot(talk.frame.size) else { return }
        talk.setFrameOrigin(o)
        placeToday()
    }

    /// The card stands beside the chat while the chat is open. A task has the screen to itself, a scene its ground.
    private func placeToday() {
        guard let talk, talk.isVisible, chat?.run == nil, sceneGround == nil, let panel, let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return todayWindow.hide() }
        todayWindow.place((talk.frame, CGRect(origin: view?.home ?? panel.frame.origin, size: panel.frame.size), area), brief: brief?.model)
    }

    /// Where a chat-sized window stands beside the buddy: the AI chat, or the messages between buddies.
    private func chatSpot(_ size: CGSize) -> CGPoint? {
        guard let panel else { return nil }
        let b = CGRect(origin: view?.home ?? panel.frame.origin, size: panel.frame.size)
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return nil }
        if let sceneGround { return BesidePlace.chat(size, buddy: sceneGround, strip: nil, area: area) }
        return BesidePlace.chat(size, buddy: b, strip: company?.stripFrame, area: area)
    }

    // MARK: The send shortcut

    /// ⌃⇧F by default (Settings › Shortcuts): the files selected in Finder go to another buddy. Only while the buddy is on.
    private func bindSendKey() {
        let b = HotkeyPrefs.binding(HotkeyPrefs.send)
        sendKey = nil
        guard HotkeyPrefs.isOn(HotkeyPrefs.send) else { return }
        sendKey = HotKey(id: 43, keyCode: b.keyCode, modifiers: b.carbonMods) { [weak self] in
            UsageLog.shared.log("hotkey.send")
            MainActor.assumeIsolated { self?.life?.stopWalk(); self?.share?.quickSend() }
        }
    }

    /// Finder's right-click › Services › "Send to Another Buddy". Nil when it went; else why not, for macOS to show.
    func sendFromService(_ urls: [URL]) -> String? {
        guard !urls.isEmpty else { return L("No file was given.", "Không có file nào.") }
        guard let share else { return L("Turn the buddy on first.", "Hãy bật buddy trước.") }
        life?.stopWalk()
        share.send(urls)
        return nil
    }

    /// Files copied anywhere have somewhere to go: the buddy is on, and there are own Macs or somebody known.
    var canSendFiles: Bool { share != nil && (!ShareSelf.known.isEmpty || !ShareSelf.friends.isEmpty || ShareSelf.onTailnet) }

    /// The send shortcut was switched on or off. False: macOS or another app has the chord.
    func rebindSwitchedSend() -> Bool {
        guard panel != nil else { return true }
        bindSendKey()
        return sendKey != nil || !HotkeyPrefs.isOn(HotkeyPrefs.send)
    }

    /// From Settings › Shortcuts. With the buddy off it is only saved; a chord macOS refuses puts the old one back.
    func tryRebindSend(_ next: HotkeyBinding) -> Bool {
        let previous = HotkeyPrefs.binding(HotkeyPrefs.send)
        HotkeyPrefs.save(HotkeyPrefs.send, next)
        guard panel != nil else { return true }
        bindSendKey()
        if sendKey == nil, HotkeyPrefs.isOn(HotkeyPrefs.send) { HotkeyPrefs.save(HotkeyPrefs.send, previous); bindSendKey(); return false }
        return true
    }

    // MARK: How much room its data takes

    /// Measures the buddy's data off the main thread, keeps today's total, and says once a week if it grows too fast.
    private func weighData() {
        Task.detached(priority: .utility) { [weak self] in
            let s = BuddyStorage.measure()
            await MainActor.run {
                guard let self else { return }
                var h = BuddyStorage.History.load()
                h.note(s.total); h.save()
                self.storage = s; self.storageWeek = h.week()
                self.onChange()
                let d = UserDefaults.standard, key = "buddy.storage.warned"
                if BuddyStorage.worrying(total: s.total, week: self.storageWeek), Date().timeIntervalSince1970 - d.double(forKey: key) > 7 * 86_400 {
                    d.set(Date().timeIntervalSince1970, forKey: key)
                    self.showData()
                }
            }
        }
    }

    /// What takes the room, biggest first, and the change in a week; a button opens the folder.
    private func showData() {
        guard let s = storage else { return weighData() }
        let week = storageWeek.map { L("\(BuddyStorage.change($0)) in a week", "\(BuddyStorage.change($0)) trong 7 ngày") } ?? L("Growth shows after a day", "Sau 1 ngày sẽ thấy mức tăng")
        let top = s.parts.prefix(5).map { "\($0.name) · \(BuddyStorage.bytes($0.bytes))" }.joined(separator: "\n")
        company?.answer(BuddyNotice(topic: nil, title: L("Buddy data · \(BuddyStorage.bytes(s.total))", "Dữ liệu buddy · \(BuddyStorage.bytes(s.total))"),
                                    detail: week + "\n" + top, button: L("Open folder", "Mở thư mục"), place: .here, cue: .dropped),
                        main: { NSWorkspace.shared.open(BuddyStorage.folder) })
    }

    // MARK: The right-click panel

    /// Where the pointer is. `chatOnly`: opened from the chat, which already says who the buddy is and how big it is.
    func openOptions(_ page: MenuPage = .main, chatOnly: Bool = false) {
        life?.stopWalk()
        closeOptions()
        guard let chat else { return }
        let status = chat.busy ? L("Answering…", "Đang trả lời…") : chat.run != nil ? L("Working on a task", "Đang làm việc") : L("Free", "Đang rảnh")
        let head = chatOnly ? nil : MenuHead(look: chat.look, name: chat.look.character.name, status: status, busy: chat.busy || chat.run != nil)
        let state = MenuState(page: page, head: head) { [weak self] p in self?.sections(p, chatOnly: chatOnly) ?? [] }
        state.close = { [weak self] in self?.closeOptions(giveBack: true) }
        let p = MenuPanel(), host = NSHostingController(rootView: BuddyMenuView(state: state))
        host.sizingOptions = [.preferredContentSize]
        p.appearance = BuddyTheme.now.appearance
        p.contentViewController = host
        p.onKey = { [weak state] e in
            guard let state else { return false }
            switch Int(e.keyCode) {
            case kVK_DownArrow: state.move(1)
            case kVK_UpArrow: state.move(-1)
            case kVK_Return, kVK_ANSI_KeypadEnter: state.enter()
            case kVK_Escape: state.back()
            case kVK_Space where state.query.isEmpty && BuddyTheme.now != .compact: state.enter()
            case kVK_RightArrow where state.query.isEmpty: state.deeper()
            case kVK_LeftArrow where state.query.isEmpty: if state.page != state.root { state.back() } else { return false }
            default: return false
            }
            return true
        }
        let at = NSEvent.mouseLocation, size = host.view.fittingSize
        let area = (NSScreen.screens.first { $0.frame.contains(at) } ?? NSScreen.main)?.visibleFrame ?? CGRect(origin: .zero, size: size)
        let x = min(max(at.x, area.minX + 4), area.maxX - size.width - 4), top = min(at.y, area.maxY - 4)
        p.top = top
        p.setFrame(CGRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        optionsFromChat = chatOnly
        options = p
        p.makeKeyAndOrderFront(nil)
        // Away when the person turns to something else: another window, another app, a click anywhere outside.
        optionsLeft = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeOptions() }
        }
        optionsWatch = [
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak p] e in
                if e.window !== p { self?.closeOptions() }
                return e
            },
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.closeOptions() }
            },
        ].compactMap { $0 }
    }

    /// `giveBack`: closed from the keyboard or by a choice, so the chat it came from takes the keys again.
    private func closeOptions(giveBack: Bool = false) {
        guard let p = options else { return }
        options = nil
        optionsWatch.forEach(NSEvent.removeMonitor); optionsWatch = []
        if let optionsLeft { NotificationCenter.default.removeObserver(optionsLeft) }
        optionsLeft = nil
        p.orderOut(nil)
        if giveBack, optionsFromChat, let talk, talk.isVisible { talk.makeKey() }
    }

    private func sections(_ page: MenuPage, chatOnly: Bool) -> [MenuSection] {
        guard let chat else { return [] }
        let free = chat.free
        func toggle(_ id: String, _ title: String, _ on: Bool, icon: String? = nil, more: MenuPage? = nil, enabled: Bool = true, _ run: @escaping (BuddyController) -> Void) -> MenuEntry {
            MenuEntry(id: id, title: title, icon: icon, kind: .toggle(on), enabled: enabled, more: more, run: { [weak self] in if let self { run(self) } })
        }
        func pick(_ id: String, _ title: String, _ on: Bool, detail: String? = nil, enabled: Bool = true, _ run: @escaping (BuddyController) -> Void) -> MenuEntry {
            MenuEntry(id: id, title: title, detail: detail, kind: .pick(on), enabled: enabled, run: { [weak self] in if let self { run(self) } })
        }
        func action(_ id: String, _ title: String, icon: String, enabled: Bool = true, _ run: @escaping (BuddyController) -> Void) -> MenuEntry {
            MenuEntry(id: id, title: title, icon: icon, enabled: enabled, run: { [weak self] in if let self { run(self) } })
        }
        switch page {
        case .main:
            var out: [MenuSection] = [], go: [MenuEntry] = []
            if !chatOnly { go.append(action("chat", L("Ask AI", "Hỏi AI"), icon: "sparkles") { $0.open(.talk) }) }
            // Next to the AI, told apart by name: people on other Macs.
            go.append(MenuEntry(id: "messages", title: L("Message other Macs", "Nhắn máy khác"),
                                detail: share.flatMap { $0.messages.unread > 0 ? "\($0.messages.unread)" : nil },
                                icon: "bubble.left.and.bubble.right",
                                hint: L("Message people on your other Macs and the LAN, and send them files", "Nhắn tin và gửi file với người dùng Dev Buddy ở máy khác"),
                                run: { [weak self] in self?.share?.messages.open() }))
            var news = action("brief", L("Brief", "Bản tin"), icon: "cloud.sun") { $0.openBrief() }
            news.detail = BuddyOutside.isOn(.follow) ? Follow.unread(chat.outside?.follows ?? []) : nil
            news.hint = L("Weather, news and what you follow", "Thời tiết, tin tức và mục bạn theo dõi")
            go.append(news)
            // In the chat it is enough to say so.
            if !chatOnly {
                var term = action("terminal", "Terminal", icon: "terminal") { $0.openTerminal() }
                term.hint = L("Open the terminal window, or bring it forward", "Mở cửa sổ terminal, đang mở thì đưa lên trước")
                go.append(term)
            }
            if chat.agentOn, !BuddySettings.allowed.isEmpty {
                var e = action("forget", L("Forget permissions", "Quên quyền đã cho"), icon: "hand.raised.slash", enabled: free) { _ in BuddySettings.allowed = [] }
                e.hint = L("Forget what you let me always do; I ask again next time", "Quên những việc bạn cho tôi luôn làm; lần sau tôi hỏi lại")
                go.append(e)
            }
            if !go.isEmpty { out.append(MenuSection(id: "go", entries: go)) }
            if !chatOnly {
                out.append(MenuSection(id: "size", title: L("Size", "Kích thước"), layout: .segments, entries: BuddySize.allCases.map { s in
                    var e = pick("size." + s.rawValue, s.name, s == BuddySettings.size) { $0.set(size: s) }
                    e.size = s
                    return e
                }))
                out.append(MenuSection(id: "show", title: L("Beside it", "Bên cạnh"), entries: [
                    { var e = toggle("strip", L("Strip of numbers", "Dải số liệu"), BuddySettings.info, icon: "chart.bar", more: .strip) { $0.set(info: !BuddySettings.info) }
                      e.hint = L("CPU, RAM and more in a strip beside the buddy", "CPU, RAM… trong một dải cạnh buddy"); return e }(),
                    { var e = toggle("news", L("Reminders", "Lời nhắc"), BuddySettings.news, icon: "bell", more: .reminders) { $0.set(news: !BuddySettings.news) }
                      e.hint = L("Small nudges beside the buddy: breaks, water, news you picked", "Lời nhắc nhỏ cạnh buddy: nghỉ, uống nước, tin bạn chọn"); return e }(),
                ]))
                out[out.count - 1].entries.append({ let on = OutsidePart.allCases.filter(BuddyOutside.isOn)
                    return MenuEntry(id: "outside", title: MenuPage.outside.title, detail: on.isEmpty ? L("Off", "Đang tắt") : on.contains(.follow) ? Follow.unread(chat.outside?.follows ?? []) ?? "\(on.count)/\(OutsidePart.allCases.count)" : "\(on.count)/\(OutsidePart.allCases.count)", icon: "cloud.sun",
                                     hint: L("Weather, headlines and topics you follow", "Thời tiết, tin tức và chủ đề bạn theo dõi"), kind: .open(.outside)) }())
                // How much it does by itself, and quiet when you need it.
                var calm = [MenuEntry(id: "energy", title: L("How lively", "Mức năng nổ"), detail: BuddySettings.energy.name, icon: "dial.medium",
                                     hint: L("How often the buddy moves and speaks by itself", "Buddy tự đi lại và nói nhiều hay ít"), kind: .open(.energy))]
                if let until = company?.snoozedUntil {
                    var e = action("wake", L("Speak again", "Nói lại"), icon: "speaker.wave.2") { $0.snooze(until: nil) }
                    e.detail = Self.clock(until); e.hint = L("Quiet until \(Self.clock(until))", "Đang im tới \(Self.clock(until))")
                    calm.append(e)
                } else {
                    // One row: a click keeps quiet for the usual length, the arrow picks another.
                    let q = BuddySettings.quietMinutes
                    calm.append(MenuEntry(id: "snooze", title: L("Quiet ", "Im lặng ") + BuddySettings.quietName(q), icon: "moon",
                                          hint: L("No speaking or reminders for a while; the arrow picks how long", "Không nói, không nhắc trong một lúc; mũi tên để chọn bao lâu"), more: .quiet,
                                          run: { [weak self] in self?.snooze(until: BuddySettings.quietEnd(q)) }))
                }
                if let until = life?.focusUntil {
                    let left = max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))
                    var e = action("focus.stop", L("Stop focusing", "Dừng tập trung"), icon: "timer") { $0.focus(minutes: nil) }
                    e.detail = L("\(left) min", "\(left) phút")
                    calm.append(e)
                } else {
                    // One click starts the usual length; the length is changed one row down, only when wanted.
                    let m = BuddySettings.focusMinutes
                    calm.append(MenuEntry(id: "focus", title: L("Focus \(m) min", "Tập trung \(m) phút"), icon: "timer",
                                          hint: L("The buddy keeps still and holds reminders until it ends", "Buddy đứng yên, giữ lời nhắc tới khi hết giờ"), more: .focus,
                                          run: { [weak self] in self?.focus(minutes: m) }))
                }
                if let n = life?.reminders.count, n > 0 {
                    calm.append(MenuEntry(id: "plans", title: L("Your reminders", "Lời hẹn"), detail: "\(n)", icon: "alarm", kind: .open(.plans)))
                }
                out.append(MenuSection(id: "calm", entries: calm))
            }
            var more = [
                MenuEntry(id: "data", title: L("Buddy data", "Dữ liệu buddy"),
                          detail: storage.map { BuddyStorage.bytes($0.total) },
                          icon: "internaldrive",
                          hint: storageWeek.map { L("Room its data takes; \(BuddyStorage.change($0)) in a week", "Dung lượng dữ liệu của buddy; \(BuddyStorage.change($0)) trong 7 ngày") }
                                ?? L("Room its data takes on this Mac", "Dung lượng dữ liệu của buddy trên máy này"),
                          run: { [weak self] in self?.weighData(); self?.showData() }),
                MenuEntry(id: "share", title: L("Other buddies", "Buddy khác"),
                          detail: share.flatMap { $0.lanUntil != nil ? L("LAN open", "LAN mở") : nil },
                          icon: "arrow.left.arrow.right",
                          hint: L("Send files between Dev Buddies over Tailscale or the LAN; drop a file on the buddy", "Gửi file giữa các Dev Buddy qua Tailscale hoặc LAN; thả file vào buddy"),
                          run: { [weak self] in self?.share?.openSettings() }),
                action("looks", L("Change character…", "Đổi nhân vật…"), icon: "face.smiling", enabled: chat.run == nil) { $0.openLooks() },
                MenuEntry(id: "theme", title: L("Look", "Giao diện"), detail: BuddyTheme.now.name, icon: "paintpalette", kind: .open(.theme)),
            ]   // the AI and model are chosen at the top of the chat
            if chat.provider.needsKey {
                more.append(MenuEntry(id: "key", title: L("API key", "Khoá API"),
                                      detail: chat.keyName ?? L("None", "Chưa có"), icon: "key",
                                      hint: L("The \(chat.provider.company) key from your Vault the chat uses", "Khoá \(chat.provider.company) trong Két mà chat dùng"), kind: .open(.key)))
            }
            out.append(MenuSection(id: "more", entries: more))
            out.append(MenuSection(id: "end", entries: [
                chatOnly ? action("clear", L("Clear this chat", "Xoá cuộc trò chuyện"), icon: "trash", enabled: free && !chat.lines.isEmpty) { $0.chat?.clear() }
                         : action("home", L("Move to the corner", "Về góc màn hình"), icon: "arrow.down.right.square") { $0.goHome() },
                action("settings", L("Settings…", "Cài đặt…"), icon: "gearshape") { $0.openSettings() },
                action("off", L("Turn off", "Tắt buddy"), icon: "power") { $0.set(on: false) },
            ]))
            return out
        case .strip:
            let items = BuddySettings.infoItems, on = BuddySettings.info
            return [
                MenuSection(id: "strip.on", entries: [toggle("strip.show", L("Show the strip", "Hiện dải số liệu"), on) { $0.set(info: !BuddySettings.info) }]),
                MenuSection(id: "strip.items", title: L("Show up to \(InfoItem.most)", "Hiện tối đa \(InfoItem.most) mục"), entries: InfoItem.allCases.map { i in
                    pick("item." + i.rawValue, i.name, items.contains(i), enabled: on && (items.contains(i) ? items.count > 1 : items.count < InfoItem.most)) { c in
                        let now = BuddySettings.infoItems
                        c.set(infoItems: now.contains(i) ? now.filter { $0 != i } : now + [i])
                    }
                }),
                MenuSection(id: "strip.style", title: L("Style", "Kiểu"), entries: InfoStyle.allCases.map { s in
                    pick("style." + s.rawValue, s.name, s == BuddySettings.infoStyle, enabled: on) { $0.set(infoStyle: s) }
                }),
            ] + (BuddySettings.infoStyle != .card ? [] : [
                MenuSection(id: "strip.draw", title: L("CPU, RAM, disk, battery", "CPU, RAM, ổ đĩa, pin"), entries: InfoDraw.allCases.map { d in
                    pick("draw." + d.rawValue, d.name, d == BuddySettings.infoDraw, enabled: on) { $0.set(infoDraw: d) }
                }),
            ])
        case .outside:
            let pages: [OutsidePart: MenuPage] = [.weather: .city, .follow: .follows]
            return OutsidePart.allCases.map { p in
                var e = toggle("out." + p.rawValue, p.name, BuddyOutside.isOn(p), icon: p.icon, more: pages[p]) { $0.flip(p) }
                switch p {
                case .weather: e.detail = BuddyOutside.city?.name ?? L("Pick a city", "Chọn thành phố")
                case .news: e.detail = nil
                case .follow: e.detail = (chat.outside?.follows.count).flatMap { $0 > 0 ? "\($0)" : nil }
                }
                // Once on, where to see it is the next row.
                var rows = [e]
                if BuddyOutside.isOn(p) {
                    switch p {
                    case .weather: rows.append(action("see.weather", L("See the weather", "Xem thời tiết"), icon: "arrow.right") { $0.openBrief(.weather) })
                    case .news: rows.append(action("see.news", L("See the headlines", "Xem tin mới nhất"), icon: "arrow.right") { $0.openBrief(.news) })
                        rows.append(action("news.choose", L("Papers and topics…", "Chọn báo và chủ đề…"), icon: "slider.horizontal.3") { $0.openBrief(.news, page: .choose) })
                    case .follow: rows.append(seeFollows(chat.outside?.follows ?? []))
                    }
                }
                return MenuSection(id: "out." + p.rawValue, entries: rows, note: p.told)
            }
        case .city:
            let now = BuddyOutside.city
            var list = Lang.current == .vi ? City.vietnam : []
            if let now, !list.contains(now) { list.insert(now, at: 0) }
            return [MenuSection(id: "cities", entries: list.map { c in pick("city." + c.name, c.name, c == now) { $0.pick(city: c) } }),
                    MenuSection(id: "cities.more", entries: [action("city.other", L("Another city…", "Thành phố khác…"), icon: "magnifyingglass") { $0.openBrief(.weather, page: .city) }])]
        case .follows:
            // A click reads; stopping one is its own row, on its own page.
            let all = chat.outside?.follows ?? []
            var out = [MenuSection(id: "follows.see", entries: [seeFollows(all)])]
            if !all.isEmpty {
                out.append(MenuSection(id: "follows", entries: all.map { f in
                    var e = action("follow." + f.url, f.name, icon: f.icon) { $0.openBrief(.follow, page: .topic(f.url)) }
                    e.detail = Follow.unread([f]); e.hint = L("Read the latest", "Đọc tin gần nhất")
                    return e
                }))
            }
            var more: [MenuEntry] = []
            if !all.isEmpty { more.append(action("follow.add", L("Follow something else…", "Theo dõi thêm…"), icon: "plus", enabled: all.count < Follow.most) { $0.addFollow() }) }
            if !all.isEmpty { more.append(MenuEntry(id: "follow.stop", title: MenuPage.unfollow.title, icon: "minus.circle", kind: .open(.unfollow))) }
            if !more.isEmpty { out.append(MenuSection(id: "follows.more", entries: more)) }
            return out
        case .unfollow:
            let all = chat.outside?.follows ?? []
            return [MenuSection(id: "unfollow", entries: all.map { f in
                var e = action("unfollow." + f.url, f.name, icon: "minus.circle") { _ = $0.chat?.outside?.drop(f.url); $0.onChange() }
                e.stays = true; e.hint = L("Stop following \(f.name)", "Bỏ theo dõi \(f.name)")
                return e
            }, note: all.isEmpty ? L("Nothing left to stop.", "Không còn mục nào.") : L("Click one to stop following it.", "Bấm vào một mục để bỏ theo dõi."))]
        case .reminders:
            return [
                MenuSection(id: "news.on", entries: [toggle("news.show", L("Remind me", "Nhắc tôi"), BuddySettings.news) { $0.set(news: !BuddySettings.news) }]),
                MenuSection(id: "news.topics", title: L("About", "Nhắc về"), entries: NewsTopic.allCases.map { t in
                    pick("topic." + t.rawValue, t.name, BuddySettings.topics.contains(t), enabled: BuddySettings.news) { $0.set(topics: BuddySettings.topics.symmetricDifference([t])) }
                }),
            ]
        case .model:
            return [MenuSection(id: "models", entries: ChatProviders.listed(here: LocalAI.shared.names(.ollama), omlx: LocalAI.shared.names(.omlx), chosen: chat.provider.pick).map { p in
                pick("model." + p.pick, p.name, p.pick == chat.provider.pick, detail: p.about, enabled: free) { _ = $0.set(model: p.pick) }
            })]
        case .key:
            guard chat.provider.needsKey else { return [] }
            let keys = Self.keys(for: chat.provider).map { n in pick("key." + n, n, n == chat.keyName, enabled: free) { $0.chat?.choose(key: n) } }
            return [MenuSection(id: "keys", entries: keys),
                    MenuSection(id: "keys.add", entries: [action("key.add", L("Add a key to the Vault…", "Thêm khoá vào Két…"), icon: "plus") { $0.addKey() }])]
        case .theme:
            return [MenuSection(id: "themes", entries: BuddyTheme.allCases.map { t in
                pick("theme." + t.rawValue, t.name, t == BuddyTheme.now, detail: t.about) { $0.set(theme: t) }
            })]
        case .energy:
            var out = [
                MenuSection(id: "energies", entries: BuddyEnergy.allCases.map { e in
                    pick("energy." + e.rawValue, e.name, e == BuddySettings.energy, detail: e.about) { $0.set(energy: e) }
                }),
                MenuSection(id: "energy.perch", entries: [
                    toggle("perch", L("Sit on the front window", "Ngồi trên cửa sổ đang dùng"), BuddySettings.perch, icon: "macwindow", enabled: BuddySettings.energy == .lively) { $0.set(perch: !BuddySettings.perch) },
                    { var e = toggle("holidays", L("Holiday hats and scenes", "Mũ và cảnh ngày lễ"), BuddySettings.holidays, icon: "gift", more: .holidays) { $0.set(holidays: !BuddySettings.holidays) }
                      e.hint = L("On a holiday, rest the pointer on me; the arrow plays one any day", "Dịp lễ, để yên chuột trên mình là diễn; mũi tên để xem thử"); return e }(),
                ]),
                MenuSection(id: "energy.quiet", title: L("Quiet", "Im lặng"), entries: company?.snoozedUntil != nil
                    ? [action("energy.wake", L("Speak again", "Nói lại"), icon: "speaker.wave.2") { $0.snooze(until: nil) }]
                    : [action("energy.hour", L("For an hour", "Trong 1 giờ"), icon: "moon") { $0.snooze(until: Date().addingTimeInterval(3600)) },
                       action("energy.morning", L("Until tomorrow morning", "Tới sáng mai"), icon: "moon.zzz") { $0.snooze(until: BuddyManners.tomorrowMorning(Date())) }]),
            ]
            if let muted = company?.mutedCues, !muted.isEmpty {
                out.append(MenuSection(id: "energy.muted", title: L("Quiet for a day because you closed them", "Đang im một ngày vì bạn đã đóng"), entries: muted.map { c in
                    action("unmute." + c.rawValue, L("Switch back on: \(c.name)", "Bật lại: \(c.name)"), icon: "bell") { $0.company?.unmute(c) }
                }))
            }
            return out
        case .holidays:
            return [MenuSection(id: "holidays.play", title: L("Play one now", "Xem thử ngay"), entries: HolidayScene.allCases.map { s in
                action("holiday." + s.rawValue, s.name, icon: "play.circle") { c in 
                    let a = c.play(s, wait: 0)
                    if a == .presenting || a == .notNow { c.company?.say(L("Not just now", "Lúc này chưa diễn được"), a.words) }
                }
            }, note: L("On a holiday, rest the pointer on me for a second. They also come by themselves a few times a day, never while you type, present or focus.",
                       "Dịp lễ, để yên chuột trên mình một giây là diễn. Mỗi ngày mình cũng tự diễn vài lần, trừ lúc bạn đang gõ, trình chiếu hay tập trung."))]
        case .quiet:
            return [MenuSection(id: "quiet.lengths", entries: BuddySettings.quietLengths.map { m in
                pick("quiet.\(m)", BuddySettings.quietName(m), m == BuddySettings.quietMinutes) { BuddySettings.quietMinutes = m; $0.snooze(until: BuddySettings.quietEnd(m)) }
            })]
        case .focus:
            // One list of lengths; the one used last is ticked and kept for next time.
            return [MenuSection(id: "focus.lengths", entries: BuddySettings.focusLengths.map { m in
                pick("focus.\(m)", m < 60 ? L("\(m) minutes", "\(m) phút") : m % 60 == 0 ? L("\(m / 60) hour" + (m == 60 ? "" : "s"), "\(m / 60) giờ") : L("\(m / 60) h \(m % 60) min", "\(m / 60) giờ \(m % 60) phút"),
                     m == BuddySettings.focusMinutes) { BuddySettings.focusMinutes = m; $0.focus(minutes: m) }
            }), MenuSection(id: "focus.more", entries: [MenuEntry(id: "focus.hint", title: L("Other: /focus 40 in the chat", "Khác: gõ /focus 40"), icon: "keyboard", enabled: false)])]
        case .plans:
            let items = life?.reminders ?? []
            return [MenuSection(id: "plans.list", entries: items.map { r in
                MenuEntry(id: "plan." + r.id, title: r.what.isEmpty ? L("Reminder", "Lời hẹn") : r.what, detail: BuddyLife.when(Date(timeIntervalSince1970: r.at)), icon: "alarm",
                          hint: L("Click to remove this reminder", "Bấm để xoá lời hẹn này"),
                          run: { [weak self] in self?.forget(r) })
            })]
        }
    }

    static func clock(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "H:mm"; return f.string(from: d) }

    /// Vault items named after this company, and nothing else: another company's key must not be one click away from being sent.
    static func keys(for p: ChatProvider) -> [String] {
        VaultStore.catalogSnapshot().filter { $0.kinds.contains { $0 == .apiKey || $0 == .token } }.map(\.name).filter(p.owns).sorted()
    }

    /// Each kind of talk on its own screen; what is under way stays in view.
    private func open(_ mode: BuddyChat.Mode) {
        chat?.choosing = false
        if chat?.free == true { chat?.mode = mode }
        showChat(focus: true)
    }
    private func openLooks() { chat?.choosing = true; showChat(focus: true) }
    /// The switch in the panel. Following with nothing in it is no use yet: the brief asks what to follow.
    private func flip(_ p: OutsidePart) {
        let on = !BuddyOutside.isOn(p)
        set(outside: p, on)
        if p == .follow, on, chat?.outside?.follows.isEmpty == true { closeOptions(); openBrief(.follow, page: .add) }
    }
    /// "See what's new", or what comes before it: something to follow.
    private func seeFollows(_ all: [Follow]) -> MenuEntry {
        var e = MenuEntry(id: "see.follow", title: all.isEmpty ? L("Pick something to follow…", "Chọn chủ đề theo dõi…") : L("See what's new", "Xem có gì mới"), detail: Follow.unread(all),
                          icon: all.isEmpty ? "plus" : "arrow.right")
        e.run = { [weak self] in
            if all.isEmpty { self?.addFollow() } else { self?.openBrief(.follow) }
        }
        return e
    }
    private func addFollow() { if !BuddyOutside.isOn(.follow) { set(outside: .follow, true) }; openBrief(.follow, page: .add) }
    private func pick(city c: City) { BuddyOutside.city = c; brief?.model.load(.weather); onChange() }

    /// The chat with these words in its box, to send or change: from Personal › Today ("Hỏi buddy"). false: the buddy is off.
    func openChat(with words: String) -> Bool {
        guard let chat else { return false }
        chat.choosing = false
        if chat.free { chat.mode = .talk; if chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { chat.draft = words } }
        showChat(focus: true)
        return true
    }

    private func goHome() {
        UserDefaults.standard.removeObject(forKey: BuddyPlace.key)
        view?.land()
        panel?.setFrameOrigin(BuddyPlace.restored(nil, screens: Self.screens, size: BuddySettings.size.window))
        company?.place(); placeChat()
    }
}

/// Asks the AI tools what they have, once a launch: Claude Code's sign-in, Antigravity's and Cursor's models.
/// Only when the picker or Settings › Experimental opens, or a tool is chosen.
@MainActor enum ToolCheck {
    static var claude: (signedIn: Bool, who: String)?
    private static var state = 0   // 0 not asked, 1 asking, 2 done
    private static var waiting: [@MainActor () -> Void] = []
    static func run(_ then: @escaping @MainActor () -> Void) {
        if state == 2 { return then() }
        waiting.append(then)
        guard state == 0 else { return }
        state = 1
        Task.detached {
            var account: (Bool, String)?
            if let path = CLITool.claude.path(), let out = BuddyChat.output(path, ["auth", "status", "--json"]),
               let j = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [String: Any] {
                let plan = (j["subscriptionType"] as? String).map { " · " + $0.capitalized } ?? ""
                account = (j["loggedIn"] as? Bool ?? false, ((j["email"] as? String) ?? "") + plan)
            }
            var lists: [String: [String]] = [:]
            for t in [CLITool.antigravity, .cursor] where t.checked {
                if let path = t.path(), let args = t.listModels, let out = BuddyChat.output(path, args) {
                    lists["cli." + t.rawValue] = CLITool.models(out).map { $0.id + "\t" + $0.name }
                }
            }
            await MainActor.run { [account, lists] in
                if let account { claude = (account.0, account.1) }
                for (id, l) in lists where !l.isEmpty { BuddySettings.setModels(l, id) }
                state = 2
                let all = waiting; waiting = []
                all.forEach { $0() }
            }
        }
    }
    static func run() async {
        await port()
        await withCheckedContinuation { c in run { c.resume() } }
    }
    /// How many models the AI port offers; nil while it is not running.
    static var portModels: Int?
    static func port() async {
        var r = URLRequest(url: URL(string: PortProvider.address + "/models?capability=language")!, timeoutInterval: 3)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, res) = try? await ClaudeBrain.session.data(for: r), (res as? HTTPURLResponse)?.statusCode == 200 else { portModels = nil; return }
        let ids = PortProvider.catalog(data)
        BuddySettings.setModels(ids, "port")
        PortProvider.listed = ids
        portModels = ids.count
    }
}

extension Connection {
    /// One line under its name: whether it can answer now.
    @MainActor func status() -> (ok: Bool, text: String) {
        switch kind {
        case .tool(let t):
            guard t.checked else { return (false, L("Not supported yet", "Chưa hỗ trợ")) }
            guard t.path() != nil else { return (false, L("Not installed", "Chưa cài")) }
            if t == .claude, let a = ToolCheck.claude {
                return a.signedIn ? (true, L("Ready", "Sẵn sàng") + (a.who.isEmpty ? "" : " · " + a.who)) : (false, L("Not signed in", "Chưa đăng nhập"))
            }
            return (true, L("Installed", "Đã cài"))
        case .port:
            switch ToolCheck.portModels {
            case nil: return (false, L("Not running", "Chưa chạy"))
            case let n? where n == 0: return (false, L("No model plugged in", "Chưa cắm model"))
            case let n?: return (true, L("Ready · \(n) model(s)", "Sẵn sàng · \(n) model"))
            }
        case .key:
            return BuddySettings.keyName(id) != nil ? (true, L("Ready · API key", "Sẵn sàng · Khoá API")) : (false, L("Not set up · Uses a key", "Chưa thiết lập · Dùng khoá"))
        case .here:
            return LocalAI.line(engine, saved: BuddySettings.lastModel(id), mine: LocalAI.shared.state(engine), other: LocalAI.shared.state(engine.other))
        case .server:
            let o = BuddySettings.other
            return o.address.isEmpty ? (false, L("Not set up", "Chưa thiết lập")) : (true, L("Ready · ", "Sẵn sàng · ") + (URL(string: o.address)?.host ?? o.address))
        case .none: return (true, L("Always ready · no network", "Luôn sẵn sàng · không cần mạng"))
        }
    }
    /// The one thing Settings offers on its row, or nil: there is nothing to press.
    @MainActor func offer(chosen: Bool) -> (act: String, label: String)? {
        if chosen {
            // The model in use is gone: the chat has the ones to pick from.
            return kind == .here && LocalAI.gone(BuddySettings.lastModel(id), LocalAI.shared.state(engine)) ? ("use", L("Choose…", "Chọn…")) : nil
        }
        let ok = status().ok
        switch kind {
        case .tool(let t):
            guard t.checked, t.path() != nil else { return nil }
            if t == .claude, ToolCheck.claude?.signedIn == false { return ("login", L("Sign in", "Đăng nhập")) }
            return ("use", L("Use", "Dùng"))
        case .port: return ok ? ("use", L("Use", "Dùng")) : nil
        case .key: return ok ? ("use", L("Use", "Dùng")) : ("setup", L("Set up", "Thiết lập"))
        case .here: return ok ? ("use", L("Use", "Dùng")) : LocalAI.shared.state(engine) == .locked ? ("setup", L("Set up", "Thiết lập")) : nil
        case .server: return ok ? ("use", L("Use", "Dùng")) : ("setup", L("Set up", "Thiết lập"))
        case .none: return ("use", L("Use", "Dùng"))
        }
    }
}

/// What Settings › Experimental shows: every character as it was drawn, the chosen one's colours, the models.
enum BuddyCatalog {
    private static func image(_ look: BuddyLook) -> String {
        guard let p = BuddyArt.portrait(look, scale: 1.2), let png = NSBitmapImageRep(cgImage: p).representation(using: .png, properties: [:]) else { return "" }
        return "data:image/png;base64," + png.base64EncodedString()
    }
    static func tintName(_ t: Int) -> String { t == 0 ? L("Original", "Màu gốc") : L("Color \(t + 1)", "Màu \(t + 1)") }
    @MainActor static func page() -> [String: Any] {
        let now = BuddySettings.look
        return ["character": now.character.rawValue, "tint": now.tint, "model": BuddySettings.provider,
                "characters": BuddyCharacter.allCases.map { ["id": $0.rawValue, "name": $0.name, "image": image(BuddyLook(character: $0))] },
                "tints": BuddyArt.tints.map { ["id": String($0), "name": tintName($0), "image": image(BuddyLook(character: now.character, tint: $0))] },
                "models": ChatProviders.listed(here: LocalAI.shared.names(.ollama), omlx: LocalAI.shared.names(.omlx), chosen: BuddySettings.provider).map { ["id": $0.pick, "name": $0.name, "about": $0.about] },
                "ai": ai()]
    }
    /// One row an AI: its sign, name, one line of status and the button, if any. Usable ones first.
    @MainActor static func ai() -> [[String: Any]] {
        let on = Connection.of(ChatProviders.find(BuddySettings.provider)).id
        return Connection.all.map { c in
            let s = c.status(), o = c.offer(chosen: c.id == on)
            var row: [String: Any] = ["id": c.id, "name": c.name, "mark": c.mark, "tint": String(format: "#%06X", c.tint), "status": s.text, "ok": s.ok, "on": c.id == on]
            if let o { row["act"] = o.act; row["label"] = o.label }
            return row
        }
    }
    /// The strip's and the reminders' switches. Apart from `page`, which draws every character.
    static func extras() -> [String: Any] {
        let items = BuddySettings.infoItems, topics = BuddySettings.topics
        return ["info": BuddySettings.info, "news": BuddySettings.news, "most": InfoItem.most, "style": BuddySettings.infoStyle.rawValue,
                "size": BuddySettings.size.rawValue, "sizes": BuddySize.allCases.map { ["id": $0.rawValue, "name": $0.name] },
                "items": InfoItem.allCases.map { ["id": $0.rawValue, "name": $0.name, "on": items.contains($0)] as [String: Any] },
                "wait": InfoItem.canWait.filter(items.contains).map { ["id": $0.rawValue, "name": $0.name, "on": BuddySettings.infoWait.contains($0)] as [String: Any] },
                "styles": InfoStyle.allCases.map { ["id": $0.rawValue, "name": $0.name, "about": $0.about] },
                "draw": BuddySettings.infoDraw.rawValue, "draws": BuddySettings.infoStyle == .card ? InfoDraw.allCases.map { ["id": $0.rawValue, "name": $0.name, "about": $0.about] } : [],
                "topics": NewsTopic.allCases.map { ["id": $0.rawValue, "name": $0.name, "on": topics.contains($0)] as [String: Any] },
                "theme": BuddySettings.theme.rawValue, "themes": BuddyTheme.allCases.map { ["id": $0.rawValue, "name": $0.name, "about": $0.about] },
                "knowsMac": BuddySettings.knowsMac, "changes": BuddySettings.changes, "keepChat": BuddySettings.keepChat,
                "instructions": BuddySettings.instructions, "longest": BuddyMind.longestInstructions, "memory": BuddySettings.memory, "presets": BuddySettings.presets,
                "energy": BuddySettings.energy.rawValue, "perch": BuddySettings.perch, "ports": BuddySettings.ports,
                "energies": BuddyEnergy.allCases.map { ["id": $0.rawValue, "name": $0.name, "about": $0.about, "does": Self.does($0)] },
                "muted": BuddyCompany.stillMuted().map { ["id": $0.rawValue, "name": $0.name] }]
    }

    /// What a level adds to the one below it, in words.
    static func does(_ e: BuddyEnergy) -> String {
        let added = BuddyCue.allCases.filter { $0.from == e && $0.kind != .asked && $0.kind != .needsYou }.map(\.name)
        switch e {
        case .quiet: return L("Only what you asked for and what needs you.", "Chỉ việc bạn nhờ và việc cần bạn.")
        case .balanced: return L("Adds: ", "Thêm: ") + added.joined(separator: ", ") + L(". What you copy gets a small sign, no words.", ". Thứ vừa chép chỉ có dấu nhỏ, không lời.")
        case .lively: return L("Adds: ", "Thêm: ") + added.joined(separator: ", ") + L(", words about what you copy, sleepy late at night.", ", lời về thứ vừa chép, buồn ngủ khi khuya.")
        }
    }
}
