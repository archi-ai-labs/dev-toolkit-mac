import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Messages between buddies: a small window beside the buddy, one conversation per Mac, words, files and reactions. The
// wire is ShareTalk ("say", "react"), the network ShareHub, the history ShareChatLog (seven days, this Mac only). Who may
// write: your own Macs on Tailscale, friends you marked, and a LAN Mac during its ten minutes once you let it. A new
// LAN Mac's messages wait in the list for your yes; nothing pops up. A message that can't go yet waits and goes by itself.

/// What the window shows. Changed only by BuddyMessages.
@MainActor final class MessagesModel: ObservableObject {
    /// One line of the list: a Mac you talked to, or one that is online now. `real`: its own name, under your nickname.
    struct Row: Identifiable, Equatable {
        var id: String, name: String, real: String?, trust: ShareTrust, route: String
        var awake: Bool, last: ShareNote?, unread: Int
    }

    @Published var log = ShareChatLog()
    /// The conversation open, nil for the list.
    @Published var current: String?
    @Published var draft = ""
    @Published var online: [ShareTarget] = []
    @Published var looking = false
    /// The bin was pressed once: the second press deletes.
    @Published var confirmForget = false
    /// The nickname being typed for the open conversation; nil when not.
    @Published var nick: String?
    /// The history's size on disk, as last saved.
    @Published var bytes: Int64 = 0
    /// The list shows conversations, or friends and who is around.
    enum Section { case chats, friends }
    @Published var section = Section.chats
    /// Looking hard for buddies around (the radar) until then.
    @Published var radarUntil: Date?
    weak var owner: BuddyMessages?

    var thread: ShareThread? { current.flatMap { log.thread($0) } }

    /// Your own Macs and the friends you marked, online first.
    var friends: [Row] {
        let nick = ShareSelf.nicknames, marked = ShareSelf.friends, known = ShareSelf.known
        var out: [Row] = []
        func add(_ id: String, _ shown: String, _ trust: ShareTrust, _ route: String, _ awake: Bool) {
            guard !out.contains(where: { $0.id == id }) else { return }
            out.append(Row(id: id, name: nick[id] ?? shown, real: nick[id] == nil ? nil : shown, trust: trust, route: route,
                           awake: awake, last: log.thread(id)?.notes.last, unread: log.thread(id)?.unread ?? 0))
        }
        for t in online where t.trust == .mine || t.id.map({ marked[$0] != nil }) == true {
            add(t.id ?? t.key, t.device ?? t.name, t.id.map { marked[$0] != nil } == true ? .friend : .mine, t.route, t.awake)
        }
        for t in log.threads where t.trusted == .mine || marked[t.id] != nil {
            add(t.id, t.shown, marked[t.id] != nil ? .friend : .mine, t.route, false)
        }
        for id in marked.keys { add(id, log.allowed[id] ?? known[id] ?? "Mac", .friend, "LAN", false) }
        return out.sorted { ($0.awake ? 0 : 1, $0.name) < ($1.awake ? 0 : 1, $1.name) }
    }

    /// Buddies on the LAN now that are not friends yet: their ten minutes are open.
    var nearby: [ShareTarget] {
        let marked = ShareSelf.friends
        return online.filter { $0.awake && $0.trust != .mine && $0.id.map { marked[$0] == nil } == true }
    }
    /// The open conversation is a LAN Mac asking to write.
    var request: ShareThread? { current.flatMap { id in log.requests.first { $0.id == id } } }

    func target(_ id: String) -> ShareTarget? { online.first { $0.id == id } }

    /// Conversations first, newest on top; then the Macs online you have not talked to; asleep ones last.
    var rows: [Row] {
        let nick = ShareSelf.nicknames
        var out = log.threads.sorted { $0.last > $1.last }.map { t in
            Row(id: t.id, name: nick[t.id] ?? t.shown, real: nick[t.id] == nil ? nil : t.shown, trust: t.trusted, route: t.route,
                awake: target(t.id)?.awake ?? false, last: t.notes.last, unread: t.unread)
        }
        for t in online where !out.contains(where: { $0.id == t.key }) {
            let shown = t.device ?? t.name
            out.append(Row(id: t.key, name: t.id.flatMap { nick[$0] } ?? shown, real: t.id.flatMap { nick[$0] } == nil ? nil : shown,
                           trust: t.trust, route: t.route, awake: t.awake, last: nil, unread: 0))
        }
        return out
    }
}

/// Takes the keyboard without making Dev Buddy the active app; Escape closes it.
final class MessagesPanel: NSPanel {
    /// The AI chat's size: the two are tabs of one window.
    static let size = ChatPanel.size
    var onEscape: () -> Void = {}
    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        title = L("Messages", "Tin nhắn")
    }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape() }
}

@MainActor final class BuddyMessages {
    private weak var company: BuddyCompany?
    private let hub: ShareHub
    weak var share: BuddyShare?
    weak var calls: BuddyCalls?
    let model = MessagesModel()
    private var window: MessagesPanel?
    private var gate = ShareChatGate()
    private var scanning: Task<Void, Never>?, rescan: Timer?, retry: Timer?, flushing = false
    /// When each Mac was last shown as a small sign beside the buddy: once a minute at most.
    private var signed: [String: Date] = [:]
    /// Where the window stands beside the buddy, for its size. Set by BuddyController.
    var spot: (CGSize) -> CGPoint? = { _ in nil }
    var onChange: () -> Void = {}
    /// The window opened: the AI chat, at the same place, steps aside.
    var onOpen: () -> Void = {}

    init(company: BuddyCompany, hub: ShareHub) {
        self.company = company; self.hub = hub
        model.owner = self
        model.log = ShareChatLog.load()
        // What was on its way when Dev Buddy quit waits again.
        for t in model.log.threads.indices { for n in model.log.threads[t].notes.indices where model.log.threads[t].notes[n].state == .sending {
            model.log.threads[t].notes[n].state = .queued
        } }
        model.bytes = ShareChatLog.size()
        // Messages waiting to go are tried every 30 seconds; nothing is done while none wait.
        retry = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.flush() } }
    }

    var unread: Int { model.log.unread + model.log.requests.count }
    /// A LAN Mac waits for your yes.
    var asking: Bool { !model.log.requests.isEmpty }
    var visible: Bool { window?.isVisible == true }

    func stop() {
        scanning?.cancel(); rescan?.invalidate(); retry?.invalidate()
        save()
        window?.close(); window = nil
    }

    // MARK: The window

    /// Opens the list, or one conversation. `focus`: takes the keyboard, for typing at once.
    func open(_ thread: String? = nil, focus: Bool = true) {
        if window == nil {
            let w = MessagesPanel()
            w.contentView = ChatHost(rootView: MessagesView(m: model))
            w.onEscape = { [weak self] in self?.close() }
            window = w
        }
        window?.appearance = BuddyTheme.now.appearance
        model.log.prune()
        if let thread { pick(thread) }
        place()
        onOpen()
        focus ? window?.makeKeyAndOrderFront(nil) : window?.orderFrontRegardless()
        look()
        // Who is online changes: looked at again every 20 seconds while the window is open.
        rescan?.invalidate()
        rescan = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    func close() {
        rescan?.invalidate(); rescan = nil; scanning?.cancel(); scanning = nil
        model.confirmForget = false; model.nick = nil; model.radarUntil = nil
        window?.orderOut(nil)
    }

    func toggle() { visible ? close() : open() }

    func place() {
        guard let w = window, let o = spot(w.frame.size) else { return }
        w.setFrameOrigin(o)
    }

    /// Looks for the Macs that can be written to now; what waits for one found awake goes.
    func look() {
        guard scanning == nil else { return }
        model.looking = true
        scanning = Task { [weak self, hub] in
            let found = await hub.scan()
            guard let self else { return }
            self.scanning = nil
            self.model.looking = false
            guard !Task.isCancelled, self.model.radarUntil == nil else { return }
            self.model.online = found
            self.flush()
        }
    }

    func pick(_ id: String?) {
        model.current = id
        model.confirmForget = false; model.nick = nil
        if let id { model.log.read(id); save(); onChange() }
    }

    // MARK: Writing

    /// The draft goes to the open conversation. It shows at once; one that can't reach the Mac waits and goes later.
    func sendDraft() {
        let text = ShareText.clean(model.draft)
        guard !text.isEmpty, let id = model.current, model.request == nil, let peer = peer(id) else { return }
        model.draft = ""
        let note = ShareNote(mine: true, at: Date(), text: text, state: .sending)
        model.log.add(note, with: peer)
        save()
        Task { await deliver(note, to: id) }
    }

    /// One message to its Mac. Sent; held there for its person's yes; waiting here (can't reach it); or refused.
    private func deliver(_ note: ShareNote, to id: String) async {
        guard let text = note.text, let name = peer(id).map({ ShareSelf.label($0.id, $0.name, device: $0.device) }) else { return }
        guard let to = reach(id) else { return set(note.id, in: id, .queued, why: Self.away(name)) }
        do {
            let shown = try await hub.tell(to, text, id: note.id.uuidString)
            set(note.id, in: id, shown ? .sent : .held, why: nil)
        } catch {
            switch error as? ShareError {
            case .declined, .refused, .garbled: set(note.id, in: id, .failed, why: Self.why(error, name))
            default: set(note.id, in: id, .queued, why: Self.away(name))
            }
        }
    }

    private func set(_ note: UUID, in thread: String, _ state: ShareNote.State, why: String?) {
        model.log.update(note, in: thread) { $0.state = state; $0.why = why }
        save()
    }

    /// What waits goes, oldest first; a Mac that can't be reached is left for the next try.
    func flush() {
        let waiting = model.log.queued
        guard !flushing, !waiting.isEmpty else { return }
        flushing = true
        Task {
            var stuck = Set<String>()
            for (thread, note) in waiting where !stuck.contains(thread) {
                model.log.update(note.id, in: thread) { $0.state = .sending }
                await deliver(note, to: thread)
                if model.log.thread(thread)?.notes.first(where: { $0.id == note.id })?.state == .queued { stuck.insert(thread) }
            }
            flushing = false
        }
    }

    /// A message that did not go, tried again now.
    func again(_ note: ShareNote) {
        guard let id = model.current, note.mine, note.state == .failed || note.state == .queued else { return }
        model.log.update(note.id, in: id) { $0.state = .sending; $0.why = nil }
        Task { await deliver(note, to: id) }
    }

    /// The Mac of a conversation, as the log or the last look knows it.
    func peer(_ id: String) -> SharePeer? {
        if let t = model.log.thread(id) { return SharePeer(id: t.id, name: t.name, trust: t.trusted, route: t.route, host: t.host, device: t.device) }
        if let p = model.target(id)?.peer { return p }
        // A friend you have not talked to yet, not around now: known by its key and the address it last had.
        return ShareSelf.friends[id].map { SharePeer(id: id, name: model.log.allowed[id] ?? ShareSelf.known[id] ?? "Mac", trust: .friend, host: $0) }
    }

    /// Where to reach it: as found by the last look, else at the address it last wrote from.
    func reach(_ id: String) -> ShareTarget? {
        if let t = model.target(id), t.awake { return t }
        guard let p = peer(id) else { return nil }
        return ShareHub.target(id: p.id, name: p.name, trust: p.trust, route: p.route, host: ShareSelf.friends[id] ?? p.host)
    }

    /// The paperclip: a file or folder for the open conversation, through the share sheet (time first, then a yes there).
    func attach() {
        guard let id = model.current else { return }
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true; p.canChooseDirectories = true; p.canChooseFiles = true
        p.prompt = L("Send", "Gửi")
        let name = peer(id).map { ShareSelf.label($0.id, $0.name, device: $0.device) } ?? ""
        p.message = L("Send to \(name)", "Gửi sang \(name)")
        NSApp.activate()
        p.begin { [weak self] r in
            MainActor.assumeIsolated {
                guard r == .OK, !p.urls.isEmpty else { return }
                self?.drop(p.urls)
            }
        }
    }

    /// Files dropped on the window, or picked: they go to the open conversation's Mac.
    func drop(_ urls: [URL]) {
        guard let id = model.current, let share else { return }
        guard let to = reach(id) else { return say(L("Can't send", "Chưa gửi được"), Self.away(peer(id)?.name ?? "")) }
        share.send(urls, to: to)
    }

    /// The smiley: macOS's own emoji picker, for the message being typed.
    func emoji() { NSApp.orderFrontCharacterPalette(nil) }

    /// A file went or came: a line in the conversation with that Mac.
    func file(_ name: String, size: Int64, with p: SharePeer, mine: Bool, ok: Bool, why: String? = nil) {
        let viewing = visible && model.current == p.id
        model.log.add(ShareNote(mine: mine, at: Date(), file: name, size: size, state: mine ? (ok ? .sent : .failed) : .received, why: why),
                      with: p, unread: !mine && !viewing)
        save(); onChange()
    }

    /// A ping or a call: a line in the conversation. One from the other side counts as unread until you look, unless you
    /// answered it yourself (`seen`).
    func event(_ e: ShareNote.Event, with p: SharePeer, mine: Bool, ok: Bool, why: String? = nil, secs: Double? = nil, seen: Bool = false) {
        model.log.add(ShareNote(mine: mine, at: Date(), event: e, secs: secs, state: mine ? (ok ? .sent : .failed) : .received, why: why),
                      with: p, unread: !mine && !seen && e != .call && !viewing(p.id))
        save(); onChange()
    }
    /// The conversation is on screen.
    func viewing(_ id: String) -> Bool { visible && model.current == id }
    /// Where the window stands, while it is up.
    var frame: CGRect? { visible ? window?.frame : nil }

    /// Pings and calls are for your own Macs and trusted friends.
    func canCall(_ id: String) -> Bool { ShareTalk.validID(id) != nil && (peer(id)?.trust == .mine || ShareSelf.friends[id] != nil) }

    func forget() {
        guard let id = model.current else { return }
        if !model.confirmForget { model.confirmForget = true; return }
        model.log.forget(id)
        model.confirmForget = false
        model.current = nil
        save(); onChange()
    }

    // MARK: Reactions, friends, nicknames

    /// Your reaction to one of their messages; the same one again takes it back. Shown at once, put back if it can't go.
    func react(_ note: ShareNote, _ emoji: String) {
        guard let id = model.current, !note.mine, note.text != nil, ShareText.reactions.contains(emoji) else { return }
        let before = note.react, now = before == emoji ? "" : emoji
        model.log.react(note.id, in: id, now); save()
        guard let to = reach(id) else { return unreact(note, id, before) }
        Task { [hub] in
            do { try await hub.react(to, to: note.id.uuidString, now) } catch { unreact(note, id, before) }
        }
    }

    private func unreact(_ note: ShareNote, _ id: String, _ before: String?) {
        model.log.react(note.id, in: id, before ?? ""); save()
        company?.sign(L("Reaction not sent", "Chưa gửi được cảm xúc"), icon: "exclamationmark.circle") {}
    }

    /// Whether a Mac can be made a friend: on the LAN, not one of your own (those are trusted already).
    func canBefriend(_ id: String) -> Bool {
        if let t = model.log.thread(id) { return t.trusted != .mine && t.route == "LAN" }
        if let t = model.target(id) { return t.trust != .mine && t.route == "LAN" }
        return ShareSelf.friends[id] != nil
    }

    /// Marks a Mac as a trusted friend, or not. A friend may write while the LAN is shut; its files are still asked about.
    /// Its address is only where to knock: the key that answers must be its key.
    func befriend(_ id: String, _ on: Bool) {
        guard canBefriend(id) else { return }
        let t = model.log.thread(id), o = model.target(id)
        var f = ShareSelf.friends
        if on {
            f[id] = f[id] ?? [t?.host, o?.host].compactMap { $0 }.first { !$0.isEmpty } ?? ""
            model.log.allowed[id] = t?.name ?? o?.name ?? model.log.allowed[id] ?? "Mac"
        } else { f[id] = nil }
        ShareSelf.friends = f
        let trust: ShareTrust = on ? .friend : ShareSelf.known[id] != nil ? .known : .stranger
        if let i = model.log.threads.firstIndex(where: { $0.id == id }) { model.log.threads[i].trust = trust.rawValue }
        if let i = model.online.firstIndex(where: { $0.id == id }) { model.online[i].trust = trust }
        save(); hub.refresh(); onChange()
        model.objectWillChange.send()
    }

    /// The radar: this Mac shows itself on the LAN for ten minutes (so the others see it too) and looks hard for ten
    /// seconds, Tailscale and LAN, keeping everyone it finds.
    func radar() {
        guard model.radarUntil == nil else { return }
        share?.set(lan: true)
        let until = Date().addingTimeInterval(10)
        model.radarUntil = until
        scanning?.cancel(); scanning = nil
        Task { [weak self, hub] in
            while Date() < until {
                let found = await hub.scan(within: 2)
                guard let self, self.model.radarUntil == until else { return }
                for t in found {
                    if let i = self.model.online.firstIndex(where: { $0.key == t.key }) { self.model.online[i] = t } else { self.model.online.append(t) }
                }
            }
            self?.model.radarUntil = nil
            self?.flush()
        }
    }

    /// The nickname typed for the open conversation's Mac; empty takes it away. This Mac only.
    func rename() {
        guard let id = model.current, let typed = model.nick else { return }
        var n = ShareSelf.nicknames
        n[id] = ShareSelf.nickname(typed)
        ShareSelf.nicknames = n
        model.nick = nil
        model.objectWillChange.send(); onChange()
    }

    // MARK: Reading

    /// A message from a Mac that was let in. Your own Macs, friends and Macs you let write go straight in; a new LAN
    /// Mac's messages wait in the list for your yes (one told no is turned down for ten minutes). Thirty a minute at most.
    func incoming(_ text: String, id: String?, _ p: SharePeer) async -> ShareTalk.Heard {
        let now = Date().timeIntervalSince1970
        guard gate.take(p.id, now: now) else { return .refused }
        let note = ShareNote(id: id.flatMap(UUID.init(uuidString:)) ?? UUID(), mine: false, at: Date(), text: text, state: .received)
        if model.log.has(note.id, in: p.id) { return .taken }
        if p.trust == .mine || p.trust == .friend || model.log.allowed[p.id] != nil {
            // It writes to you, so what you sent it while you waited for its yes is shown there now.
            if let i = model.log.threads.firstIndex(where: { $0.id == p.id }) {
                for j in model.log.threads[i].notes.indices where model.log.threads[i].notes[j].state == .held { model.log.threads[i].notes[j].state = .sent }
            }
            let viewing = visible && model.current == p.id
            model.log.add(note, with: p, unread: !viewing)
            save(); onChange()
            if !viewing { sign(p, text) }
            return .taken
        }
        guard !gate.shut(p.id, now: now), model.log.hold(note, from: p) else { return .refused }
        save(); onChange()
        sign(p, L("wants to message you", "muốn nhắn tin với bạn"))
        return .waiting
    }

    /// Their reaction to one of your messages: only from a Mac that may write here, only on a message it has.
    func reacted(_ ref: String, _ emoji: String, _ p: SharePeer) async -> Bool {
        guard gate.take(p.id, now: Date().timeIntervalSince1970), let u = UUID(uuidString: ref),
              p.trust == .mine || p.trust == .friend || model.log.allowed[p.id] != nil,
              model.log.thread(p.id)?.notes.first(where: { $0.id == u })?.mine == true else { return false }
        model.log.react(u, in: p.id, emoji)
        save()
        if !emoji.isEmpty, !(visible && model.current == p.id) { sign(p, emoji) }
        return true
    }

    /// Your answer to a LAN Mac asking to write: yes shows what it said; no drops it and it can't ask for ten minutes.
    func allow(_ yes: Bool) {
        guard let r = model.request else { return }
        if yes { model.log.admit(r.id) } else { model.log.drop(r.id); gate.refuse(r.id, now: Date().timeIntervalSince1970) }
        save(); onChange()
        pick(yes ? r.id : nil)
    }

    /// The window is shut or on another conversation: a small sign beside the buddy for a few seconds, no window, no
    /// sound; once a minute at most for each Mac. The menu keeps the count.
    private func sign(_ p: SharePeer, _ text: String) {
        if let last = signed[p.id], Date().timeIntervalSince(last) < 60 { return }
        signed[p.id] = Date()
        let name = ShareSelf.label(p.id, p.name, device: p.device)
        company?.sign(name + ": " + String(text.replacingOccurrences(of: "\n", with: " ").prefix(40)), icon: "bubble.left.fill") { [weak self] in self?.open(p.id) }
    }

    private func say(_ title: String, _ detail: String) {
        company?.answer(BuddyNotice(topic: nil, title: title, detail: detail, button: "", place: .none, cue: .dropped))
    }

    private func save() { try? model.log.save(); model.bytes = ShareChatLog.size() }

    private static func away(_ name: String) -> String {
        L("Waiting: \(name) can't be reached now. It goes by itself once it can.",
          "Đang chờ: chưa kết nối được \(name). Tin sẽ tự gửi khi kết nối được.")
    }

    private static func why(_ e: Error, _ name: String) -> String {
        switch e as? ShareError {
        case .declined: L("\(name) did not take messages from this Mac.", "\(name) không nhận tin nhắn từ máy này.")
        case .refused: L("Another Mac answered in place of \(name), so nothing was sent.", "Một máy khác trả lời thay cho \(name) nên không gửi gì.")
        case .garbled: L("\(name) has an older Dev Buddy without messages.", "Dev Buddy bên \(name) là bản cũ, chưa có tin nhắn.")
        default: away(name)
        }
    }
}

// MARK: The view

struct MessagesView: View {
    @ObservedObject var m: MessagesModel
    @FocusState private var typing: Bool
    @FocusState private var naming: Bool
    @State private var dropping = false
    /// The message under the pointer: its reactions show. `onStrip`: the pointer is on the reactions themselves.
    @State private var over: UUID?
    @State private var onStrip = false

    var body: some View {
        VStack(spacing: 0) {
            TabsBar(now: .messages) { m.owner?.close() }
            header
            Rectangle().fill(Tone.line).frame(height: 1)
            if let r = m.request { request(r) }
            else if m.current != nil { conversation } else { list }
        }
        .frame(width: MessagesPanel.size.width, height: MessagesPanel.size.height)
        .font(.system(size: 13))
        .foregroundStyle(Tone.ink)
        .buddyHints()
        .buddySurface(radius: BuddyTheme.now.inner)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Messages", "Tin nhắn"))
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            if let t = m.request ?? m.thread ?? m.current.flatMap({ id in m.target(id).map { ShareThread(id: id, name: $0.name, device: $0.device, trust: $0.trust.rawValue, route: $0.route) } }) {
                let nick = ShareSelf.nicknames[t.id]
                IconButton("chevron.left", L("All conversations", "Mọi cuộc trò chuyện")) { m.owner?.pick(nil) }
                ShieldIcon(trust: t.trusted, size: 16).hint(ShareSheetView.shieldHint(t.trusted))
                VStack(alignment: .leading, spacing: 0) {
                    Text(nick ?? (t.trusted == .mine ? t.shown : "“\(t.shown)”")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        .hint(nick != nil ? L("Your nickname for it; its own name is below", "Nickname bạn đặt; tên thật ở dưới") : t.trusted == .mine ? L("Name from Tailscale", "Tên theo Tailscale") : L("Name it gave itself; anyone can pick any name", "Tên máy đó tự đặt; ai cũng đặt được"))
                    HStack(spacing: 4) {
                        routeIcon(t.route)
                        if let nick, nick != t.shown { Text(t.shown).font(.system(size: 11)).foregroundStyle(Tone.quiet).lineLimit(1) }
                        else { Text(ShareSheetView.trustWords(t.trusted)).font(.system(size: 11)).foregroundStyle(Tone.quiet) }
                        if t.trusted != .mine { Text("· " + ShareSheetView.code(t.id)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Tone.quiet).hint(L("Its code, from its key: ask the sender to read theirs", "Mã của máy, lấy từ khoá: hỏi người gửi để đối chiếu")) }
                    }
                }
                Spacer(minLength: 0)
                if m.request == nil {
                    if m.owner?.canCall(t.id) == true { reachOut(t.id) }
                    more(t)
                }
            } else {
                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                Text(L("Messages", "Tin nhắn")).font(.system(size: 14, weight: .semibold))
                    .hint(L("Talk with other Dev Buddies: your Macs on Tailscale, and LAN Macs while their 10 minutes are open", "Nhắn với các Dev Buddy khác: máy của bạn qua Tailscale, và máy LAN khi đang mở 10 phút"))
                Spacer(minLength: 0)
                if m.looking { ProgressView().controlSize(.small).accessibilityLabel(L("Looking for Macs", "Đang tìm máy")) }
                else { IconButton("arrow.clockwise", L("Look for Macs again", "Tìm lại máy")) { m.owner?.look() } }
            }
        }
        .padding(.leading, 8).padding(.trailing, 6).frame(minHeight: 48)
    }

    /// Ping and call, side by side, wherever a friend is shown.
    @ViewBuilder private func reachOut(_ id: String) -> some View {
        IconButton("hand.wave", L("Ping: their buddy looks up and sounds once", "Ping: buddy bên kia ngẩng lên và kêu một tiếng")) { m.owner?.calls?.ping(id) }
        IconButton("phone", L("Voice call", "Gọi thoại")) { m.owner?.calls?.dial(id) }
    }

    /// The conversation's own menu: a nickname, friend or not, delete.
    private func more(_ t: ShareThread) -> some View {
        Menu {
            Button { m.nick = ShareSelf.nicknames[t.id] ?? "" } label: { Label(L("Nickname…", "Đặt nickname…"), systemImage: "pencil") }
            if m.owner?.canBefriend(t.id) == true {
                Toggle(isOn: Binding(get: { ShareSelf.friends[t.id] != nil }, set: { m.owner?.befriend(t.id, $0) })) {
                    Label(L("Trusted friend", "Bạn tin cậy"), systemImage: "heart")
                }
            }
            if m.log.thread(t.id) != nil {
                Divider()
                Button(role: .destructive) { m.owner?.forget() } label: { Label(L("Delete conversation", "Xoá cuộc trò chuyện"), systemImage: "trash") }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.quiet)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .hint(L("Nickname, trusted friend, delete", "Nickname, bạn tin cậy, xoá")).accessibilityLabel(L("More", "Thêm"))
    }

    @ViewBuilder private func routeIcon(_ route: String) -> some View {
        if route == "Tailscale" { TailscaleIcon(size: 10).hint("Tailscale") } else { ShareGlyph(kind: .lan, size: 10).hint(L("LAN", "Mạng LAN")) }
    }

    // MARK: The list

    private var list: some View {
        VStack(spacing: 0) {
            sections
            if m.section == .chats { listBody } else { friendsBody }
            Rectangle().fill(Tone.line).frame(height: 1)
            HStack(spacing: 6) {
                Image(systemName: "internaldrive").font(.system(size: 11)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                Text(ByteCountFormatter.string(fromByteCount: m.bytes, countStyle: .file) + " · " + L("kept 7 days", "lưu 7 ngày"))
                    .font(.system(size: 11)).foregroundStyle(Tone.quiet).monospacedDigit()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(minHeight: 28)
            .hint(L("What the message history takes on this Mac; older than 7 days goes by itself", "Dung lượng lịch sử tin nhắn trên máy này; quá 7 ngày tự xoá"))
        }
    }

    /// Conversations, or friends and who is around.
    private var sections: some View {
        HStack(spacing: 2) {
            sectionButton(.chats, L("Conversations", "Trò chuyện"), unread: m.log.unread + m.log.requests.count)
            sectionButton(.friends, L("Friends", "Bạn bè"), unread: 0)
        }
        .padding(2).background(Tone.pill, in: Capsule())
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    private func sectionButton(_ sec: MessagesModel.Section, _ title: String, unread: Int) -> some View {
        let on = m.section == sec
        return Button { m.section = sec; if sec == .friends { m.owner?.look() } } label: {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 12, weight: on ? .semibold : .medium))
                if unread > 0 { Text("\(unread)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Tone.quiet) }
            }
            .foregroundStyle(on ? Tone.ink : Tone.quiet)
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(on ? Tone.solid : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }

    // MARK: Friends and who is around

    private var friendsBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if m.radarUntil != nil { RadarView(found: m.nearby.count + m.friends.filter(\.awake).count).padding(.bottom, 6) }
                heading(L("Friends", "Bạn bè"), L("Your Macs on Tailscale, and LAN Macs you marked as trusted friends", "Máy của bạn qua Tailscale và máy LAN bạn đánh dấu tin cậy"))
                if m.friends.isEmpty {
                    Text(L("No friend yet. Find buddies around, then ♡ the ones you trust.", "Chưa có bạn. Tìm buddy quanh đây rồi bấm ♡ để thêm bạn tin cậy."))
                        .font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.horizontal, 8).padding(.vertical, 6)
                }
                ForEach(m.friends) { friendRow($0) }
                HStack {
                    heading(L("Around", "Quanh đây"), L("LAN buddies with their 10 minutes open; looked at again every 20 seconds", "Buddy trong LAN đang mở 10 phút; tự làm mới mỗi 20 giây"))
                    Spacer(minLength: 0)
                    Button { m.owner?.radar() } label: {
                        Label(m.radarUntil == nil ? L("Find buddies", "Tìm buddy gần đây") : L("Looking…", "Đang tìm…"), systemImage: "dot.radiowaves.left.and.right")
                            .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10).frame(minHeight: 26)
                            .background(Tone.pill, in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).disabled(m.radarUntil != nil)
                    .hint(L("Shows this Mac on the LAN for 10 minutes and looks for 10 seconds", "Cho máy này hiện trên LAN 10 phút và tìm trong 10 giây"))
                }
                .padding(.top, 10).padding(.trailing, 4)
                if m.nearby.isEmpty {
                    Text(m.looking || m.radarUntil != nil ? L("Looking…", "Đang tìm…") : L("Nobody around. A Mac shows here while it opens its 10 minutes.", "Chưa thấy ai. Máy khác hiện ở đây khi nó mở LAN 10 phút."))
                        .font(.system(size: 12)).foregroundStyle(Tone.quiet).padding(.horizontal, 8).padding(.vertical, 6)
                }
                ForEach(m.nearby, id: \.key) { nearbyRow($0) }
            }
            .padding(6)
        }
    }

    private func heading(_ title: String, _ hint: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(Tone.quiet)
            .padding(.horizontal, 8).padding(.top, 4).hint(hint).accessibilityAddTraits(.isHeader)
    }

    private func friendRow(_ r: MessagesModel.Row) -> some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                ShieldIcon(trust: r.trust, size: 22)
                Circle().fill(r.awake ? Tone.ok : Tone.pill).frame(width: 7, height: 7).overlay(Circle().stroke(Tone.surface, lineWidth: 1.5))
            }
            .hint(r.awake ? L("Online now", "Đang trực tuyến") : L("Not reachable now", "Hiện chưa kết nối được"))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(r.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if let real = r.real, real != r.name { Text(real).font(.system(size: 11)).foregroundStyle(Tone.quiet).lineLimit(1) }
                }
                HStack(spacing: 4) {
                    routeIcon(r.route)
                    Text(ShareSheetView.trustWords(r.trust)).font(.system(size: 11)).foregroundStyle(Tone.quiet)
                    if r.trust != .mine, ShareTalk.validID(r.id) != nil { Text("· " + ShareSheetView.code(r.id)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Tone.quiet) }
                }
            }
            Spacer(minLength: 0)
            if ShareTalk.validID(r.id) != nil {
                IconButton("bubble.left", L("Message", "Nhắn tin")) { m.owner?.pick(r.id) }
                reachOut(r.id)
                if r.trust == .friend {
                    IconButton("heart.slash", L("No longer a trusted friend", "Bỏ bạn tin cậy")) { m.owner?.befriend(r.id, false) }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .accessibilityElement(children: .contain).accessibilityLabel(r.name)
    }

    private func nearbyRow(_ t: ShareTarget) -> some View {
        let id = t.id ?? t.key
        return HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                ShieldIcon(trust: t.trust, size: 22)
                Circle().fill(Tone.ok).frame(width: 7, height: 7).overlay(Circle().stroke(Tone.surface, lineWidth: 1.5))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(ShareSelf.label(t.id, t.name, device: t.device)).font(.system(size: 13, weight: .medium)).lineLimit(1)
                HStack(spacing: 4) {
                    routeIcon(t.route)
                    Text(ShareSheetView.trustWords(t.trust)).font(.system(size: 11)).foregroundStyle(Tone.quiet)
                    Text("· " + ShareSheetView.code(id)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Tone.quiet)
                        .hint(L("Its code, from its key: ask its owner to read theirs before you trust it", "Mã của máy, lấy từ khoá: hỏi chủ máy đọc mã trước khi tin cậy"))
                }
            }
            Spacer(minLength: 0)
            IconButton("bubble.left", L("Message", "Nhắn tin")) { m.owner?.pick(id) }
            IconButton("heart", L("Add as trusted friend — check its code first", "Thêm bạn tin cậy — đối chiếu mã trước")) { m.owner?.befriend(id, true) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .accessibilityElement(children: .contain).accessibilityLabel(ShareSelf.label(t.id, t.name, device: t.device))
    }

    private var listBody: some View {
        Group {
            if m.rows.isEmpty && m.log.requests.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: m.looking ? "antenna.radiowaves.left.and.right" : "desktopcomputer.trianglebadge.exclamationmark")
                        .font(.system(size: 28)).foregroundStyle(Tone.quiet).accessibilityHidden(true)
                    Text(m.looking ? L("Looking…", "Đang tìm…") : L("No other buddy yet", "Chưa thấy buddy nào"))
                        .font(.system(size: 13, weight: .semibold))
                    if !m.looking {
                        HStack(spacing: 12) {
                            IconFact(icon: TailscaleIcon(size: 12), text: L("Your Macs", "Máy của bạn"))
                                .hint(L("Open Dev Buddy on another Mac signed in to the same Tailscale", "Mở Dev Buddy trên máy khác cùng tài khoản Tailscale"))
                            IconFact(icon: ShareGlyph(kind: .lan, size: 12), text: L("LAN · 10 min", "LAN · 10 phút"))
                                .hint(L("A Mac on this network shows up while it opens its 10 minutes", "Máy cùng mạng hiện ra khi nó mở 10 phút"))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(m.log.requests) { requestRow($0) }
                        ForEach(m.rows) { row($0) }
                    }
                    .padding(6)
                }
            }
        }
    }

    private func row(_ r: MessagesModel.Row) -> some View {
        Button { m.owner?.pick(r.id) } label: {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    ShieldIcon(trust: r.trust, size: 22)
                    Circle().fill(r.awake ? Tone.ok : Tone.pill).frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Tone.surface, lineWidth: 1.5))
                }
                .hint(r.awake ? L("Online now", "Đang trực tuyến") : L("Not reachable now", "Hiện chưa kết nối được"))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(r.name).font(.system(size: 13, weight: r.unread > 0 ? .semibold : .medium)).lineLimit(1)
                        if let real = r.real, real != r.name { Text(real).font(.system(size: 11)).foregroundStyle(Tone.quiet).lineLimit(1) }
                    }
                    HStack(spacing: 4) {
                        routeIcon(r.route)
                        Text(preview(r)).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    if let at = r.last?.at { Text(Self.when(at)).font(.system(size: 11)).foregroundStyle(Tone.quiet).monospacedDigit() }
                    if r.unread > 0 {
                        Text("\(r.unread)").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.onFill)
                            .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18).background(Tone.fill, in: Capsule())
                            .accessibilityLabel(L("\(r.unread) unread", "\(r.unread) chưa đọc"))
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(r.name)
    }

    /// A LAN Mac that wrote before you let it: on top, until you answer.
    private func requestRow(_ t: ShareThread) -> some View {
        Button { m.owner?.pick(t.id) } label: {
            HStack(spacing: 10) {
                ShieldIcon(trust: t.trusted, size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("“\(ShareSelf.label(t.id, t.name))”").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: "hourglass").font(.system(size: 10)).foregroundStyle(Tone.warn).accessibilityHidden(true)
                        Text(L("Wants to message you", "Muốn nhắn tin với bạn")).font(.system(size: 12)).foregroundStyle(Tone.quiet).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Text("\(t.notes.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.onFill)
                    .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18).background(Tone.warn, in: Capsule())
                    .accessibilityLabel(L("\(t.notes.count) waiting", "\(t.notes.count) tin đang chờ"))
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle())
        .hint(L("Its messages wait here until you answer; nothing was shown yet", "Tin của máy này chờ ở đây tới khi bạn trả lời"))
    }

    private func preview(_ r: MessagesModel.Row) -> String {
        guard let n = r.last else { return r.awake ? L("Online · say hello", "Đang mở · nhắn thử") : L("Buddy off", "Buddy đang tắt") }
        if n.event != nil { return Self.words(n) }
        let who = n.mine ? L("You: ", "Bạn: ") : ""
        if let f = n.file { return who + "📎 " + f }
        if n.state == .queued { return "🕓 " + (n.text ?? "") }
        return who + (n.text ?? "").replacingOccurrences(of: "\n", with: " ")
    }

    static func when(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "dd/MM"
        return f.string(from: d)
    }

    // MARK: A conversation

    private var conversation: some View {
        VStack(spacing: 0) {
            if m.confirmForget {
                HStack(spacing: 8) {
                    Image(systemName: "trash").foregroundStyle(Tone.warn).accessibilityHidden(true)
                    Text(L("Delete this conversation on this Mac?", "Xoá cuộc trò chuyện này trên máy này?")).font(.system(size: 12)).lineLimit(2)
                    Spacer(minLength: 0)
                    Choice(L("Keep", "Giữ"), raised: true) { m.confirmForget = false }
                    Choice(L("Delete", "Xoá"), main: true) { m.owner?.forget() }
                }
                .padding(.horizontal, 10).padding(.vertical, 8).background(Tone.pill.opacity(0.6))
            }
            if let typed = m.nick {
                HStack(spacing: 8) {
                    Image(systemName: "pencil").foregroundStyle(Tone.quiet).accessibilityHidden(true)
                    TextField(L("Nickname", "Nickname"), text: Binding(get: { typed }, set: { m.nick = $0 }))
                        .textFieldStyle(.plain).focused($naming).onSubmit { m.owner?.rename() }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Tone.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityLabel(L("Nickname, on this Mac only", "Nickname, chỉ trên máy này"))
                    Choice(L("Cancel", "Huỷ"), raised: true) { m.nick = nil }
                    Choice(L("Save", "Lưu"), main: true) { m.owner?.rename() }
                }
                .padding(.horizontal, 10).padding(.vertical, 8).background(Tone.pill.opacity(0.6))
                .hint(L("Only you see it; empty goes back to its own name", "Chỉ bạn thấy; để trống là về tên thật"))
                .onAppear { naming = true }
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if (m.thread?.notes ?? []).isEmpty {
                            Text(L("Messages stay on this Mac for 7 days. Drop a file here to send it.", "Tin nhắn lưu trên máy này 7 ngày. Thả file vào đây để gửi."))
                                .font(.system(size: 12)).foregroundStyle(Tone.quiet).multilineTextAlignment(.center).padding(.top, 40).padding(.horizontal, 24)
                        }
                        ForEach(m.thread?.notes ?? []) { n in line(n).id(n.id).zIndex(over == n.id ? 1 : 0) }
                    }
                    .padding(10)
                }
                .onChange(of: m.thread?.notes.count) { _, _ in if let last = m.thread?.notes.last { withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo(last.id, anchor: .bottom) } } }
                .onAppear { if let last = m.thread?.notes.last { reader.scrollTo(last.id, anchor: .bottom) } }
            }
            .overlay {
                if dropping {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Tone.fill, style: StrokeStyle(lineWidth: 2, dash: [6, 4])).padding(6)
                        .overlay(Label(L("Send to this Mac", "Gửi sang máy này"), systemImage: "arrow.up.doc").font(.system(size: 13, weight: .semibold)))
                        .background(Tone.surface.opacity(0.85)).allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropping) { items in
                for i in items {
                    _ = i.loadObject(ofClass: URL.self) { u, _ in
                        guard let u, u.isFileURL else { return }
                        Task { @MainActor in m.owner?.drop([u]) }
                    }
                }
                return true
            }
            composer
        }
        .onAppear { typing = true }
    }

    @ViewBuilder private func line(_ n: ShareNote) -> some View { if n.event != nil { mark(n) } else { bubble(n) } }

    /// What a ping or a call was, in a few words.
    static func words(_ n: ShareNote) -> String {
        let what: String = switch n.event {
        case .ping: n.mine ? L("You pinged", "Bạn đã ping") : L("Pinged you", "Đã ping bạn")
        case .call: L("Call", "Cuộc gọi") + " · " + CallWords.clock(n.secs ?? 0)
        case .missed: n.mine ? L("You called", "Bạn đã gọi") : L("Missed call", "Cuộc gọi nhỡ")
        case .declined: L("You declined a call", "Bạn đã từ chối cuộc gọi")
        case nil: ""
        }
        return n.state == .failed ? n.why ?? what : n.why.map { what + " · " + $0 } ?? what
    }

    /// A ping or a call in the conversation: a quiet line in the middle, orange when it did not get through or was missed.
    private func mark(_ n: ShareNote) -> some View {
        let missed = n.state == .failed || (n.event == .missed && !n.mine)
        let icon = switch n.event {
        case .ping: n.state == .failed ? "exclamationmark.circle" : "hand.wave"
        case .call: n.mine ? "phone.arrow.up.right" : "phone.arrow.down.left"
        default: n.mine ? "phone.arrow.up.right" : "phone.down"
        }
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(missed ? Tone.warn : Tone.quiet).accessibilityHidden(true)
            Text(Self.words(n)).font(.system(size: 12)).foregroundStyle(Tone.quiet).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Text(Self.when(n.at)).font(.system(size: 11)).foregroundStyle(Tone.quiet).monospacedDigit()
        }
        .padding(.horizontal, 24).padding(.vertical, 3).frame(maxWidth: .infinity)
        .hint(Self.stamp(n.at))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func bubble(_ n: ShareNote) -> some View {
        HStack(alignment: .bottom, spacing: 4) {
            if n.mine { Spacer(minLength: 40); state(n) }
            Group {
                if let f = n.file {
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: (f as NSString).pathExtension) ?? .data))
                            .resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f).lineLimit(1).truncationMode(.middle)
                            Text(ByteCountFormatter.string(fromByteCount: n.size ?? 0, countStyle: .file) + (n.mine ? "" : " · Downloads"))
                                .font(.system(size: 11)).opacity(0.75)
                        }
                    }
                } else {
                    Text(n.text ?? "").textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            .modifier(BubbleLook(mine: n.mine, big: n.file == nil && ShareText.onlyEmoji(n.text ?? "")))
            .opacity(n.state == .sending || n.state == .queued ? 0.7 : 1)
            .overlay(alignment: n.mine ? .bottomLeading : .bottomTrailing) {
                if let r = n.react {
                    Text(r).font(.system(size: 13)).padding(.horizontal, 4).frame(minHeight: 20)
                        .background(Tone.solid, in: Capsule()).overlay(Capsule().stroke(Tone.line, lineWidth: 1))
                        .offset(x: n.mine ? -8 : 8, y: 10)
                        .accessibilityLabel(L("Reaction ", "Cảm xúc ") + r)
                }
            }
            .padding(.bottom, n.react == nil ? 0 : 10)
            .overlay(alignment: first(n) ? .bottomLeading : .topLeading) {
                // Above the message; below the first one, where above is out of the window.
                if !n.mine, n.text != nil, over == n.id { reactions(n).offset(y: first(n) ? 28 : -26) }
            }
            .hint(Self.stamp(n.at))
            .contextMenu {
                if !n.mine, n.text != nil {
                    ForEach(ShareText.reactions, id: \.self) { e in Button(e) { m.owner?.react(n, e) } }
                }
                if let t = n.text { Button(L("Copy", "Sao chép")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) } }
                if n.mine, n.state == .failed || n.state == .queued { Button(L("Try again", "Gửi lại")) { m.owner?.again(n) } }
            }
            if !n.mine { Spacer(minLength: 40) }
        }
        .onHover { on in
            if on { over = n.id; return }
            // Moving onto the reactions leaves the message: they stay a moment, long enough to reach them.
            let id = n.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if over == id, !onStrip { over = nil } }
        }
    }

    private func first(_ n: ShareNote) -> Bool { m.thread?.notes.first?.id == n.id }

    /// The six reactions, over their message while the pointer is on it. The one you put is marked.
    private func reactions(_ n: ShareNote) -> some View {
        HStack(spacing: 0) {
            ForEach(ShareText.reactions, id: \.self) { e in
                Button { onStrip = false; over = nil; m.owner?.react(n, e) } label: {
                    Text(e).font(.system(size: 15)).frame(width: 26, height: 24)
                        .background(n.react == e ? Tone.fill.opacity(0.25) : .clear, in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(L("React ", "Thả ") + e)
            }
        }
        .padding(.horizontal, 3)
        .background(Tone.solid, in: Capsule()).overlay(Capsule().stroke(Tone.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .onHover { on in onStrip = on; if !on { over = nil } }
    }

    @ViewBuilder private func state(_ n: ShareNote) -> some View {
        switch n.state {
        case .sending: ProgressView().controlSize(.mini).accessibilityLabel(L("Sending", "Đang gửi"))
        case .failed:
            Button { m.owner?.again(n) } label: {
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 13)).foregroundStyle(Tone.warn)
            }
            .buttonStyle(.plain)
            .hint((n.why ?? L("Not sent", "Chưa gửi")) + L(" Click to try again.", " Bấm để gửi lại.")).accessibilityLabel(n.why ?? L("Not sent", "Chưa gửi"))
        case .queued:
            Image(systemName: "clock").font(.system(size: 12)).foregroundStyle(Tone.quiet)
                .hint(n.why ?? L("Waiting to go", "Đang chờ gửi")).accessibilityLabel(n.why ?? L("Waiting to go", "Đang chờ gửi"))
        case .held:
            Image(systemName: "hourglass").font(.system(size: 12)).foregroundStyle(Tone.quiet)
                .hint(L("Arrived; shown there once they let this Mac write", "Đã tới nơi; hiện bên kia khi họ cho nhắn"))
                .accessibilityLabel(L("Waiting for their yes", "Chờ bên kia đồng ý"))
        default: EmptyView()
        }
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
        return f.string(from: d)
    }

    private var composer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Tone.line).frame(height: 1)
            HStack(alignment: .bottom, spacing: 6) {
                IconButton("paperclip", L("Send a file — you see the time first", "Gửi file — báo thời gian trước khi gửi")) { m.owner?.attach() }
                IconButton("face.smiling", L("Emoji", "Emoji")) { typing = true; m.owner?.emoji() }
                TextField(L("Message", "Nhắn tin"), text: $m.draft, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...5)
                    .focused($typing)
                    .onSubmit { m.owner?.sendDraft() }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Tone.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button { m.owner?.sendDraft() } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 22))
                        .foregroundStyle(ShareText.clean(m.draft).isEmpty ? Tone.quiet : Tone.fill)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(ShareText.clean(m.draft).isEmpty)
                .hint(L("Send (Return)", "Gửi (Return)")).accessibilityLabel(L("Send", "Gửi"))
            }
            .padding(8)
        }
    }

    // MARK: A LAN Mac asks

    /// A LAN Mac wrote before you let it: who it is, what it said, and your answer. Files are asked about apart.
    private func request(_ r: ShareThread) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconFact(icon: ShareGlyph(kind: .lan, size: 12), text: r.host).hint(L("The address it writes from", "Địa chỉ máy đó đang dùng"))
                IconFact(icon: ShareGlyph(kind: .key, size: 12), text: ShareSheetView.code(r.id), strong: true)
                    .hint(L("Its code, from its key: ask the sender to read theirs", "Mã của máy, lấy từ khoá: hỏi người gửi để đối chiếu"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(r.notes) { n in
                        Text(n.text ?? "").lineLimit(8).padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Tone.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .hint(Self.stamp(n.at))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Text(L("Files are still asked about one by one.", "File vẫn hỏi từng cái.")).font(.system(size: 11)).foregroundStyle(Tone.quiet)
                Spacer(minLength: 0)
                Choice(L("No", "Không"), raised: true) { m.owner?.allow(false) }
                Choice(L("Let it write", "Cho nhắn"), main: true) { m.owner?.allow(true) }
            }
        }
        .padding(14)
    }
}

/// A message's ground: yours filled, theirs grey; emoji alone big and bare.
private struct BubbleLook: ViewModifier {
    var mine: Bool, big: Bool
    func body(content: Content) -> some View {
        if big {
            content.font(.system(size: 34)).padding(.horizontal, 2)
        } else {
            content.padding(.horizontal, 11).padding(.vertical, 7)
                .foregroundStyle(mine ? Tone.onFill : Tone.ink)
                .background(mine ? Tone.fill : Tone.pill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// A list row: a soft ground under the pointer and while pressed.
private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Hovered(pressed: configuration.isPressed) { configuration.label } }
    private struct Hovered<C: View>: View {
        var pressed: Bool
        @ViewBuilder var content: () -> C
        @State private var over = false
        var body: some View {
            content()
                .background(Tone.pill.opacity(pressed ? 0.9 : over ? 0.55 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onHover { over = $0 }
        }
    }
}

/// Rings that spread from this Mac while it looks for buddies around; still rings with Reduce Motion.
private struct RadarView: View {
    var found: Int
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var spread = false
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                ForEach(0..<3) { i in
                    Circle().stroke(Tone.fill.opacity(0.35), lineWidth: 1.5)
                        .scaleEffect(still ? CGFloat(i + 1) / 3 : (spread ? 1 : 0.15))
                        .opacity(still ? 1 : (spread ? 0 : 1))
                        .animation(still ? nil : .easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(i) * 0.8), value: spread)
                }
                Circle().fill(Tone.fill).frame(width: 10, height: 10)
            }
            .frame(width: 96, height: 96)
            .onAppear { spread = true }
            .accessibilityHidden(true)
            Text(L("Looking for buddies… \(found) found", "Đang tìm buddy… thấy \(found)"))
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
            Text(L("This Mac shows on the LAN for 10 minutes", "Máy này hiện trên LAN trong 10 phút"))
                .font(.system(size: 11)).foregroundStyle(Tone.quiet)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
