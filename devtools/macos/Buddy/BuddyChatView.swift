import AppKit
import SwiftUI

/// The chat answers the first click, like the buddy's other windows: a button pressed while another app is in front
/// works at once, instead of only bringing the chat forward.
final class ChatHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The chat window, the messages between Macs and the brief: three tabs of one window. Takes the keyboard without making Dev Buddy
/// the active app; Escape closes it.
final class ChatPanel: NSPanel {
    static let size = CGSize(width: 420, height: 600)
    init(title name: String) {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        canHide = false   // picking a clip hides the app; this window stays
        isReleasedWhenClosed = false
        title = name
    }
    override var canBecomeKey: Bool { true }
    var onEscape: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { onEscape() }
}

/// Two screens that never mix: talking, and giving a task. Each shows its own words and one thing to do.
struct BuddyChatView: View {
    @ObservedObject var chat: BuddyChat
    /// The weather, the news and what you follow, for the lines under the header.
    var brief: BriefModel
    @ObservedObject private var day = BuddyPlan.shared
    var close: () -> Void
    /// The two answers to what the buddy says by itself.
    var act: () -> Void, dismiss: () -> Void
    /// The right-click panel, from ⋯; and the same panel on its page of models.
    var options: () -> Void
    var addKey: () -> Void
    var models: () -> Void
    var pick: (BuddyLook) -> Void
    /// One of the extra choices under what the buddy said (what to do with something dropped on it).
    var choose: (Int) -> Void = { _ in }
    @FocusState private var typing: Bool
    @State private var atEnd = true
    private static let edge: CGFloat = 20
    private var theme: BuddyTheme { BuddyTheme.now }

    /// Questions and tasks in one conversation: the chat tells them apart by itself.
    private var lines: [BuddyChat.Line] { chat.lines }
    private var headHeight: CGFloat { theme == .compact ? 48 : theme == .warm ? 68 : 60 }
    private var empty: Bool { lines.isEmpty && chat.run == nil }

    var body: some View {
        VStack(spacing: 0) {
            if !chat.choosing { TabsBar(now: .ai, close: close) }
            if chat.aloud { TalkScreen(chat: chat, talk: chat.talking) } else { header }
            if chat.aloud {} else if chat.choosing { LookPicker(now: chat.look, pick: pick) { chat.choosing = false; typing = true } } else { talk }
        }
        .overlay(alignment: .topLeading) {
            if chat.picker != nil, !chat.choosing {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.001).onTapGesture { chat.picker = nil }   // a click outside closes it
                    PickerCard(chat: chat).padding(.leading, 16).padding(.top, headHeight + 32)   // just under the pill in the header
                }
                .onExitCommand { chat.picker = nil }
            }
        }
        .buddyHints()
        .frame(width: ChatPanel.size.width, height: ChatPanel.size.height)
        .foregroundStyle(Tone.ink)
        .buddySurface()
        .font(.system(size: 14))
        .onAppear { typing = true }
        .onChange(of: chat.run != nil) { chat.choosing = false }   // a plan to approve is never hidden
        // What is late or next changes with the clock.
        .task(id: chat.shown) { while chat.shown, !Task.isCancelled { try? await Task.sleep(for: .seconds(60)); if chat.shown { day.refresh(); brief.sync() } } }
        // Talking now: the list folds to its one line, for this time only.
        .onChange(of: lines.count { $0.who == .me }) { was, n in if n > was { day.open = false } }
    }

    @ViewBuilder private var talk: some View {
        if let n = chat.notice {
            NoticeView(notice: n, act: act, close: dismiss, pick: choose)
                .padding(.leading, 14).padding(.trailing, 6).padding(.top, 6).padding(.bottom, 14)
                .background(Tone.pill, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 16).padding(.bottom, 8)
        }
        if chat.putAway != nil, chat.run == nil {
            // The page was cleared by "New conversation": a few seconds to change one's mind.
            HStack(spacing: 8) {
                Image(systemName: "square.and.pencil").accessibilityHidden(true)
                Text(L("New conversation started.", "Đã mở cuộc trò chuyện mới.")).lineLimit(1)
                Spacer(minLength: 4)
                Choice(L("Undo", "Hoàn tác"), raised: true) { chat.bringBack() }
            }
            .font(.system(size: 13)).foregroundStyle(Tone.quiet)
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
            .background(Tone.pill, in: RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous))
            .padding(.horizontal, 16).padding(.top, 4)
            .accessibilityElement(children: .contain)
        }
        if empty {
            // A line for each part where they fit, one for all where the rest needs the height.
            ViewThatFits(in: .vertical) { opening(short: false); opening(short: true) }
        } else {
            if chat.run == nil { GlanceStrip(m: brief, short: true); PlanBar() }   // a task to approve or to watch has the window to itself
            transcript
        }
        if let run = chat.run { TaskCard(chat: chat, run: run).fixedSize(horizontal: false, vertical: true).layoutPriority(1) }
        if !chat.ready, chat.run == nil, !chat.busy {
            if chat.provider.needsKey { keyCard } else if chat.provider is LocalProvider {
                // Looks again by itself while it is in view.
                Group { if chat.here == .locked { keyCard } else { LocalCard(chat: chat) } }
                    .task(id: chat.shown) { while chat.shown, !Task.isCancelled { await chat.checkHere(); try? await Task.sleep(for: .seconds(3)) } }
            }
        }
        if chat.draft.hasPrefix("/") { SlashList(chat: chat).padding(.top, 6) } else { presets }
        VoiceNote(voice: chat.voice); box
    }

    /// Who answers, and by which model: the model can be changed right here. The rest is behind ⋯.
    private var header: some View {
        HStack(spacing: 10) {
            if chat.choosing {
                IconButton("chevron.left", L("Back to the chat", "Về trò chuyện")) { chat.choosing = false; typing = true }
                Text(L("Character", "Nhân vật")).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            } else {
                if !empty || theme == .warm {
                    Button { chat.choosing = true } label: {
                        Portrait(look: chat.look, width: theme == .warm ? 38 : theme == .compact ? 28 : 34)
                            .padding(theme == .warm ? 4 : 0)
                            .background(theme == .warm ? Tone.pill : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(alignment: .bottomTrailing) {   // says that it can be changed
                                Image(systemName: "pencil").font(.system(size: 8, weight: .bold)).foregroundStyle(Tone.quiet).frame(width: 15, height: 15)
                                    .background(Tone.solid, in: Circle()).overlay(Circle().strokeBorder(Tone.line)).offset(x: 4, y: 2)
                            }
                            .contentShape(Rectangle())
                    }
                        .buttonStyle(.plain).hint(L("Change character", "Đổi nhân vật")).accessibilityLabel(L("Change character", "Đổi nhân vật"))
                }
                Text(theme == .warm ? chat.look.character.name : L("Buddy", "Bạn nhỏ")).lineLimit(1).fixedSize()
                    .font(.system(size: theme == .compact ? 13 : 15, weight: .semibold, design: theme == .compact ? .monospaced : .default)).accessibilityAddTraits(.isHeader)
                ModelPill(chat: chat)
            }
            Spacer(minLength: 0)
            // A clean page for a new topic. The old one can be brought back for a few seconds (the note under it).
            if !chat.choosing, chat.run == nil, !chat.lines.isEmpty {
                IconButton("square.and.pencil", L("New conversation", "Cuộc trò chuyện mới")) { chat.startOver() }.disabled(chat.busy || chat.run != nil)
            }
            IconButton("ellipsis", L("Options", "Tuỳ chọn"), action: options)
            if chat.choosing { IconButton("xmark", L("Close", "Đóng"), action: close) }   // else on the tabs' row
        }
        .padding(.leading, chat.choosing ? 12 : Self.edge).padding(.trailing, 12)
        .frame(height: headHeight)
        .overlay(alignment: .bottom) { if theme == .compact { Tone.line.frame(height: 1) } }
    }

    /// The question whose answer is a list. It is read from there down; its end is one press of the arrow away.
    private var listed: UUID? {
        guard let l = lines.last, l.who == .buddy, l.card != nil || l.today else { return nil }
        return lines.last { $0.who == .me }?.id
    }

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: theme == .compact ? 14 : 20) {
                    ForEach(lines) { l in
                        LineView(line: l, last: l.id == lines.last?.id, writing: chat.busy && l.id == lines.last?.id, look: chat.look, again: { chat.again() }, take: { chat.take($0, yes: $1) }, press: { chat.press($0) }, pressed: { chat.pressed($0) },
                                 takeAll: { chat.takeAll(in: l.id) }, takeDraft: { chat.takeDraft(in: l.id, yes: $0) },
                                 say: { if chat.free { chat.draft = $0; chat.send() } }).equatable()
                    }
                    if chat.busy, lines.last?.who == .me {
                        Text(chat.mode == .task ? L("Planning…", "Đang lập kế hoạch…") : L("Thinking…", "Đang nghĩ…")).foregroundStyle(Tone.quiet)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.edge).padding(.top, 8)
            }
            .defaultScrollAnchor(.bottom)   // a kept chat, or one drawn anew in another look, opens on its newest words
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY < 40 } action: { atEnd = $1 }
            // Reading further up is not interrupted; a question of one's own always comes into view.
            .onChange(of: lines.last?.text) { if atEnd { scroll.scrollTo("end", anchor: .bottom) } }
            .onChange(of: (lines.last?.steps.count ?? 0) + (lines.last?.actions.count ?? 0)) { if atEnd { scroll.scrollTo("end", anchor: .bottom) } }
            // The first answer comes with this view, after the anchor above has settled.
            .onAppear { if let q = listed { DispatchQueue.main.async { scroll.scrollTo(q, anchor: .top) } } }
            .onChange(of: lines.count) {
                if let q = listed { scroll.scrollTo(q, anchor: .top) }
                else if atEnd || lines.last?.who == .me { scroll.scrollTo("end", anchor: .bottom) }
            }
            .overlay(alignment: .bottom) {
                if !atEnd {
                    Button { scroll.scrollTo("end", anchor: .bottom) } label: {
                        Image(systemName: "arrow.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.ink).frame(width: 32, height: 32)
                            .background(Tone.solid, in: Circle()).overlay(Circle().strokeBorder(Tone.line)).contentShape(Circle())
                    }
                    .buttonStyle(.plain).padding(.bottom, 6).hint(L("Newest message", "Tin mới nhất")).accessibilityLabel(L("Newest message", "Tin mới nhất"))
                }
            }
        }
    }

    /// Where the words go and whether they are kept, in one short line. The details are in Settings › Experimental.
    private var privacy: String {
        if chat.provider is OfflineProvider { return L("Offline: nothing leaves this Mac. Type / for commands.", "Ngoại tuyến: không gửi gì ra ngoài. Gõ / để xem lệnh.") }
        let to = chat.provider.stays ? L("Stays on this Mac", "Ở lại trên máy này")
            : chat.provider is PortProvider ? L("Sent through the AI port", "Gửi qua Cổng AI")
            : L("Sent to \(chat.provider.company)", "Gửi tới \(chat.provider.company)")
        return to + " · " + (BuddySettings.keepChat ? L("kept on this Mac", "lưu trên máy") : L("not kept", "không lưu"))
    }

    /// Questions the person keeps at hand (Settings › Experimental). One click asks: they wrote them to be asked.
    @ViewBuilder private var presets: some View {
        if chat.run == nil, chat.ready, !chat.choosing {
            // They drift slowly to the left and come round again; the pointer on them holds them still.
            // Stopped while the picker is open: a list redrawn 30 times a second ate the clicks on the picker's rows.
            Drifting(gap: 6, stopped: chat.picker != nil || chat.run != nil) {
                HStack(spacing: 6) {
                    ForEach(BuddySettings.presets, id: \.self) { q in
                        // Words already in the box are kept: the question goes after them, to be sent with them.
                        Button { if chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { chat.draft = q; chat.send() } else { chat.draft += (chat.draft.hasSuffix(" ") ? "" : " ") + q; typing = true } } label: {
                            Text(theme == .compact ? "/ " + q : q).font(.system(size: 12, design: theme == .compact ? .monospaced : .default)).lineLimit(1)
                                .padding(.horizontal, 11).frame(minHeight: 28)
                                .background(theme == .warm ? Tone.solid : Tone.pill, in: RoundedRectangle(cornerRadius: theme == .compact ? 6 : 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: theme == .compact ? 6 : 14, style: .continuous).strokeBorder(theme.soft ? .clear : Tone.line))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(chat.busy).hint(L("Ask: \(q)", "Hỏi: \(q)"))
                    }
                }
            }
            .padding(.top, 6)
        }
    }

    private func opening(short: Bool) -> some View {
        VStack(spacing: 0) { GlanceStrip(m: brief, short: short); Spacer(minLength: 0); hello.padding(.vertical, 8); Spacer(minLength: 0) }
    }
    /// Nothing said yet: the buddy itself, one line, a few ways to begin.
    @ViewBuilder private var hello: some View {
        if let p = day.plan, !p.rows.isEmpty { PlanHello(look: chat.look, plan: p) { chat.choosing = true }.padding(.horizontal, Self.edge) } else { greeting }
    }
    private var greeting: some View {
        VStack(spacing: 0) {
            Portrait(look: chat.look, width: theme == .compact ? 80 : 104)
            Button { chat.choosing = true } label: { Text(L("Change character", "Đổi nhân vật")).font(.system(size: 12)).foregroundStyle(Tone.quiet).frame(minHeight: 24).padding(.horizontal, 8).contentShape(Rectangle()) }
                .buttonStyle(.plain)
            Text(L("What can I help with?", "Tôi giúp gì được bạn?")).font(.system(size: 20, weight: .semibold)).padding(.top, 10)
            Text(privacy)
                .font(.system(size: 13)).foregroundStyle(Tone.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if day.unreadable || day.plan?.any == false { PlanInvite().planGround().padding(.top, 20) }
        }
        .frame(maxWidth: .infinity).padding(.horizontal, Self.edge)
    }

    private var keyCard: some View {
        let keys = BuddyController.keys(for: chat.provider)
        return VStack(alignment: .leading, spacing: 10) {
            Text(keys.isEmpty ? L("You need an \(chat.provider.company) API key", "Cần một khoá API \(chat.provider.company)") : L("Pick your \(chat.provider.company) API key", "Chọn khoá API \(chat.provider.company) của bạn")).font(.system(size: 14, weight: .semibold))
            HStack(spacing: 5) {
                Image(systemName: keys.isEmpty ? "plus.circle" : "lock.shield").font(.system(size: 12)).accessibilityHidden(true)
                Text(keys.isEmpty ? L("Add it to the Vault, named “\(chat.provider.keyWords[0])…”", "Thêm vào Két, tên có “\(chat.provider.keyWords[0])”")
                                  : L("From your Vault · only to \(chat.provider.company)", "Từ Két · chỉ gửi tới \(chat.provider.company)"))
            }
            .font(.system(size: 13)).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true)
            .hint(chat.provider.stays ? L("oMLX is set to ask for a key. It goes only to oMLX on this Mac.", "oMLX đang được đặt để hỏi khoá. Khoá chỉ gửi tới oMLX trên máy này.")
                 : keys.isEmpty
                 ? L("Create one on their site, then add it to the Vault with \(chat.provider.keyWords[0]) in its name. API use is billed on its own, apart from a chat subscription.", "Tạo khoá trên trang của họ, rồi thêm vào Két với tên có chữ \(chat.provider.keyWords[0]). Dùng API tính tiền riêng, không nằm trong gói chat hằng tháng.")
                 : L("From your Vault, sent only to \(chat.provider.company). Requests are billed to that account.", "Lấy từ Két, chỉ gửi tới \(chat.provider.company). Chi phí tính vào tài khoản đó."))
            if !keys.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(keys, id: \.self) { k in
                            Button { chat.choose(key: k) } label: {
                                HStack(spacing: 8) { Image(systemName: "key").foregroundStyle(Tone.quiet); Text(k).lineLimit(1).truncationMode(.middle); Spacer() }
                                    .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).background(Tone.card, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
                .scrollIndicators(keys.count > 3 ? .visible : .never)
                .frame(height: min(CGFloat(keys.count) * 42 - 6, 120))
            }
            HStack {
                Choice(L("Add a key to the Vault…", "Thêm khoá vào Két…"), main: keys.isEmpty, raised: true, action: addKey)
                Choice(chat.provider.stays ? L("Open oMLX…", "Mở oMLX…") : L("Create a key…", "Tạo khoá…"), raised: true) { if let u = URL(string: chat.provider.keysPage) { NSWorkspace.shared.open(u) } }
            }
            .font(.system(size: 13))
            if keys.isEmpty, let other = ChatProviders.all.first(where: { $0.id != chat.provider.id && !BuddyController.keys(for: $0).isEmpty }) {
                Choice(L("Chat with \(other.name) instead", "Chat bằng \(other.name)"), raised: true) { chat.choose(provider: other.pick) }.font(.system(size: 13))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Tone.pill, in: RoundedRectangle(cornerRadius: 14)).padding(16)
    }

    private var boxCorner: CGFloat { switch theme { case .glass, .smoke, .dial: 22; case .graphite: 16; case .compact: 8; case .warm: 18 } }

    /// The words and the button that sends them, nothing else.
    @ViewBuilder private var box: some View {
        let asked = if case .waiting(.question)? = chat.run?.state { true } else { false }
        if chat.run == nil || asked {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if theme == .compact { Text("›").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Tone.accent).accessibilityHidden(true) }
                    TextField(asked ? L("e.g. The Work folder", "VD: Thư mục Công việc") : chat.choosingTopic ? L("A topic, a feed link or a GitHub project", "Chủ đề, link RSS hoặc dự án GitHub") : chat.canTask ? L("Ask, or ask me to do something", "Hỏi, hoặc nhờ tôi làm gì đó") : chat.provider is OfflineProvider ? L("Ask about this Mac, or type /", "Hỏi về máy, hoặc gõ /") : L("Ask anything, or type /", "Hỏi gì cũng được, hoặc gõ /"), text: $chat.draft, axis: .vertical)
                        .textFieldStyle(.plain).lineLimit(1...6).focused($typing)
                        .onSubmit { chat.send(); typing = true }
                }
                .padding(.leading, theme == .compact ? 6 : 10).padding(.top, 8).padding(.trailing, 6)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if !asked, !chat.busy {
                        MicButton(voice: chat.voice)
                        TalkButton { chat.talking.start() }
                    }
                    if chat.busy { RoundButton("stop.fill", L("Stop", "Dừng")) { chat.stop() } }
                    else { RoundButton("arrow.up", L("Send", "Gửi")) { chat.send() }.disabled(chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
                }
            }
            .font(.system(size: 14, design: theme == .compact ? .monospaced : .default))
            .padding(.leading, 6).padding(.trailing, 6).padding(.vertical, 6)
            .background(theme == .warm ? Tone.solid : Tone.body, in: RoundedRectangle(cornerRadius: boxCorner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: boxCorner, style: .continuous).strokeBorder(typing ? Tone.accent : Tone.line))
            .padding(.horizontal, theme == .compact ? 12 : 16).padding(.top, 10).padding(.bottom, theme == .compact ? 4 : 16)
            if theme == .compact {
                Text(L("⏎ send · esc close", "⏎ gửi · esc đóng") + (chat.voice.key.map { L(" · hold \($0) to talk", " · giữ \($0) để nói") } ?? "")).font(.system(size: 10, design: .monospaced)).foregroundStyle(Tone.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.bottom, 10)
            }
        }
    }
}

/// What is missing before a model on this Mac can answer, and the way to get it.
private struct LocalCard: View {
    @ObservedObject var chat: BuddyChat
    private var engine: LocalEngine { (chat.provider as? LocalProvider)?.engine ?? .ollama }
    /// The model that was picked. The card shows only when it can't answer.
    private var gone: String? { (chat.provider as? LocalProvider)?.model }
    private var app: URL? { ["/Applications/", NSHomeDirectory() + "/Applications/"].map { $0 + engine.app }.first(where: FileManager.default.fileExists).map { URL(fileURLWithPath: $0) } }

    var body: some View {
        let its = engine.name
        VStack(alignment: .leading, spacing: 10) {
            switch chat.here {
            case .unknown: Text(L("Looking for \(its)…", "Đang tìm \(its)…")).foregroundStyle(Tone.quiet)
            case .off, .locked:   // locked has the key card
                if let app {
                    title(L("\(its) is not running", "\(its) chưa chạy"))
                    words(L("Open it, and I connect by myself once it is ready.", "Mở \(its) lên, khi nó sẵn sàng tôi tự nối."))
                    ways { Choice(L("Open \(its)", "Mở \(its)"), main: true) { NSWorkspace.shared.openApplication(at: app, configuration: .init()) } }
                } else {
                    title(L("You need \(its)", "Cần cài \(its)"))
                    words(L("A free app that runs AI models on this Mac. No key needed.", "App miễn phí, chạy model AI ngay trên máy này. Không cần khoá."))
                    ways { Choice(L("Get \(its)…", "Tải \(its)…"), main: true) { NSWorkspace.shared.open(URL(string: engine.site)!) } }
                }
            case .spread:
                title(L("oMLX shares its work with other Macs", "oMLX đang chạy chung với máy khác"))
                words(L("What you type could leave this Mac. Turn off distributed inference in oMLX, and I connect by myself.", "Chữ bạn gõ có thể rời máy này. Tắt “distributed inference” trong oMLX, tôi sẽ tự nối."))
                ways { admin }
            case .models(let have) where have.isEmpty:
                title(L("\(its) has no model to chat with", "\(its) chưa có model trò chuyện"))
                if let gone, LocalAI.twin(gone, in: LocalAI.shared.names(engine.other)) != nil {
                    words(L("\(LocalAI.short(gone)) is no longer in \(its), but \(engine.other.name) has it.", "\(LocalAI.short(gone)) không còn trong \(its), nhưng \(engine.other.name) đang có."))
                    ways { EmptyView() }
                } else if engine == .ollama {
                    words(L("Run this in Terminal. It downloads about 3 GB; I connect by myself when it is done.", "Chạy lệnh này trong Terminal. Tải khoảng 3 GB, xong tôi tự nối."))
                    CodeBox(code: "ollama pull gemma3:4b")
                    ways { EmptyView() }
                } else {
                    words(L("Download one in oMLX; I connect by myself when it is done.", "Tải một model trong oMLX, xong tôi tự nối."))
                    ways { admin }
                }
            case .models(let have):
                title(L("Pick a model on this Mac", "Chọn model trên máy này"))
                if let gone { words(L("\(its) no longer has \(LocalAI.short(gone)).", "\(its) không còn \(LocalAI.short(gone)).")) }
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(have, id: \.self) { m in
                            Button { chat.choose(provider: LocalProvider(engine: engine, model: m).pick) } label: {
                                HStack { Text(m).lineLimit(1).truncationMode(.middle); Spacer() }.font(.system(size: 13)).padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).background(Tone.card, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
                .scrollIndicators(have.count > 3 ? .visible : .never)
                .frame(height: min(CGFloat(have.count) * 42 - 6, 120))
                if LocalAI.twin(gone, in: LocalAI.shared.names(engine.other)) != nil { ways { EmptyView() } }
            }
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Tone.pill, in: RoundedRectangle(cornerRadius: 14)).padding(16)
    }
    /// The way forward, and beside it the other app when that one could answer now.
    private func ways(@ViewBuilder _ first: () -> some View) -> some View {
        let _ = chat.modelsTick, other = engine.other
        return HStack {
            first()
            let there = LocalAI.shared.names(other), twin = LocalAI.twin(gone, in: there), last = BuddySettings.lastModel(other.rawValue)
            if let m = twin ?? last.flatMap({ there.contains($0) ? $0 : nil }) ?? there.first {
                Choice(twin == nil ? L("Use \(other.name) instead", "Dùng \(other.name)") : L("Use \(m) in \(other.name)", "Dùng \(m) của \(other.name)"), raised: true) { chat.choose(provider: LocalProvider(engine: other, model: m).pick) }
            }
        }
    }
    private var admin: some View { Choice(L("Open oMLX…", "Mở oMLX…"), main: true) { if let u = URL(string: LocalAI.home(.omlx) + "/admin") { NSWorkspace.shared.open(u) } } }
    private func title(_ s: String) -> some View { Text(s).font(.system(size: 14, weight: .semibold)) }
    private func words(_ s: String) -> some View { Text(s).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true) }
}

/// Click to listen, click again to stop. Lit while it listens, and it says so in words too.
private struct MicButton: View {
    @ObservedObject var voice: BuddyVoice
    var body: some View {
        let on = voice.flow.listening || voice.flow.state == .asking
        let name = on ? L("Stop listening", "Dừng nghe") : L("Speak", "Nói") + (voice.key.map { " (" + L("or hold \($0)", "hoặc giữ \($0)") + ")" } ?? "")
        Button { voice.toggle() } label: {
            Image(systemName: on ? "mic.fill" : "mic").font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? Tone.onFill : Tone.quiet)
                .frame(width: 32, height: 32).background(on ? Tone.fill : Color.clear, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).hint(name).accessibilityLabel(name)
    }
}

/// Starts talking back and forth (BuddyTalkView.swift).
private struct TalkButton: View {
    var start: () -> Void
    var body: some View {
        let name = L("Talk back and forth", "Nói chuyện qua lại")
        Button(action: start) {
            Image(systemName: "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(Tone.quiet).frame(width: 32, height: 32).contentShape(Circle())
        }
        .buttonStyle(.plain).hint(name).accessibilityLabel(name)
    }
}

/// What the microphone is doing, above the text box: waiting for macOS, listening (and where the sound goes), or why it stopped.
private struct VoiceNote: View {
    @ObservedObject var voice: BuddyVoice
    var body: some View {
        switch voice.flow.state {
        case .idle: EmptyView()
        case .asking:
            VStack(alignment: .leading, spacing: 3) {
                line("mic", L("Waiting for macOS to allow the microphone…", "Đang chờ macOS cho dùng micro…"), Tone.quiet)
                apple
            }
        case .listening, .finishing:
            VStack(alignment: .leading, spacing: 3) {
                line("waveform", voice.flow.state == .finishing ? L("Writing down the last words…", "Đang ghi nốt những chữ cuối…")
                     : L("Listening. Click the mic again, or let go of the key, when you are done.", "Đang nghe. Nói xong thì bấm lại micro, hoặc thả phím."), Tone.accent)
                apple
            }
        case .failed(let p):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                line("exclamationmark.triangle", VoiceFlow.says(p), Tone.warn)
                if let u = VoiceFlow.settings(p) { Choice(L("Open Settings…", "Mở Cài đặt…")) { NSWorkspace.shared.open(u) }.font(.system(size: 12)) }
                IconButton("xmark", L("Dismiss", "Bỏ qua")) { voice.clear() }
            }
        }
    }
    @ViewBuilder private var apple: some View {
        if voice.local == false { line("network", L("The sound goes to Apple to be turned into words.", "Âm thanh được gửi tới Apple để chuyển thành chữ."), Tone.quiet) }
    }
    private func line(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12)).foregroundStyle(color)
        .padding(.horizontal, 18).padding(.top, 8)
        .accessibilityElement(children: .combine)
    }
}

private struct RoundButton: View {
    var icon: String, name: String, action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ icon: String, _ name: String, action: @escaping () -> Void) { self.icon = icon; self.name = name; self.action = action }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(enabled ? Tone.onFill : Tone.quiet)
                .frame(width: 32, height: 32).background(enabled ? Tone.fill : Tone.pill, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).hint(name).accessibilityLabel(name)
    }
}

/// Only a line whose words changed is laid out again: an answer in progress redraws itself, not the whole talk.
struct LineView: View, Equatable {
    var line: BuddyChat.Line, last: Bool, writing: Bool, look: BuddyLook
    var again: () -> Void, take: (BuddyChat.Offer.ID, Bool) -> Void, press: (ActionOffer.ID) -> Void
    var pressed: (BuddyChat.Pick) -> Void = { _ in }
    var takeAll: () -> Void = {}
    var takeDraft: (Bool) -> Void = { _ in }
    var say: (String) -> Void = { _ in }
    @State private var near = false
    nonisolated static func == (a: LineView, b: LineView) -> Bool {
        a.line.id == b.line.id && a.line.text == b.line.text && a.line.again == b.line.again && a.last == b.last && a.writing == b.writing
            && a.look == b.look && a.line.offers.map(\.state) == b.line.offers.map(\.state)
            && a.line.steps == b.line.steps && a.line.thought == b.line.thought && a.line.looking == b.line.looking && a.line.actions == b.line.actions
            && a.line.picks == b.line.picks && a.line.facts == b.line.facts && a.line.card == b.line.card && a.line.today == b.line.today && a.line.mark == b.line.mark && a.line.draft == b.line.draft && a.line.ask == b.line.ask && a.line.by == b.line.by
    }
    private var theme: BuddyTheme { BuddyTheme.now }
    private var p: BuddyTheme.Palette { theme.palette }

    var body: some View {
        switch line.who {
        case .me: mine
        case .buddy: theirs
        case .note:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: line.again ? "exclamationmark.triangle" : "info.circle")
                    Text(line.text).textSelection(.enabled).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 13)).foregroundStyle(line.again ? Tone.warn : Tone.quiet)
                if line.again || !line.picks.isEmpty {
                    HStack(spacing: 6) {
                        if line.again { Choice(L("Try again", "Thử lại"), action: again) }
                        ForEach(line.picks) { p in Choice(p.label, main: p.main, action: { pressed(p) }) }
                    }
                }
            }
        }
    }

    /// The person's words: in their own colour, or in the log after their name.
    @ViewBuilder private var mine: some View {
        let words = Text(line.text).textSelection(.enabled).lineSpacing(3)
        switch theme.answers {
        case .log:
            HStack(alignment: .firstTextBaseline, spacing: 10) { who(L("you", "bạn"), Tone.quiet); words.foregroundStyle(Tone.ink).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
        case .plain, .bubbles:
            HStack {
                Spacer(minLength: 56)
                words.foregroundStyle(p.mineInk).padding(.horizontal, 14).padding(.vertical, 9)
                    .background(p.mine ?? Tone.pill, in: RoundedRectangle(cornerRadius: theme.soft ? 19 : 18, style: .continuous))
            }
        }
    }

    @ViewBuilder private var theirs: some View {
        let said = VStack(alignment: .leading, spacing: 8) {
            if line.looking || !line.steps.isEmpty || !line.thought.isEmpty { StepsView(steps: line.steps, thought: line.thought, working: line.looking) }
            if !line.facts.isEmpty { FactCards(facts: line.facts) }
            if !line.text.isEmpty {
                if let m = line.mark {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: m == .done ? "checkmark.circle.fill" : m == .set ? "timer" : "exclamationmark.circle").font(.system(size: 15))
                            .foregroundStyle(m == .done ? Tone.ok : m == .set ? Tone.quiet : Tone.warn).accessibilityHidden(true)
                        Answer(text: line.text)
                    }
                } else { Answer(text: line.text) }
            }
            if let c = line.card { AnswerCardView(card: c, say: say) }
            if line.today { PlanAnswer() }
            ForEach(line.actions) { a in ActionCard(offer: a, press: press) }
            if let d = line.draft { DraftCard(draft: d, take: takeDraft) }
            if line.offers.count >= 2 { OfferGroup(offers: line.offers, take: take, takeAll: takeAll) }
            else { ForEach(line.offers) { o in OfferCard(offer: o, take: take) } }
            if let ask = line.ask {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "questionmark.circle").foregroundStyle(Tone.warn).accessibilityHidden(true)
                    Text(ask).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 13))
            }
            if !line.picks.isEmpty {
                Flow { ForEach(line.picks) { p in Choice(p.label, main: p.main, raised: theme == .warm, action: { pressed(p) }) } }.font(.system(size: 13))
            }
        }
        let copy = Group {
            if !writing, !(line.text.isEmpty && line.facts.isEmpty) {
                HStack(spacing: 0) {
                    Group { CopyButton(L("Copy answer", "Chép câu trả lời"), line.whole); SpeakButton(text: line.text.isEmpty ? line.facts.map { "\($0.label) \($0.value)" }.joined(separator: ". ") : line.text, owner: "chat-\(line.id)") }
                        .opacity(last || near ? 1 : 0.01)
                    // Who answered and when: always there, quiet, so a page of answers tells which model said what.
                    if let by = line.by { Text(by).font(.system(size: 11)).monospacedDigit().foregroundStyle(Tone.quiet).lineLimit(1).padding(.leading, 6) }
                }
                .padding(.leading, -6)
            }
        }
        switch theme.answers {
        case .plain:
            VStack(alignment: .leading, spacing: 6) { said; copy }.contentShape(Rectangle()).onHover { near = $0 }
        case .log:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                who(look.character.name.lowercased(), p.name)
                VStack(alignment: .leading, spacing: 4) { said; copy }
            }
            .contentShape(Rectangle()).onHover { near = $0 }
        case .bubbles:
            HStack(alignment: .top, spacing: 8) {
                Portrait(look: look, width: 26).padding(.top, 2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    said.padding(.horizontal, 13).padding(.vertical, 10)
                        .background(p.theirs ?? Tone.pill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    copy
                }
                Spacer(minLength: 24)
            }
            .contentShape(Rectangle()).onHover { near = $0 }
        }
    }

    /// The log's left column: who said it, in a fixed width so the words line up.
    private func who(_ name: String, _ color: Color) -> some View {
        Text(name).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(color).lineLimit(1).truncationMode(.tail)
            .frame(width: 66, alignment: .trailing)
    }
}

/// How an offer looks, alone or in a group.
private extension BuddyChat.Offer {
    var habit: Bool { if case .habit = change { true } else { false } }
    /// "Đọc sách rồi": the offer logs a habit done.
    var logs: Bool { if case .habit(let o, _) = change { o.contains(#""do":"log""#) } else { false } }
    /// What the button that accepts it says.
    var press: String { logs ? L("Log it", "Ghi nhận") : habit ? L("Apply", "Áp dụng") : L("Change", "Đổi") }
    var icon: String {
        switch state { case .open: habit ? "leaf" : "slider.horizontal.3"; case .done: "checkmark"; case .skipped: "minus"; case .failed: "exclamationmark.triangle" }
    }
    @MainActor var tint: Color {
        switch state { case .open: Tone.accent; case .done: Tone.ok; case .skipped: Tone.quiet; case .failed: Tone.warn }
    }
    var outcome: String? {
        switch state { case .open: nil; case .done: L("Done", "Đã đổi"); case .skipped: L("Left as it was", "Đã bỏ qua"); case .failed: L("Not changed", "Chưa đổi được") }
    }
}

/// A setting the answer offers to change: nothing happens until the person presses Change, and it says afterwards what came of it.
private struct OfferCard: View {
    var offer: BuddyChat.Offer, take: (BuddyChat.Offer.ID, Bool) -> Void
    private var theme: BuddyTheme { BuddyTheme.now }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: offer.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(offer.tint).frame(width: 16).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(offer.change.title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if let done = offer.outcome { Text(done).font(.system(size: 11)).foregroundStyle(offer.state == .failed ? Tone.warn : Tone.quiet) }
            }
            Spacer(minLength: 6)
            if offer.state == .open {
                Choice(offer.logs ? L("Not this one", "Không phải việc này") : L("Not now", "Thôi"), raised: theme != .glass) { take(offer.id, false) }
                Choice(offer.press, main: true) { take(offer.id, true) }
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6)
        .background(theme == .warm ? Tone.solid : Tone.pill, in: RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous).strokeBorder(offer.state == .open ? Tone.line : .clear))
        .accessibilityElement(children: .contain).accessibilityLabel(offer.habit ? L("Offered change to your habits", "Đề xuất đổi thói quen") : L("Offered change", "Đề xuất đổi cài đặt"))
    }
}

/// An answer as the model meant it: headings, lists, code.
private struct Answer: View {
    var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(BuddyText.pieces(text).enumerated()), id: \.offset) { i, p in
                switch p {
                // The first sentence is the answer itself: a touch heavier, when it is short enough to be one.
                case .text(let s): words(s).fontWeight(i == 0 && s.count <= 160 ? .medium : .regular)
                case .table(let head, let rows, let numbers): if !head.isEmpty { TableBox(head: head, rows: rows, numbers: numbers) }
                case .note(let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "lightbulb").foregroundStyle(Tone.quiet).accessibilityHidden(true)
                        words(s)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tone.pill, in: RoundedRectangle(cornerRadius: 10))
                case .heading(let s): words(s).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                case .item(let mark, let depth, let s):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(mark).monospacedDigit().foregroundStyle(Tone.quiet).frame(minWidth: 14, alignment: .trailing)
                        words(s)
                    }
                    .padding(.leading, CGFloat(depth) * 14)
                case .code(let s): CodeBox(code: s)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func words(_ s: String) -> some View { Text(BuddyText.inline(s)).lineSpacing(4).tint(Tone.accent).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
}

/// A Markdown table as a table: a header, rows, number columns set right. Wider than the chat, it scrolls sideways.
private struct TableBox: View {
    var head: [String], rows: [[String]], numbers: [Int]
    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    ForEach(head.indices, id: \.self) { i in
                        Text(BuddyText.inline(head[i])).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.quiet)
                            .gridColumnAlignment(numbers.contains(i) ? .trailing : .leading)
                    }
                }
                Divider().overlay(Tone.line)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow { ForEach(row.indices, id: \.self) { j in Text(BuddyText.inline(row[j])).monospacedDigit().tint(Tone.accent) } }
                }
            }
            .textSelection(.enabled).fixedSize().padding(.horizontal, 12).padding(.vertical, 10)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tone.body, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Tone.line))
    }
}

/// The Mac's numbers, drawn by the app above an answer about them: here at once, the same whatever model answers.
private struct FactCards: View {
    var facts: [MacFact]
    private var theme: BuddyTheme { BuddyTheme.now }
    var body: some View { if theme == .dial { one } else { cards } }

    /// Watch dial: the number to look at, large (the first one that needs a look, else the first), and the rest in a line.
    @ViewBuilder private var one: some View {
        let lead = facts.firstIndex { $0.warn != nil } ?? 0
        if facts.indices.contains(lead) {
            let f = facts[lead]
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(f.value).font(.system(size: 42, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    if let w = f.warn {
                        Label("\(f.label) · \(w)", systemImage: "exclamationmark.triangle").font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.warn)
                    } else { Text(f.label).font(.system(size: 12)).foregroundStyle(Tone.quiet) }
                }
                let rest = facts.indices.filter { $0 != lead }.map { facts[$0] }
                if !rest.isEmpty {
                    Text(rest.map { "\($0.label) \($0.value)" + ($0.warn.map { " (\($0))" } ?? "") }.joined(separator: " · "))
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        }
    }

    private var cards: some View {
        HStack(spacing: 6) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.value).font(.system(size: 15, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    Text(f.label).font(.system(size: 11)).foregroundStyle(Tone.quiet).lineLimit(1).truncationMode(.tail)
                    if let w = f.warn {
                        Text(w).font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.warn).lineLimit(1)
                    } else if let share = f.share {
                        GeometryReader { g in
                            Capsule().fill(Tone.line).overlay(alignment: .leading) { Capsule().fill(Tone.accent).frame(width: g.size.width * share) }
                        }
                        .frame(height: 3).padding(.top, 4).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 9).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                .background(theme == .warm ? Tone.solid : Tone.pill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(f.warn == nil ? .clear : Tone.warn.opacity(0.5)))
                .accessibilityElement(children: .ignore).accessibilityLabel("\(f.label) \(f.value)" + (f.warn.map { ", \($0)" } ?? ""))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Two or more offers under one answer: one card, a button for each, and one to apply them all.
private struct OfferGroup: View {
    var offers: [BuddyChat.Offer], take: (BuddyChat.Offer.ID, Bool) -> Void, takeAll: () -> Void
    private var theme: BuddyTheme { BuddyTheme.now }
    private var open: Int { offers.filter { $0.state == .open }.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Offered", "Đề xuất")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Tone.quiet)
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
            ForEach(offers) { o in
                HStack(spacing: 8) {
                    Image(systemName: o.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(o.tint).frame(width: 16).accessibilityHidden(true)
                    Text(o.change.title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    if o.state == .open { Choice(o.press, raised: theme != .glass) { take(o.id, true) } }
                    else if let done = o.outcome { Text(done).font(.system(size: 11)).foregroundStyle(o.state == .failed ? Tone.warn : Tone.quiet) }
                }
                .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 5)
            }
            if open >= 2 {
                HStack {
                    Spacer()
                    Choice(open == 2 ? L("Apply both", "Áp dụng cả hai") : L("Apply all", "Áp dụng tất cả"), main: true, action: takeAll)
                }
                .padding(.horizontal, 6).padding(.bottom, 6).padding(.top, 2)
            }
        }
        .font(.system(size: 13))
        .background(theme == .warm ? Tone.solid : Tone.pill, in: RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous).strokeBorder(open > 0 ? Tone.line : .clear))
        .accessibilityElement(children: .contain).accessibilityLabel(L("\(offers.count) offered changes", "\(offers.count) đề xuất"))
    }
}

/// A new habit being put together: the four parts, what is still missing, and Create once all are there.
private struct DraftCard: View {
    var draft: BuddyChat.Draft, take: (Bool) -> Void
    private var theme: BuddyTheme { BuddyTheme.now }
    private var have: Int { HabitDraft.Part.allCases.count - draft.habit.missing.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("New habit", "Thói quen mới")).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(have)/\(HabitDraft.Part.allCases.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Tone.quiet)
            }
            ForEach(HabitDraft.Part.allCases, id: \.self) { p in
                let v = draft.habit.parts[p]
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: v == nil ? "clock" : "checkmark").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(v == nil ? Tone.warn : Tone.ok).frame(width: 14).accessibilityHidden(true)
                    Text(HabitDraft.name(p)).foregroundStyle(Tone.quiet).frame(width: 112, alignment: .leading)
                    Text(v ?? L("Missing", "Còn thiếu")).foregroundStyle(v == nil ? Tone.warn : Tone.ink).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12.5))
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 6) {
                Spacer()
                switch draft.state {
                case .open:
                    Choice(L("Drop the draft", "Huỷ nháp"), raised: theme != .glass) { take(false) }
                    Choice(L("Create habit", "Tạo thói quen"), main: true) { take(true) }
                        .disabled(!draft.habit.complete).hint(draft.habit.blocked ?? L("Adds it to Personal › Habits", "Thêm vào Cá nhân › Thói quen"))
                case .done: Label(L("Created", "Đã tạo"), systemImage: "checkmark").foregroundStyle(Tone.ok)
                case .skipped: Text(L("Draft dropped", "Đã huỷ nháp")).foregroundStyle(Tone.quiet)
                case .failed: Label(L("Not created", "Chưa tạo được"), systemImage: "exclamationmark.triangle").foregroundStyle(Tone.warn)
                }
            }
            .font(.system(size: 13)).padding(.top, 2)
        }
        .padding(10)
        .background(theme == .warm ? Tone.solid : Tone.pill, in: RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.inner * 0.7, style: .continuous).strokeBorder(Tone.line))
        .accessibilityElement(children: .contain).accessibilityLabel(L("New habit draft, \(have) of 4 parts", "Nháp thói quen mới, đã có \(have) trên 4 ô"))
    }
}

private struct CodeBox: View {
    var code: String
    var body: some View {
        ZStack(alignment: .topTrailing) {
            ScrollView(.horizontal) {
                Text(code).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize().lineSpacing(3).padding(.vertical, 11).padding(.leading, 14).padding(.trailing, 40)
            }
            .scrollIndicators(.automatic)
            CopyButton(L("Copy code", "Chép đoạn code"), code).background(Tone.solid, in: RoundedRectangle(cornerRadius: 10)).padding(5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tone.body, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Tone.line))
    }
}

/// Reads the answer aloud (Vietnamese with the voice kit when it is downloaded, otherwise the macOS voice); pressed
/// again, or while it plays, it stops.
private struct SpeakButton: View {
    var text: String, owner: String
    @State private var playing = false
    var body: some View {
        Button {
            NowSpeaker.shared.toggle(text, owner: owner)
        } label: {
            Image(systemName: playing ? "stop.circle" : "speaker.wave.2").font(.system(size: 12)).foregroundStyle(playing ? Tone.ink : Tone.quiet)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hint(playing ? L("Stop reading", "Dừng đọc") : L("Read aloud", "Đọc to"))
        .accessibilityLabel(playing ? L("Stop reading", "Dừng đọc") : L("Read aloud", "Đọc to"))
        .onAppear { playing = NowSpeaker.shared.owner == owner }
        .onReceive(NotificationCenter.default.publisher(for: NowSpeaker.changed)) { _ in playing = NowSpeaker.shared.owner == owner }
    }
}

/// Turns into a tick for a moment: the only sign that a copy worked.
private struct CopyButton: View {
    var name: String, text: String
    @State private var done = false
    init(_ name: String, _ text: String) { self.name = name; self.text = text }
    var body: some View {
        Button {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
            done = true
            Task { try? await Task.sleep(for: .seconds(1.4)); done = false }
        } label: {
            Image(systemName: done ? "checkmark" : "square.on.square").font(.system(size: 12)).foregroundStyle(done ? Tone.ok : Tone.quiet).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hint(name).accessibilityLabel(done ? L("Copied", "Đã chép") : name)
    }
}

/// The plan, the progress and every question of a task. One place, so there is one thing to read and one thing to press.
private struct TaskCard: View {
    @ObservedObject var chat: BuddyChat
    var run: AgentRun

    /// An icon and a few words; the whole sentence is in the hint.
    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11)).accessibilityHidden(true)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 12)).foregroundStyle(Tone.quiet)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch run.state {
            case .ready:
                title(L("My plan: \(run.plan.steps.count) steps", "Kế hoạch của tôi: \(run.plan.steps.count) bước"))
                steps(run.plan, done: 0, current: nil)
                apps(run.plan)
                if chat.granted.screen && chat.granted.control {
                    HStack(spacing: 12) {
                        fact("camera", L("Screenshots → Anthropic", "Ảnh màn hình → Anthropic"))
                        fact("timer", L("≤ \(AgentRun.maxActions) steps · \(AgentRun.maxMinutes) min", "≤ \(AgentRun.maxActions) bước · \(AgentRun.maxMinutes) phút"))
                        fact("escape", "Esc")
                    }
                    .hint(L("While I work I take screenshots and send them to Anthropic. At most \(AgentRun.maxActions) actions and \(AgentRun.maxMinutes) minutes. Stop me any time with the Stop button or Esc.", "Khi làm, tôi chụp màn hình và gửi ảnh cho Anthropic. Tối đa \(AgentRun.maxActions) thao tác và \(AgentRun.maxMinutes) phút. Dừng lúc nào cũng được bằng nút Dừng hoặc phím Esc."))
                } else {
                    missing
                }
                HStack {
                    Choice(L("Approve and run", "Duyệt và chạy"), main: true) { chat.approve() }.disabled(!(chat.granted.screen && chat.granted.control))
                    Choice(L("Twin", "Phân thân")) { chat.approve(twin: true) }.disabled(!(chat.granted.screen && chat.granted.control))
                        .hint(L("A tiny buddy does it in the background. You keep using the Mac.", "Một buddy tí hon làm ở nền, bạn vẫn dùng máy."))
                    Choice(L("Not now", "Bỏ qua")) { run.stop() }
                }
            case .running:
                steps(run.plan, done: run.step, current: run.step)
                progress
            case .waiting(let ask):
                question(ask)
            case .ended: EmptyView()
            }
        }
        .font(.system(size: 13))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tone.body, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Tone.line)).padding(16)
    }

    private var progress: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if !run.now.isEmpty { Text(L("Just now: ", "Vừa xong: ") + run.now).lineLimit(1) }
                Text(L("\(run.actions)/\(AgentRun.maxActions) actions", "\(run.actions)/\(AgentRun.maxActions) thao tác") + " · " + CallWords.clock(run.seconds) + "/" + CallWords.clock(AgentRun.maxSeconds)).monospacedDigit().foregroundStyle(Tone.quiet)
            }
            Spacer()
            Choice(L("Stop", "Dừng")) { run.stop() }
            if chat.escapeWorks { Text("Esc").font(.system(size: 11)).foregroundStyle(Tone.quiet).padding(.horizontal, 5).padding(.vertical, 2).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Tone.line)) }
        }
    }

    @ViewBuilder private func question(_ ask: AgentRun.Ask) -> some View {
        switch ask {
        case .action(let what, let why):
            title(L("May I \(what)?", "Cho tôi \(what) nhé?")); Text(why).fixedSize(horizontal: false, vertical: true)
            buttons(L("Allow this time", "Cho phép lần này"), no: L("Don't allow", "Không cho"))
        case .app(let name):
            title(L("May I use \(name)?", "Cho tôi dùng \(name) nhé?")); quiet(L("It isn't in the plan you approved. Your yes lasts until this task ends.", "App này không có trong kế hoạch bạn duyệt. Đồng ý thì tôi dùng tới khi xong việc này."))
            buttons(L("Allow", "Cho phép"), no: L("Don't allow", "Không cho"))
        case .blocked(let why):
            title(L("I'm not allowed to do this part", "Phần này tôi không được làm")); Text(why).fixedSize(horizontal: false, vertical: true)
            quiet(L("Do it yourself, then let me go on.", "Bạn tự làm phần này rồi cho tôi làm tiếp."))
            HStack { Choice(L("Go on", "Làm tiếp"), main: true) { run.answer(.yes) }; Choice(L("Stop the task", "Dừng việc")) { run.stop() } }
        case .failed(let step, let why):
            title(L("This step failed twice", "Bước này hỏng hai lần")); if !step.isEmpty { Text(step) }; quiet(why)
            HStack { Choice(L("Try again", "Thử lại"), main: true) { run.answer(.yes) }; Choice(L("Stop the task", "Dừng việc")) { run.stop() } }
        case .touched:
            title(L("You're using the Mac, so I let go", "Bạn đang dùng máy nên tôi dừng tay"))
            quiet(L("Finish what you're doing, then let me go on.", "Bạn làm xong rồi cho tôi làm tiếp."))
            HStack { Choice(L("Go on", "Làm tiếp"), main: true) { run.answer(.yes) }; Choice(L("Stop the task", "Dừng việc")) { run.stop() } }
        case .plan(let p, let why):
            title(L("The plan has to change: \(p.steps.count) steps", "Cần đổi kế hoạch: \(p.steps.count) bước")); quiet(why)
            steps(p, done: 0, current: nil); apps(p)
            HStack { Choice(L("Approve the new plan", "Duyệt kế hoạch mới"), main: true) { run.answer(.yes) }; Choice(L("Stop the task", "Dừng việc")) { run.stop() } }
        case .question(let q):
            title(q)
            HStack { quiet(L("Answer below, or stop.", "Trả lời ở ô dưới, hoặc dừng.")); Spacer(); Choice(L("Stop the task", "Dừng việc")) { run.stop() } }
        }
    }

    private func buttons(_ yes: String, no: String) -> some View {
        HStack {
            Choice(yes, main: true) { run.answer(.yes) }
            if run.remembers { Choice(L("Always allow", "Luôn cho phép")) { run.answer(.always) }.hint(L("I won't ask about this again.", "Lần sau không hỏi lại việc này.")) }
            Choice(no) { run.answer(.no) }; Spacer(); Choice(L("Stop the task", "Dừng việc")) { run.stop() }
        }
    }

    private var missing: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("I still need a macOS permission for this:", "Để làm việc này, macOS cần bạn cấp quyền:"), systemImage: "exclamationmark.triangle").foregroundStyle(Tone.warn)
            if !chat.granted.screen { HStack { Text(L("Screen Recording", "Ghi màn hình")); Spacer(); Choice(L("Grant…", "Cấp quyền…")) { Permissions.request(.screen) } } }
            if !chat.granted.control { HStack { Text(L("Accessibility", "Trợ năng")); Spacer(); Choice(L("Grant…", "Cấp quyền…")) { Permissions.request(.accessibility) } } }
            HStack { quiet(L("macOS may ask to reopen Dev Buddy.", "macOS có thể yêu cầu mở lại Dev Buddy.")); Spacer(); Choice(L("Check again", "Kiểm tra lại")) { chat.checkAccess() } }
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true) }
    private func quiet(_ s: String) -> some View { Text(s).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true) }
    private func apps(_ p: AgentPlan) -> some View { Text(L("Apps: ", "Dùng app: ") + p.apps.joined(separator: ", ")) }

    private func steps(_ p: AgentPlan, done: Int, current: Int?) -> some View {
        StepList(plan: p, done: done, current: current, room: chat.granted.screen && chat.granted.control ? 180 : 120)
    }
}

/// Takes the height its steps need, up to `room`, then scrolls: the steps never disappear and the buttons never leave the window.
private struct StepList: View {
    var plan: AgentPlan, done: Int, current: Int?, room: CGFloat
    @State private var height: CGFloat = 60

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(plan.steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Group {
                            if i < done { Image(systemName: "checkmark").foregroundStyle(Tone.ok).accessibilityLabel(L("Done", "Xong")) }
                            else if i == current { Image(systemName: "arrow.right").foregroundStyle(Tone.accent).accessibilityLabel(L("Now", "Đang làm")) }
                            else { Text("\(i + 1).").monospacedDigit().foregroundStyle(Tone.quiet) }
                        }
                        .frame(width: 20, alignment: .trailing)
                        Text(s).fontWeight(i == current ? .semibold : .regular).foregroundStyle(i < done ? Tone.quiet : Tone.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollIndicators(height > room ? .visible : .never)
        .frame(height: min(height, room))
    }
}

// MARK: Choosing a character

struct Portrait: View {
    var look: BuddyLook, width: CGFloat
    /// Drawing one takes a few milliseconds, and the chat shows the same one beside every answer.
    @MainActor private static var drawn: [BuddyLook: CGImage] = [:]
    private var picture: CGImage? {
        if let i = Self.drawn[look] { return i }
        let i = BuddyArt.portrait(look, scale: 1.2)
        Self.drawn[look] = i
        return i
    }
    var body: some View {
        if let image = picture {
            Image(decorative: image, scale: 1).resizable().interpolation(.high).frame(width: width, height: width * BuddyArt.size.height / BuddyArt.size.width)
        }
    }
}

/// Every character and its colours, the flat and the solid ones on a tab each. A click shows on the buddy at once.
private struct LookPicker: View {
    var now: BuddyLook, pick: (BuddyLook) -> Void, done: () -> Void
    @State private var solid: Bool
    init(now: BuddyLook, pick: @escaping (BuddyLook) -> Void, done: @escaping () -> Void) {
        self.now = now; self.pick = pick; self.done = done
        _solid = State(initialValue: now.character.solid)
    }
    private var shown: [BuddyCharacter] { BuddyCharacter.allCases.filter { $0.solid == solid } }

    private func tab(_ deep: Bool, _ title: String) -> some View {
        Button { solid = deep } label: {
            Text(title).font(.system(size: 12, weight: solid == deep ? .semibold : .medium)).foregroundStyle(solid == deep ? Tone.ink : Tone.quiet)
                .frame(maxWidth: .infinity, minHeight: 28).background(solid == deep ? Tone.pill : .clear, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(solid == deep ? [.isSelected, .isButton] : .isButton)
    }

    private func tile(_ look: BuddyLook, _ name: String, on: Bool, width: CGFloat) -> some View {
        Button { pick(look) } label: {
            VStack(spacing: 1) { Portrait(look: look, width: width); Text(name).font(.system(size: 11, weight: on ? .semibold : .regular)).lineLimit(1) }
                .frame(maxWidth: .infinity).padding(.vertical, 4)
                .background(on ? Tone.pill : .clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Tone.accent : .clear, lineWidth: 1.5)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) { tab(false, "2D"); tab(true, "3D") }.padding(.top, BuddyTheme.now == .compact ? 8 : 0)
            // Only the characters scroll, when they are too many: the colours and the button below always stay in the window.
            // It opens at the chosen one, however far down the list.
            ScrollViewReader { list in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 4) {
                        ForEach(shown, id: \.self) { c in tile(BuddyLook(character: c), c.name, on: c == now.character, width: 78) }
                    }
                    .padding(1)   // the ring around the chosen one
                }
                .scrollBounceBehavior(.basedOnSize)
                .onAppear { list.scrollTo(now.character) }
            }
            .id(solid)
            Divider().overlay(Tone.line)
            HStack(spacing: 6) { ForEach(BuddyArt.tints, id: \.self) { t in tile(BuddyLook(character: now.character, tint: t), BuddyCatalog.tintName(t), on: t == now.tint, width: 60) } }
            HStack { Spacer(); Choice(L("Done", "Xong"), main: true, action: done) }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
    }
}

// MARK: Small parts

struct Choice: View {
    /// `raised`: on a grey ground, where a grey button would vanish.
    var title: String, main: Bool, raised: Bool, action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, main: Bool = false, raised: Bool = false, action: @escaping () -> Void) { self.title = title; self.main = main; self.raised = raised; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(main ? .semibold : .regular).lineLimit(1).padding(.horizontal, 10).frame(minHeight: 28)
                .foregroundStyle(main ? Tone.onFill : Tone.ink)
                .background(main ? Tone.fill : raised ? Tone.card : Tone.pill, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
    }
}

struct IconButton: View {
    var icon: String, name: String, action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ icon: String, _ name: String, action: @escaping () -> Void) { self.icon = icon; self.name = name; self.action = action }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.quiet)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.45).hint(name).accessibilityLabel(name)
    }
}

/// A row that drifts left slowly and comes round again, when it is wider than its room. Held still under the pointer and with
/// Reduce Motion, where it scrolls by hand instead. The second copy is only for the eye.
/// While it drifts, Core Animation slides a picture of it (`Sliding`); held, the real row stands at the same place and takes the
/// clicks. Redrawing the row for every frame cost a quarter of a core for as long as the chat was open.
private struct Drifting<Content: View>: View {
    var gap: CGFloat
    /// Points a second: slow enough to read.
    var speed: CGFloat = 16
    var stopped = false
    @ViewBuilder var content: () -> Content
    @State private var one: CGFloat = 0
    @State private var lane: CGFloat = 0
    @State private var hovering = false
    @State private var start = Date()
    @State private var heldAt: Date?
    @State private var held: TimeInterval = 0
    @State private var frozen: Date?
    @State private var tall: CGFloat = 32
    @Environment(\.accessibilityReduceMotion) private var still
    private static var edge: CGFloat { 16 }

    private func row(at date: Date) -> some View {
        let t = date.timeIntervalSince(start) - held
        let x = -(CGFloat(t) * speed).truncatingRemainder(dividingBy: one + gap)
        // In an overlay, so the long row never widens the chat: wider, it pushed the AI picker off the window.
        return Color.clear.frame(maxWidth: .infinity).frame(height: tall).overlay(alignment: .leading) {
            HStack(spacing: gap) { content(); content().accessibilityHidden(true) }.fixedSize().offset(x: x + Self.edge)
        }
    }

    var body: some View {
        let moves = !still && lane > 0 && one > lane - Self.edge * 2
        Group {
            if moves {
                Group {
                    if stopped || hovering {
                        row(at: frozen ?? heldAt ?? Date())
                    } else {
                        Color.clear.frame(maxWidth: .infinity).frame(height: tall).overlay {
                            Sliding(content: HStack(spacing: gap) { content(); content().accessibilityHidden(true) }.fixedSize(),
                                    size: CGSize(width: one * 2 + gap, height: tall), lap: one + gap, speed: speed, since: start.addingTimeInterval(held), inset: Self.edge) { heldAt = heldAt ?? Date(); hovering = true }
                        }
                        .contentShape(Rectangle())   // the whole lane notices the pointer, gaps too
                    }
                }
                .onChange(of: stopped) { _, s in
                    if s { frozen = Date(); heldAt = heldAt ?? frozen } else if let f = frozen { held += Date().timeIntervalSince(f); frozen = nil; heldAt = nil }
                }
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                             .init(color: .black, location: 0.94), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            } else {
                ScrollView(.horizontal) { content().padding(.horizontal, Self.edge) }.scrollIndicators(.never)
            }
        }
        .background { content().fixedSize().hidden().onGeometryChange(for: CGSize.self) { $0.size } action: { one = $0.width; tall = $0.height }.frame(width: 0) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { lane = $0 }
        .onHover { h in
            if h { heldAt = Date() } else if let a = heldAt { held += Date().timeIntervalSince(a); heldAt = nil }
            hovering = h
        }
    }
}

/// The drifting row as one layer moved by Core Animation: nothing is laid out or drawn between two frames.
private struct Sliding<Content: View>: NSViewRepresentable {
    var content: Content, size: CGSize
    /// Points until the second copy stands where the first began.
    var lap: CGFloat, speed: CGFloat
    /// When the row stood at its start: the same clock as `Drifting.row(at:)`, so holding it does not make it jump.
    var since: Date
    var inset: CGFloat
    /// Puts the real row in place of the picture, as the pointer does.
    var hold: () -> Void

    final class Host: NSView {
        private let inner: NSHostingView<Content>
        private var hold: () -> Void = {}
        private var run: (lap: CGFloat, speed: CGFloat, since: Date)?
        init(_ content: Content) {
            inner = NSHostingView(rootView: content)
            super.init(frame: .zero)
            wantsLayer = true
            inner.sizingOptions = []
            addSubview(inner)
        }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        // The pointer brings the real row, which takes the click. When the row came up under a pointer that lay still, nobody
        // noticed the pointer: the click brings the real row and is then given to it.
        override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with up: NSEvent) {
            guard let window, bounds.contains(convert(up.locationInWindow, from: nil)) else { return }
            hold()
            DispatchQueue.main.async {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: up.locationInWindow, modifierFlags: up.modifierFlags, timestamp: up.timestamp,
                                                  windowNumber: up.windowNumber, context: nil, eventNumber: up.eventNumber, clickCount: 1, pressure: 1) { window.sendEvent(e) }
                }
            }
        }
        func show(_ s: Sliding) {
            inner.rootView = s.content; hold = s.hold
            let f = NSRect(origin: NSPoint(x: s.inset, y: 0), size: s.size)
            if inner.frame != f { inner.frame = f }
            guard run?.lap != s.lap || run?.speed != s.speed || run?.since != s.since else { return }
            run = (s.lap, s.speed, s.since); slide()
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); slide() }
        private func slide() {
            guard window != nil, let run, run.lap > 0, let layer = inner.layer else { return }
            let a = CABasicAnimation(keyPath: "transform.translation.x")
            a.fromValue = 0; a.toValue = -run.lap; a.duration = Double(run.lap / run.speed)
            a.repeatCount = .infinity; a.isRemovedOnCompletion = false
            let gone = Date().timeIntervalSince(run.since).truncatingRemainder(dividingBy: a.duration)
            a.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - gone
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            layer.add(a, forKey: "slide")
        }
    }

    func makeNSView(context: Context) -> Host { Host(content) }
    func updateNSView(_ v: Host, context: Context) { v.show(self) }
    func sizeThatFits(_ p: ProposedViewSize, nsView: Host, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions() }
}
