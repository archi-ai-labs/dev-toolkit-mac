import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// The experiment's switches. Everything is off until the person turns it on in Settings › Experimental.
enum BuddySettings {
    private static let d = UserDefaults.standard
    static var on: Bool { get { d.bool(forKey: "buddy.on") } set { d.set(newValue, forKey: "buddy.on") } }
    static var agent: Bool { get { d.bool(forKey: "buddy.agent") } set { d.set(newValue, forKey: "buddy.agent") } }
    /// `ChatProvider.pick`: the company and its model.
    static var provider: String { get { ChatProviders.find(d.string(forKey: "buddy.provider")).pick } set { d.set(newValue, forKey: "buddy.provider") } }
    static var look: BuddyLook {
        get {
            let tint = d.integer(forKey: "buddy.tint")
            return BuddyLook(character: d.string(forKey: "buddy.character").flatMap(BuddyCharacter.init) ?? BuddyLook().character, tint: BuddyArt.tints.contains(tint) ? tint : 0)
        }
        set { d.set(newValue.character.rawValue, forKey: "buddy.character"); d.set(newValue.tint, forKey: "buddy.tint") }
    }
    /// The strip of numbers beside the buddy.
    static var info: Bool { get { d.object(forKey: "buddy.info") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.info") } }
    static var infoItems: [InfoItem] { get { InfoItem.read(d.stringArray(forKey: "buddy.info.items")) } set { d.set(newValue.map(\.rawValue), forKey: "buddy.info.items") } }
    static var infoStyle: InfoStyle { get { d.string(forKey: "buddy.info.style").flatMap(InfoStyle.init) ?? .line } set { d.set(newValue.rawValue, forKey: "buddy.info.style") } }
    /// Whether it speaks up by itself, and about what.
    static var news: Bool { get { d.object(forKey: "buddy.news") as? Bool ?? true } set { d.set(newValue, forKey: "buddy.news") } }
    static var topics: Set<NewsTopic> { get { NewsTopic.read(d.stringArray(forKey: "buddy.news.topics")) } set { d.set(newValue.map(\.rawValue).sorted(), forKey: "buddy.news.topics") } }
    static let toldKey = "buddy.news.told"
    /// The name of a Vault item, never its value.
    static func keyName(_ provider: String) -> String? { d.string(forKey: "buddy.vaultKey." + provider).flatMap { $0.isEmpty ? nil : $0 } }
    static func setKeyName(_ name: String?, _ provider: String) { d.set(name ?? "", forKey: "buddy.vaultKey." + provider) }
}

/// The conversation and the current task. Lives in memory only and is gone when the buddy is switched off.
@MainActor final class BuddyChat: ObservableObject {
    struct Line: Identifiable { let id = UUID(); enum Who { case me, buddy, note }; var who: Who; var text: String; var again = false; var mode = Mode.talk }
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
    @Published var here = LocalAI.shared.state   // what Ollama has on this Mac
    @Published var shown = false                      // the window is on screen
    @Published var look = BuddySettings.look
    @Published var choosing = false                   // the characters are shown in place of the conversation
    @Published var escapeWorks = false                // another app may hold the key
    @Published var granted = (screen: false, control: false)
    @Published var notice: BuddyNotice?               // something the buddy says by itself, while the chat is open

    let hands = MacHands()
    var readKey: (String, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done(nil) }
    var onMood: (Mood?, _ flash: Mood?) -> Void = { _, _ in }
    /// The task began or ended: Esc is taken only in between.
    var onTask: (Bool) -> Void = { _ in }
    var onGrowth: () -> Void = {}
    private var turns: [ChatTurn] = []
    private var work: Task<Void, Never>?
    private var missed: (text: String, mode: Mode)?   // the question that got no answer
    private static let keptTurns = 40

    /// The text of the conversation goes along to the new model, except out of this Mac: what was said to a model here was
    /// said on the promise that it stays here.
    func choose(provider pick: String) {
        guard free else { return }
        let before = provider
        provider = ChatProviders.find(pick); BuddySettings.provider = provider.pick; keyName = BuddySettings.keyName(provider.id)
        if !provider.canAct { mode = .talk }
        guard !before.needsKey, provider.needsKey, !turns.isEmpty || missed != nil else { return }
        turns = []
        if let m = missed { missed = nil; if draft.isEmpty { draft = m.text }; for i in lines.indices { lines[i].again = false } }
        say(.note, L("What you wrote before stays on this Mac. \(provider.company) starts fresh.", "Những gì bạn viết trước đó ở lại trên máy này. \(provider.company) bắt đầu lại từ đầu."))
    }

    /// Asks Ollama what it has. Someone who wanted a model on this Mac gets the first one as soon as there is one.
    func checkHere() async {
        let s = await LocalAI.shared.check()
        if here != s { here = s }
        if free, let p = provider as? LocalProvider, p.model == nil, let first = LocalAI.shared.names.first { choose(provider: LocalProvider(model: first).pick) }
    }

    /// There is something to answer with: a key, or a model on this Mac.
    var ready: Bool { (provider as? LocalProvider)?.ready(here) ?? (keyName != nil) }

    /// Nothing is being answered or done, so the model may change.
    var free: Bool { !busy && run == nil }

    func choose(key name: String?) { BuddySettings.setKeyName(name, provider.id); keyName = name }

    func checkAccess() { granted = (ScreenAccess.granted, AXIsProcessTrusted()) }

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
        guard ready else { return }
        draft = ""
        ask(text)
    }

    /// Asks the question that got no answer once more, in place of the failed try.
    func again() {
        guard free, ready, let m = missed, let from = lines.lastIndex(where: { $0.who == .me }) else { return }
        lines.removeSubrange(from...)
        if m.mode == .talk || agentOn && provider.canAct { mode = m.mode }
        ask(m.text)
    }

    private func ask(_ text: String) {
        missed = nil
        for i in lines.indices where lines[i].again { lines[i].again = false }
        say(.me, text)
        busy = true; onMood(.thinking, nil)
        work = Task {
            if !provider.needsKey { return await talk(text, "") }
            guard let keyName else { return end(nil) }
            let key: String? = await withCheckedContinuation { c in readKey(keyName) { c.resume(returning: $0) } }
            if Task.isCancelled { return }
            if let key {
                guard let own = provider.usable(key) else {
                    return drop(key: L("\(keyName) is not an \(provider.company) key, so I didn't send it. Pick or add another one below.", "\(keyName) không phải khoá của \(provider.company) nên tôi không gửi đi. Chọn hoặc thêm khoá khác ở bên dưới."), text)
                }
                mode == .task ? await plan(text, own) : await talk(text, own)
            } else { end(L("Couldn't read \(keyName) from the Vault. Pick another key from the ⋯ menu.", "Không đọc được \(keyName) từ Két. Chọn khoá khác trong menu ⋯."), missed: text) }
        }
    }

    /// Stops an answer, or the task.
    func stop() {
        if let run { return run.stop() }
        guard busy else { return }
        work?.cancel()
        end(L("Stopped.", "Đã dừng."))
    }

    func clear() {
        guard !busy, run == nil else { return }
        lines = []; turns = []; missed = nil
    }

    func shutDown() {
        run?.stop(); work?.cancel()
        run = nil; busy = false; lines = []; turns = []; draft = ""
    }

    private func say(_ who: Line.Who, _ text: String) { lines.append(Line(who: who, text: text, mode: mode)); onGrowth() }

    /// `missed`: the question went unanswered, so the note offers to ask it again.
    private func end(_ note: String?, flash: Mood? = nil, missed text: String? = nil) {
        busy = false
        if let note { say(.note, note) }
        if let text, note != nil { missed = (text, mode); lines[lines.count - 1].again = true }
        onMood(nil, flash)
    }

    /// Forgets which key was chosen, so the key card comes back in place of the text box. The question is kept.
    private func drop(key note: String, _ text: String) {
        choose(key: nil)
        if draft.isEmpty { draft = text }
        end(note, flash: .worried)
    }

    // MARK: Talking

    private func talk(_ text: String, _ key: String) async {
        let asked = turns + [ChatTurn(role: .user, text: text)]
        var answer = "", note: String?, bad = false, at: Int?, shownAt = 0.0
        do {
            let (bytes, response) = try await (provider.needsKey ? ClaudeBrain.session : LocalAI.session).bytes(for: try provider.chatRequest(asked, key: key, tasks: agentOn))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 200 {
                var body = Data()
                for try await b in bytes { body.append(b); if body.count > 20_000 { break } }
                let why = provider.problem(status: status, body: body)
                if !provider.needsKey { await checkHere(); if Task.isCancelled { return } }   // the model may be gone
                return provider.needsKey && ChatProviders.refused(status) ? drop(key: why, text) : end(why, flash: .worried, missed: text)
            }
            reading: for try await line in bytes.lines {
                switch provider.read(line: line) {
                case nil: continue
                case .text(let t)?:
                    answer += t
                    // About 15 times a second is as fast as anyone reads; the rest would only redraw.
                    let now = ProcessInfo.processInfo.systemUptime
                    if let at { if now - shownAt > 0.066 { lines[at].text = answer; shownAt = now } } else { say(.buddy, answer); at = lines.count - 1; onMood(.talking, nil) }
                case .end(let n)?: note = n; break reading
                case .failed(let n)?: note = n; bad = true; break reading
                }
            }
        } catch {
            if Task.isCancelled { return }
            note = L("Couldn't reach \(provider.company): \(error.localizedDescription)", "Không kết nối được \(provider.company): \(error.localizedDescription)"); bad = true
            if !provider.needsKey { await checkHere(); if Task.isCancelled { return } }
        }
        if Task.isCancelled { return }
        if let at { lines[at].text = answer }
        // Only whole exchanges are remembered, so the next question never follows half an answer.
        if !bad, !answer.isEmpty { turns = Array((asked + [ChatTurn(role: .assistant, text: answer)]).suffix(Self.keptTurns)) }
        if answer.isEmpty, note == nil { note = L("No answer came back. Try again.", "Không có câu trả lời. Hãy thử lại.") }
        end(note, flash: bad ? .worried : nil, missed: bad || answer.isEmpty ? text : nil)
    }

    // MARK: Doing

    private func plan(_ task: String, _ key: String) async {
        let model = (provider as? ClaudeProvider)?.model ?? .opus
        do {
            let (status, data) = try await ClaudeBrain.send(try AgentAPI.planRequest(task: task, talk: turns, key: key, model: model), within: 90)
            if Task.isCancelled { return }
            switch AgentAPI.readPlan(status: status, body: data) {
            case .failed(let why): ChatProviders.refused(status) ? drop(key: why, task) : end(why, flash: .worried, missed: task)
            case .question(let q):
                remember(task, q); say(.buddy, q); end(nil)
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
        begin(AgentRun(task: task, plan: p, brain: ClaudeBrain(key: key, model: model), hands: hands))
    }

    /// Shows the plan and waits for the approval.
    func begin(_ r: AgentRun) {
        busy = false; mode = .task; checkAccess()
        r.onChange = { [weak self, weak r] in if let self, let r, self.run === r { self.changed(r) } }
        run = r
        onMood(.asking, nil); onGrowth()
    }

    /// The single approval.
    func approve() {
        guard let run, run.state == .ready else { return }
        checkAccess()
        guard granted.screen, granted.control, agentOn else { return }
        onTask(true)
        run.approve()
    }

    private func changed(_ r: AgentRun) {
        tick += 1
        switch r.state {
        case .ready: break
        case .running: onMood(.working, nil)
        case .waiting: onMood(.asking, nil); onGrowth()
        case .ended(let e):
            run = nil; onTask(false)
            let (text, mood): (String, Mood?) = switch e {
            case .done(let s): (s.isEmpty ? L("Done.", "Xong rồi.") : s, .happy)
            case .stopped: (L("Stopped. Nothing more will be done.", "Đã dừng, tôi không làm gì thêm."), nil)
            case .limit(let s), .failed(let s): (s + L(" Finished \(r.step) of \(r.plan.steps.count) steps.", " Xong \(r.step)/\(r.plan.steps.count) bước."), .worried)
            }
            remember(r.task, text)
            if case .done = e { say(.buddy, text); onMood(nil, mood) } else { end(text, flash: mood) }
        }
    }

    func refresh() { tick += 1 }
}

/// Owns the windows. Nothing exists while the switch is off: no window, no timer, no hotkey.
@MainActor final class BuddyController: NSObject {
    private var panel: BuddyPanel?, view: BuddyView?, talk: ChatPanel?, chat: BuddyChat?
    private var watcher: NSObjectProtocol?, escape: HotKey?, clock: Timer?
    var readKey: (String, @escaping @MainActor (String?) -> Void) -> Void = { _, done in done(nil) }
    var addKey: () -> Void = {}
    var openSettings: () -> Void = {}
    var onChange: () -> Void = {}
    /// The strip and the bubble; nil while the buddy is off.
    private(set) var company: BuddyCompany?
    var openInfo: (InfoItem) -> Void = { _ in }
    var openNotice: (BuddyNotice.Place) -> Void = { _ in }
    /// Take and hand in a reading now, instead of at the next tick.
    var wantFeed: () -> Void = {}

    var isOn: Bool { panel != nil }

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
    /// False while an answer or a task is under way.
    func set(model pick: String) -> Bool {
        if let chat { guard chat.free else { return false }; chat.choose(provider: pick) } else { BuddySettings.provider = ChatProviders.find(pick).pick }
        onChange()
        return true
    }
    func set(agent: Bool) { BuddySettings.agent = agent; apply(); onChange() }
    func set(info on: Bool) { BuddySettings.info = on; showInfo() }
    func set(infoItems items: [InfoItem]) { BuddySettings.infoItems = items; showInfo() }
    func set(infoStyle style: InfoStyle) { BuddySettings.infoStyle = style; showInfo() }
    func set(news on: Bool) { BuddySettings.news = on; if !on { company?.dismiss() }; onChange() }
    func set(topics: Set<NewsTopic>) { BuddySettings.topics = topics; onChange() }
    private func showInfo() { wantFeed(); company?.refresh(); placeChat(); onChange() }

    private func start() {
        guard panel == nil else { return }
        let p = BuddyPanel(), v = BuddyView(frame: CGRect(origin: .zero, size: BuddyArt.size)), c = BuddyChat()
        p.contentView = v
        v.look = BuddySettings.look
        p.setFrameOrigin(BuddyPlace.restored(UserDefaults.standard.array(forKey: BuddyPlace.key) as? [Double], screens: Self.screens, size: BuddyArt.size))
        v.onPoke = { [weak self] in self?.toggleChat() }
        v.onMenu = { [weak self, weak v] e in if let self, let v { NSMenu.popUpContextMenu(self.menu(), with: e, for: v) } }
        let b = BuddyCompany(panel: p, view: v, chat: c)
        b.chatOpen = { [weak self] in self?.talk?.isVisible == true }
        b.open = { [weak self] in self?.openInfo($0) }
        b.go = { [weak self] in self?.openNotice($0) }
        b.menu = { [weak self] in self?.infoMenu() ?? NSMenu() }
        v.onCarry = { [weak b] _ in b?.place() }
        v.onMoved = { [weak self] to in
            UserDefaults.standard.set([to.x, to.y], forKey: BuddyPlace.key)
            self?.company?.place(); self?.placeChat()
        }
        c.readKey = { [weak self] name, done in if let self { self.readKey(name, done) } else { done(nil) } }
        c.onMood = { [weak v] m, flash in v?.mood = m; if let flash { v?.react(flash, for: 3) } }
        c.onTask = { [weak self] on in self?.task(on) }
        c.onGrowth = { [weak self] in if self?.chat?.run != nil { self?.showChat(focus: false) } }
        c.hands.stepAside = { [weak self] points in self?.stepAside(points) ?? {} }
        c.hands.holdEscape = { [weak self] on in self?.hold(escape: on) }
        panel = p; view = v; chat = c; company = b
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
        chat?.shutDown(); task(false)
        view?.setTicking(false); chat?.shown = false
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        NotificationCenter.default.removeObserver(self)
        company?.stop(); talk?.close(); panel?.close()
        watcher = nil; company = nil; talk = nil; panel = nil; view = nil; chat = nil
    }

    private static var screens: [CGRect] { NSScreen.screens.map(\.visibleFrame) }

    @objc private func screensChanged() {
        guard let panel else { return }
        let at = view?.home ?? panel.frame.origin
        view?.land()
        panel.setFrameOrigin(BuddyPlace.restored([at.x, at.y], screens: Self.screens, size: BuddyArt.size))
        company?.place(); placeChat()
    }

    // MARK: The task: Esc and getting out of the way

    private func task(_ on: Bool) {
        hold(escape: on)
        on ? chat?.hands.touch.watch() : chat?.hands.touch.unwatch()
        clock?.invalidate(); clock = nil
        guard on else { return }
        // Give the keyboard back to the app the task is about.
        if let talk { talk.orderOut(nil); talk.orderFrontRegardless() }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.chat?.refresh() } }
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }

    private func hold(escape on: Bool) {
        escape = nil   // releases the key first
        if on { escape = HotKey(id: 41, keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in MainActor.assumeIsolated { self?.chat?.stop() } } }
        if on { chat?.escapeWorks = escape != nil }
    }

    private func stepAside(_ points: [CGPoint]) -> () -> Void {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let here = points.map { CGPoint(x: $0.x, y: top - $0.y) }   // top-left origin to AppKit's bottom-left
        let away = ([panel, talk].compactMap { $0 as NSPanel? } + (company?.windows ?? [])).filter { w in w.isVisible && (points.isEmpty ? w.isKeyWindow : here.contains { w.frame.contains($0) }) }
        away.forEach { $0.orderOut(nil) }
        return { [weak self] in if self?.isOn == true { away.forEach { $0.orderFrontRegardless() } } }
    }

    // MARK: Chat window

    private func toggleChat() {
        if let talk, talk.isVisible { closeChat() } else { showChat(focus: true) }
    }

    func showChat(focus: Bool) {
        guard let chat else { return }
        if talk == nil {
            let t = ChatPanel()
            t.contentView = NSHostingView(rootView: BuddyChatView(chat: chat, close: { [weak self] in self?.closeChat() }, act: { [weak self] in self?.company?.act() }, dismiss: { [weak self] in self?.company?.dismiss() }, menu: { [weak self] in self?.menu(chatOnly: true) ?? NSMenu() }, addKey: { [weak self] in self?.addKey() }, models: { [weak self] in self?.models() ?? NSMenu() }, pick: { [weak self] in self?.set(look: $0) }))
            t.onEscape = { [weak self] in self?.closeChat() }
            talk = t
        }
        chat.checkAccess(); chat.shown = true
        Task { await chat.checkHere() }
        placeChat()
        focus ? talk?.makeKeyAndOrderFront(nil) : talk?.orderFrontRegardless()
        company?.chatOpened()
    }

    private func closeChat() { talk?.orderOut(nil); chat?.shown = false; company?.chatClosed() }

    private func placeChat() {
        guard let talk, let panel else { return }
        let b = CGRect(origin: view?.home ?? panel.frame.origin, size: panel.frame.size)
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        talk.setFrameOrigin(BesidePlace.chat(talk.frame.size, buddy: b, strip: company?.stripFrame, area: area))
    }

    // MARK: Menu

    private func menu(chatOnly: Bool = false) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        guard let chat else { return m }
        func add(_ title: String, _ action: Selector, _ value: String? = nil, on: Bool = false, enabled: Bool = true, to menu: NSMenu) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.representedObject = value; i.state = on ? .on : .off; i.isEnabled = enabled
            menu.addItem(i)
        }
        let free = chat.free
        if !chatOnly { add(L("Chat", "Trò chuyện"), #selector(openChat), to: m) }
        if chat.agentOn { add(L("Give a task…", "Giao việc…"), #selector(openTask), enabled: free && chat.provider.canAct, to: m) }
        if !chatOnly || chat.agentOn { m.addItem(.separator()) }
        add(L("Change character…", "Đổi nhân vật…"), #selector(openLooks), enabled: chat.run == nil, to: m)
        if !chatOnly {
            let info = NSMenuItem(title: L("Information beside it", "Thông tin bên cạnh"), action: nil, keyEquivalent: ""); info.submenu = infoMenu(); m.addItem(info)
            let news = NSMenuItem(title: L("Reminders", "Lời nhắc"), action: nil, keyEquivalent: ""); news.submenu = newsMenu(); m.addItem(news)
            m.addItem(.separator())
        }
        let who = NSMenuItem(title: L("Model: \(chat.provider.name)", "Model: \(chat.provider.name)"), action: nil, keyEquivalent: "")
        who.submenu = models(); m.addItem(who)
        if chat.provider.needsKey {
            let keys = NSMenuItem(title: L("\(chat.provider.company) API key", "Khoá API \(chat.provider.company)"), action: nil, keyEquivalent: ""), sub = NSMenu()
            sub.autoenablesItems = false
            for n in Self.keys(for: chat.provider) { add(n, #selector(pickKey(_:)), n, on: n == chat.keyName, enabled: free, to: sub) }
            if sub.items.isEmpty == false { sub.addItem(.separator()) }
            add(L("Add a key to the Vault…", "Thêm khoá vào Két…"), #selector(newKey), to: sub)
            keys.submenu = sub
            m.addItem(keys)
        }
        m.addItem(.separator())
        if chatOnly { add(L("Clear this chat", "Xoá cuộc trò chuyện"), #selector(clearChat), enabled: free && !chat.lines.isEmpty, to: m) }
        else { add(L("Move to the corner", "Về góc màn hình"), #selector(goHome), to: m) }
        add(L("Settings…", "Cài đặt…"), #selector(settings), to: m)
        add(L("Turn the buddy off", "Tắt nhân vật"), #selector(turnOff), to: m)
        return m
    }

    private func infoMenu() -> NSMenu {
        let m = NSMenu(), items = BuddySettings.infoItems, on = BuddySettings.info
        m.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ value: String? = nil, on: Bool, enabled: Bool = true) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.representedObject = value; i.state = on ? .on : .off; i.isEnabled = enabled
            m.addItem(i)
        }
        add(L("Show", "Hiện"), #selector(flipInfo), on: on)
        m.addItem(.sectionHeader(title: L("Show up to \(InfoItem.most)", "Hiện tối đa \(InfoItem.most) mục")))
        for i in InfoItem.allCases { add(i.name, #selector(flipItem(_:)), i.rawValue, on: items.contains(i), enabled: on && (items.contains(i) ? items.count > 1 : items.count < InfoItem.most)) }
        m.addItem(.sectionHeader(title: L("Style", "Kiểu")))
        for s in InfoStyle.allCases { add(s.name, #selector(pickStyle(_:)), s.rawValue, on: s == BuddySettings.infoStyle, enabled: on) }
        return m
    }

    private func newsMenu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ value: String? = nil, on: Bool, enabled: Bool = true) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.representedObject = value; i.state = on ? .on : .off; i.isEnabled = enabled
            m.addItem(i)
        }
        add(L("Remind me", "Nhắc tôi"), #selector(flipNews), on: BuddySettings.news)
        m.addItem(.sectionHeader(title: L("About", "Nhắc về")))
        for t in NewsTopic.allCases { add(t.name, #selector(flipTopic(_:)), t.rawValue, on: BuddySettings.topics.contains(t), enabled: BuddySettings.news) }
        return m
    }

    private func models() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        for p in ChatProviders.listed(here: LocalAI.shared.names, chosen: chat?.provider.pick ?? BuddySettings.provider) {
            let i = NSMenuItem(title: p.name, action: #selector(pickProvider(_:)), keyEquivalent: "")
            i.subtitle = p.about; i.target = self; i.representedObject = p.pick; i.state = p.pick == chat?.provider.pick ? .on : .off; i.isEnabled = chat?.free ?? false
            m.addItem(i)
        }
        return m
    }

    /// Vault items named after this company, and nothing else: another company's key must not be one click away from being sent.
    static func keys(for p: ChatProvider) -> [String] {
        VaultStore.catalogSnapshot().filter { $0.kinds.contains { $0 == .apiKey || $0 == .token } }.map(\.name).filter(p.owns).sorted()
    }

    @objc private func flipInfo() { set(info: !BuddySettings.info) }
    @objc private func flipItem(_ i: NSMenuItem) {
        guard let item = (i.representedObject as? String).flatMap(InfoItem.init) else { return }
        let now = BuddySettings.infoItems
        set(infoItems: now.contains(item) ? now.filter { $0 != item } : now + [item])
    }
    @objc private func pickStyle(_ i: NSMenuItem) { if let s = (i.representedObject as? String).flatMap(InfoStyle.init) { set(infoStyle: s) } }
    @objc private func flipNews() { set(news: !BuddySettings.news) }
    @objc private func flipTopic(_ i: NSMenuItem) { if let t = (i.representedObject as? String).flatMap(NewsTopic.init) { set(topics: BuddySettings.topics.symmetricDifference([t])) } }
    @objc private func openChat() { open(.talk) }
    @objc private func openTask() { open(.task) }
    /// Each kind of talk on its own screen; what is under way stays in view.
    private func open(_ mode: BuddyChat.Mode) {
        chat?.choosing = false
        if chat?.free == true { chat?.mode = mode }
        showChat(focus: true)
    }
    @objc private func pickProvider(_ i: NSMenuItem) { if let pick = i.representedObject as? String { _ = set(model: pick) } }
    @objc private func pickKey(_ i: NSMenuItem) { chat?.choose(key: i.representedObject as? String) }
    @objc private func openLooks() { chat?.choosing = true; showChat(focus: true) }
    @objc private func newKey() { addKey() }
    @objc private func clearChat() { chat?.clear() }
    @objc private func settings() { openSettings() }
    @objc private func turnOff() { set(on: false) }
    @objc private func goHome() {
        UserDefaults.standard.removeObject(forKey: BuddyPlace.key)
        view?.land()
        panel?.setFrameOrigin(BuddyPlace.restored(nil, screens: Self.screens, size: BuddyArt.size))
        company?.place(); placeChat()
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
                "models": ChatProviders.listed(here: LocalAI.shared.names, chosen: BuddySettings.provider).map { ["id": $0.pick, "name": $0.name, "about": $0.about] }]
    }
    /// The strip's and the reminders' switches. Apart from `page`, which draws every character.
    static func extras() -> [String: Any] {
        let items = BuddySettings.infoItems, topics = BuddySettings.topics
        return ["info": BuddySettings.info, "news": BuddySettings.news, "most": InfoItem.most, "style": BuddySettings.infoStyle.rawValue,
                "items": InfoItem.allCases.map { ["id": $0.rawValue, "name": $0.name, "on": items.contains($0)] as [String: Any] },
                "styles": InfoStyle.allCases.map { ["id": $0.rawValue, "name": $0.name, "about": $0.about] },
                "topics": NewsTopic.allCases.map { ["id": $0.rawValue, "name": $0.name, "on": topics.contains($0)] as [String: Any] }]
    }
}
