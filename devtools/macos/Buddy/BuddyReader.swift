import AppKit
import SwiftUI

// Reading a headline here instead of in the browser: one quiet window that takes the place of the list and gives it back. The page
// is fetched (ReadFetch), its article taken out (ReadArticle) and drawn as text (ReadText). What cannot be drawn whole is shown as the
// paper's own page in the same window (ReadSite). Nothing of what is read is kept, logged, or shown to an AI.

/// Whether headlines open here. Kept with the choices about the news.
enum ReadHere {
    private static let key = "buddy.out.reader"
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    static func can(_ link: String) -> Bool { page(link) != nil }
    static func page(_ link: String) -> URL? { WebText.link(link).flatMap(PublicPlace.url) }
    /// The person's own browser. A test puts something else here.
    @MainActor static var browser: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Whether to look for an article at all. Google hides the paper's address behind a script, a film is no text, and a project's
    /// page is no article: these are shown as pages at once.
    static func text(_ link: String) -> Bool {
        guard let h = page(link)?.host?.lowercased() else { return false }
        return !["news.google.com", "youtube.com", "youtu.be", "github.com", "x.com", "twitter.com", "facebook.com", "tiktok.com"].contains { h == $0 || h.hasSuffix("." + $0) }
    }
}

/// Articles read, or being read, for as long as the reader may want them back: a few, in memory only.
@MainActor final class ReadShelf {
    static let shared = ReadShelf()
    static let most = 8, keeps = 900.0
    private var jobs: [String: (task: Task<Article.Result, Never>, at: Double)] = [:]

    func want(_ link: String, ahead: Bool = false) -> Task<Article.Result, Never>? {
        guard ReadHere.text(link), let u = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let now = Date().timeIntervalSince1970
        if let j = jobs[link], now - j.at < Self.keeps { return j.task }
        while jobs.count >= Self.most, let old = jobs.min(by: { $0.value.at < $1.value.at }) { jobs[old.key] = nil }
        let t = Task.detached(priority: ahead ? .utility : .userInitiated) { () -> Article.Result in
            switch await ReadFetch.shared.get(u, ahead: ahead) {
            case .ok(let p): Article.read(p.data, charset: p.charset, url: p.url)
            case .refused: .no(.refused)
            case .offline: .no(.offline)
            }
        }
        jobs[link] = (t, now)
        // What failed for want of a network, or because data is dear, is asked for again next time.
        Task { if case .no(let w) = await t.value, w == .offline || w == .refused, jobs[link]?.task == t { jobs[link] = nil } }
        return t
    }
    func forget() { jobs = [:] }
    /// For a test: what a link gives, without a network.
    func pretend(_ link: String, _ r: Article.Result) { jobs[link] = (Task { r }, Date().timeIntervalSince1970) }
}

@MainActor final class ReaderModel: ObservableObject {
    enum Stage: Equatable { case loading, article(Article), no(Article.Why) }
    @Published private(set) var list: [Headline] = []
    @Published private(set) var at = 0
    @Published private(set) var stage = Stage.loading
    /// The paper's own page, when that is what is shown.
    @Published private(set) var site: ReadSite?
    @Published var step = ReadText.usual { didSet { UserDefaults.standard.set(step, forKey: "buddy.out.readerSize"); site?.zoom = zoom } }
    var back: () -> Void = {}
    var backTo = ""
    /// The window's room: a paper's page is made for a wider one than a column of text.
    var room: (_ page: Bool) -> Void = { _ in }
    private var turn = 0, chosen = false

    init() { if let s = UserDefaults.standard.object(forKey: "buddy.out.readerSize") as? Int, ReadText.sizes.indices.contains(s) { step = s } }

    var now: Headline? { list.indices.contains(at) ? list[at] : nil }
    var following: Headline? { list.indices.contains(at + 1) ? list[at + 1] : nil }
    var size: CGFloat { ReadText.sizes[step] }
    private var zoom: CGFloat { size / ReadText.sizes[ReadText.usual] }

    func show(_ h: Headline, in all: [Headline]) {
        list = all.filter { $0.link == h.link || ReadHere.can($0.link) }
        at = list.firstIndex { $0.link == h.link } ?? 0
        load(pressed: true)
    }
    func go(_ by: Int) { guard list.indices.contains(at + by) else { return }; at += by; load() }
    /// `pressed`: this very headline was chosen, not come by with the arrows.
    func load(pressed: Bool = false) {
        turn += 1; chosen = pressed
        let mine = turn
        leave()
        guard let h = now, let job = ReadShelf.shared.want(h.link) else { stage = .no(.none); page(); return }
        stage = .loading
        Task {
            let r = await job.value
            guard mine == turn else { return }   // gone on meanwhile
            switch r { case .whole(let a): stage = .article(a); room(false); case .no(.locked): shut(.locked); case .no(let w): stage = .no(w); if w != .offline { page() } }
        }
    }
    /// The paper's own page in place of the text.
    func page() {
        guard site == nil, let u = now.flatMap({ ReadHere.page($0.link) }) else { return }
        let s = ReadSite(u); s.zoom = zoom; site = s; room(true)
        s.shut = { [weak self, weak s] in if let self, let s, self.site === s { self.shut(.refused) } }
    }
    /// For subscribers, or not let in here: the person's browser has their sign-ins, this window has none. The headline that was
    /// pressed goes there at once and the list comes back; one come by with the arrows says so and waits, so no window jumps up.
    private func shut(_ w: Article.Why) {
        leave()
        if case .article = stage { room(false); return }   // the words are here: only the page was not to be had
        if chosen { browser(); back(); return }
        room(false); stage = .no(w)
    }
    private func leave() { site?.end(); site = nil }
    /// Between the text and the page. Without a text there is only the page.
    func turnOver() { if site == nil { page() } else if case .article = stage { leave(); room(false) } }
    var turns: Bool { if case .article = stage { true } else { false } }
    /// Far enough into this one that the next is likely.
    func near() { if let n = following { _ = ReadShelf.shared.want(n.link, ahead: true) } }
    func bigger(_ by: Int) { step = by == 0 ? ReadText.usual : min(max(step + by, 0), ReadText.sizes.count - 1) }
    func browser() { if let u = site?.here ?? now.flatMap({ WebText.link($0.link) }) { ReadHere.browser(u) } }
    /// The window is gone: nothing is held.
    func clear() { turn += 1; leave(); list = []; at = 0; stage = .loading }

    func from(_ a: Article?) -> String {
        guard let h = now else { return "" }
        let day = (a?.at ?? h.at).map { t -> String in
            let f = DateFormatter(); f.locale = Locale(identifier: Lang.current == .vi ? "vi_VN" : "en_GB"); f.dateFormat = Lang.current == .vi ? "HH:mm, d/M/yyyy" : "HH:mm, d MMM yyyy"
            return f.string(from: Date(timeIntervalSince1970: t))
        }
        return [h.source.isEmpty ? URL(string: h.link)?.host?.replacingOccurrences(of: "www.", with: "") : h.source, day].compactMap { $0 }.joined(separator: " · ")
    }
    /// When neither the text nor the page came.
    static func words(_ w: Article.Why) -> String { w == .offline ? L("The paper does not answer.", "Báo chưa trả lời.") : w == .locked ? L("This one is for the paper's subscribers.", "Bài này cần đăng nhập hoặc trả phí.") : L("This page can only be opened in the browser.", "Trang này chỉ mở được bằng trình duyệt.") }
    /// For a test picture.
    func pretend(_ l: [Headline], _ s: Stage, paged: Bool = false) { turn += 1; leave(); list = l; at = 0; stage = s; if paged { page() } }
}

// MARK: The window

/// Takes the keyboard without making Dev Buddy the active app, like the list it stands in for. Its edges can be pulled.
final class ReadPanel: NSPanel {
    var press: (NSEvent) -> Bool = { _ in false }
    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 600, height: 760), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        isFloatingPanel = true; level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear; isOpaque = false; hasShadow = true
        hidesOnDeactivate = false; canHide = false; isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        minSize = CGSize(width: 440, height: 400)
        title = L("Reading", "Đọc báo")
    }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) { if e.type == .keyDown, press(e) { return }; super.sendEvent(e) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { press(e) || super.performKeyEquivalent(with: e) }
}

@MainActor final class BuddyReader: NSObject, NSWindowDelegate {
    let model = ReaderModel()
    private var panel: ReadPanel?
    var spot: (CGSize) -> CGPoint? = { _ in nil }
    /// The reader came up: the other windows step aside.
    var onOpen: () -> Void = {}
    var visible: Bool { panel?.isVisible == true }
    var frame: CGRect? { visible ? panel?.frame : nil }
    private static let sizeKey = "buddy.out.readerWindow", pageKey = "buddy.out.readerPageWindow"
    /// Where the window stood with the text, and where it was put for a page: unmoved since, it goes back to the very same place.
    private var stood: (text: CGRect, page: CGRect)?
    private static func kept(_ k: String, or s: CGSize) -> CGSize { (UserDefaults.standard.array(forKey: k) as? [Double]).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil } ?? s }
    private func room(_ page: Bool) {
        guard let p = panel, page != (stood != nil), let area = p.screen?.visibleFrame ?? NSScreen.main?.visibleFrame else { return }
        let was = p.frame
        if !page, let s = stood, s.page == was { stood = nil; p.setFrame(s.text, display: true); return }
        let want = page ? Self.kept(Self.pageKey, or: CGSize(width: 1040, height: was.height)) : Self.kept(Self.sizeKey, or: CGSize(width: 600, height: 760))
        let size = CGSize(width: min(max(want.width, p.minSize.width), area.width - 40), height: min(max(want.height, p.minSize.height), area.height - 24))
        // About the same middle and the same top, and all of it on the screen.
        let to = CGRect(x: min(max(was.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8), y: max(was.maxY - size.height, area.minY + 8), width: size.width, height: size.height)
        p.setFrame(to, display: true)
        stood = page ? (was, p.frame) : nil
    }

    /// False: this one is for the browser. `back` brings back what the headline was pressed in.
    func open(_ h: Headline, in all: [Headline], back: @escaping () -> Void) -> Bool {
        guard ReadHere.on, ReadHere.can(h.link), NSApp.currentEvent?.modifierFlags.contains(.command) != true else { return false }
        model.back = { [weak self] in self?.close(); back() }
        if panel == nil {
            let p = ReadPanel()
            p.delegate = self
            p.press = { [weak self] in self?.press($0) ?? false }
            panel = p
        }
        guard let p = panel else { return false }
        let area = (p.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let kept = Self.kept(Self.sizeKey, or: CGSize(width: 600, height: 760))
        let was = p.isVisible
        if !was { p.setContentSize(CGSize(width: min(max(kept.width, p.minSize.width), area.width - 40), height: min(max(kept.height, p.minSize.height), area.height - 24))) }
        if !was, let o = spot(p.frame.size) { p.setFrameOrigin(o) }
        model.room = { [weak self] in self?.room($0) }
        model.show(h, in: all)
        dress(p)
        onOpen()
        p.makeKeyAndOrderFront(nil)
        return true
    }
    private func dress(_ p: ReadPanel) {
        p.appearance = BuddyTheme.now.appearance
        let host = ChatHost(rootView: ReaderView(m: model))
        host.sizingOptions = []   // the window has its size from the person, never from the words
        p.contentView = host
    }
    func restyle() { if let panel, panel.isVisible { dress(panel) } }
    func close() {
        guard let panel else { return }
        panel.orderOut(nil); panel.contentView = nil; self.panel = nil; stood = nil; model.room = { _ in }
        model.clear(); model.back = {}
    }
    func windowDidEndLiveResize(_ n: Notification) { if let s = panel?.frame.size { UserDefaults.standard.set([Double(s.width), Double(s.height)], forKey: stood == nil ? Self.sizeKey : Self.pageKey) } }

    private func press(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown else { return false }
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift]), key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods.subtracting(.shift) == .command {
            switch key {
            case "+", "=": model.bigger(1)
            case "-", "_": model.bigger(-1)
            case "0": model.bigger(0)
            case "o": model.browser()
            case "r" where mods.contains(.shift): model.turnOver()
            case "w": close()
            case "[": if model.site?.back() != true { model.back() }
            case "v" where model.site != nil: NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            case "x" where model.site != nil: NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
            // Without a menu bar of its own the window has nobody to hand these to.
            case "c": NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            case "a": NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            default: return false
            }
            return true
        }
        guard mods.subtracting(.shift).isEmpty else { return false }
        if let s = model.site, s.view != nil, case .shown = s.stage { return press(e.keyCode, plain: mods.isEmpty, on: s) }
        switch e.keyCode {
        case 53: model.back()
        case 123: model.go(-1)
        case 124: model.go(1)
        case 36:
            if let s = model.site { guard case .failed = s.stage else { return false }; s.again() } else { guard case .no(let w) = model.stage else { return false }; if w == .offline { model.load() } else { model.browser() } }
        default: return ReadScroll.move(panel?.contentView, e.keyCode, shift: mods.contains(.shift))
        }
        return true
    }
    /// On the paper's own page the keys are the page's. The three that lead away do so only when nobody is writing in it; Esc first
    /// leaves the box that is written in, so a half-typed sign-in is not lost to one key.
    private func press(_ key: UInt16, plain: Bool, on s: ReadSite) -> Bool {
        guard plain, [53, 123, 124].contains(key) else { return false }
        Task { [weak self] in
            let writing = await s.writing()
            guard let self, self.model.site === s else { return }
            switch key {
            case 53: if writing { s.leaveBox() } else { self.model.back() }
            case 123: if !writing { self.model.go(-1) }
            default: if !writing { self.model.go(1) }
            }
        }
        return key == 53
    }
}

/// Space, arrows, Home and End move the page wherever the focus is.
@MainActor enum ReadScroll {
    static func find(_ v: NSView?) -> NSScrollView? {
        guard let v else { return nil }
        if let s = v as? NSScrollView, s.documentView is ReadTextView { return s }
        return v.subviews.lazy.compactMap { find($0) }.first
    }
    static func move(_ root: NSView?, _ key: UInt16, shift: Bool) -> Bool {
        guard let s = find(root), let d = s.documentView else { return false }
        let page = s.contentView.bounds.height, y = s.contentView.bounds.minY, by: CGFloat
        switch key {
        case 49: by = shift ? -(page - 60) : page - 60
        case 121: by = page - 60
        case 116: by = -(page - 60)
        case 125: by = 60
        case 126: by = -60
        case 115: by = -y
        case 119: by = d.frame.height
        default: return false
        }
        let to = max(0, min(y + by, d.frame.height - page))
        if abs(by) > 60, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.18; s.contentView.animator().setBoundsOrigin(CGPoint(x: 0, y: to)) }
        } else { s.contentView.setBoundsOrigin(CGPoint(x: 0, y: to)) }
        s.reflectScrolledClipView(s.contentView)
        return true
    }
}

// MARK: How it looks

struct ReaderView: View {
    @ObservedObject var m: ReaderModel
    private static let edge: CGFloat = 6
    /// The sheet's corner runs along the window's.
    static var round: CGFloat { max(4, BuddyTheme.now.inner - edge) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ReadBarButton("chevron.left", L("Back: Esc", "Quay lại: Esc"), says: m.backTo) { m.back() }.accessibilityLabel(L("Back to \(m.backTo)", "Quay lại \(m.backTo)"))
                Spacer(minLength: 8)
                if m.list.count > 1 {
                    ReadBarButton("arrow.left", L("Previous: ←", "Bài trước: ←")) { m.go(-1) }.disabled(m.at == 0)
                    ReadBarButton("arrow.right", L("Next: →", "Bài tiếp: →")) { m.go(1) }.disabled(m.following == nil)
                        .onHover { if $0 { m.near() } }
                    Color.clear.frame(width: 6, height: 1)
                }
                if m.turns {
                    ReadBarButton(m.site == nil ? "macwindow" : "text.alignleft", m.site == nil ? L("The paper's page: ⇧⌘R", "Trang của báo: ⇧⌘R") : L("Only the text: ⇧⌘R", "Chỉ chữ: ⇧⌘R")) { m.turnOver() }
                }
                ReadBarButton("safari", L("Open in the browser: ⌘O", "Mở trong trình duyệt: ⌘O")) { m.browser() }
            }
            .padding(.horizontal, 10).frame(height: 56)
            // In the middle of the window; in a narrow one in the room between the two sides.
            .overlay { if let s = m.site { GeometryReader { g in ReadPlace(s: s).padding(.leading, g.size.width < 620 ? 118 : 200).padding(.trailing, 200).frame(width: g.size.width, height: g.size.height) } } }
            ZStack {
                if let s = m.site { ReadSiteFace(s: s, waiting: waiting, sorry: { sorry($0, on: s) }).id(ObjectIdentifier(s)) } else { switch m.stage {
                case .loading: waiting
                case .article(let a): ReadPage(article: a, from: m.from(a), size: m.size, next: m.following?.title, near: { m.near() }, go: { m.go(1) }, page: { m.page() }).id(m.now?.link)
                case .no(let w): sorry(w)
                } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BuddyTheme.now.reader.sheet)
            .clipShape(RoundedRectangle(cornerRadius: Self.round, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Self.round, style: .continuous).strokeBorder(Tone.ink.opacity(0.07)).allowsHitTesting(false))
            .padding([.horizontal, .bottom], Self.edge)
        }
        .foregroundStyle(Tone.ink).buddyHints()
        .background(BuddyTheme.now.reader.frame)
        .clipShape(RoundedRectangle(cornerRadius: BuddyTheme.now.inner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: BuddyTheme.now.inner, style: .continuous).strokeBorder(Tone.ink.opacity(0.12)).allowsHitTesting(false))
        .environment(\.colorScheme, BuddyTheme.now.scheme)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Reading", "Đọc báo"))
    }

    private var column: CGFloat { ReadText.column(m.size) }
    /// The title is known already: it stands where it will stay, and the words come under it.
    private var top: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(m.now?.title ?? "").font(.system(size: (m.size * 1.6).rounded(), weight: .semibold)).lineSpacing(m.size * 0.1).fixedSize(horizontal: false, vertical: true)
            Text(m.from(nil)).font(.system(size: 13)).foregroundStyle(Tone.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var waiting: some View {
        VStack(alignment: .leading, spacing: 14) {
            top.padding(.bottom, 10)
            ForEach(0..<5, id: \.self) { i in RoundedRectangle(cornerRadius: 5).fill(Tone.pill).frame(height: 12).padding(.trailing, [0, 30, 12, 60, 180][i]) }
        }
        .frame(maxWidth: column).padding(.horizontal, 36).padding(.top, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore).accessibilityLabel(L("Reading the page", "Đang lấy bài"))
    }
    private func sorry(_ w: Article.Why, on s: ReadSite? = nil) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            top
            Text(ReaderModel.words(w)).font(.system(size: 15)).foregroundStyle(w == .offline ? Tone.warn : Tone.ink)
            HStack(spacing: 10) {
                if w == .offline { Choice(L("Try again", "Thử lại"), main: true) { if let s { s.again() } else { m.load() } } }
                Choice(L("Open in the browser", "Mở trong trình duyệt"), main: w != .offline) { m.browser() }
            }
        }
        .frame(maxWidth: column).padding(.horizontal, 36).padding(.top, 24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// A sign on the reader's bar: large enough to see and to hit, with a ground only under the pointer.
private struct ReadBarButton: View {
    var icon: String, name: String, says: String?, action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var over = false
    init(_ icon: String, _ name: String, says: String? = nil, action: @escaping () -> Void) { self.icon = icon; self.name = name; self.says = says; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium))
                if let says { Text(says).font(.system(size: 16, weight: .medium)).lineLimit(1) }
            }
            .foregroundStyle(Tone.ink.opacity(enabled ? 0.86 : 0.28))
            .padding(.horizontal, says == nil ? 0 : 10).frame(minWidth: 38, minHeight: 38)
            .background(Tone.ink.opacity(over && enabled ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain).onHover { over = $0 }.hint(name).accessibilityLabel(name)
    }
}

/// Whose page this really is, in the middle of the bar: what a person needs to know before writing anything into it.
private struct ReadPlace: View {
    @ObservedObject var s: ReadSite
    var body: some View {
        Text(s.here.host?.replacingOccurrences(of: "www.", with: "", options: .anchored) ?? "").font(.system(size: 14, weight: .medium)).foregroundStyle(Tone.quiet).lineLimit(1).truncationMode(.head)
            .accessibilityLabel(L("The page of \(s.here.host ?? "")", "Trang của \(s.here.host ?? "")")).allowsHitTesting(false)
    }
}

/// The paper's own page, under a thin line while it loads.
private struct ReadSiteFace<Waiting: View, Sorry: View>: View {
    @ObservedObject var s: ReadSite
    var waiting: Waiting, sorry: (Article.Why) -> Sorry
    var body: some View {
        ZStack(alignment: .top) {
            switch s.stage {
            case .opening: waiting
            case .shown: ReadSiteView(site: s, round: ReaderView.round)
            case .failed(let w): sorry(w)
            }
            if s.busy, s.stage == .shown { GeometryReader { g in Tone.accent.frame(width: g.size.width * s.progress, height: 2) }.frame(height: 2).accessibilityHidden(true) }
        }
    }
}

/// The text itself: macOS's text view, which selects, copies, reads aloud and scrolls on its own.
final class ReadTextView: NSTextView {
    /// Its words stay in a column in the middle, whatever the width.
    var column: CGFloat = 540
    /// Whether the first screen has been drawn. It does not wait for the rest of the article.
    private var begun = false
    override func draw(_ r: NSRect) {
        super.draw(r)
        if !begun { begun = true; DispatchQueue.main.async { [weak self] in self?.whole() } }
    }
    /// Laid out to its end: right after the first screen, and at once whenever its width or its words change. macOS would do it bit
    /// by bit while the person scrolls: the page then ends too early, waits, and grows under the hand.
    func whole() {
        guard begun, let m = layoutManager, let c = textContainer, frame.width > 100 else { return }
        m.ensureLayout(for: c)
        let h = (m.usedRect(for: c).height + textContainerInset.height * 2).rounded(.up)
        if abs(frame.height - h) > 0.5 { super.setFrameSize(NSSize(width: frame.width, height: max(h, enclosingScrollView?.contentView.bounds.height ?? 0))) }
    }
    override func setFrameSize(_ s: NSSize) {
        let wide = s.width != frame.width
        defer { if wide { whole() } }
        let side = max(36, ((s.width - column) / 2).rounded())
        if textContainerInset.width != side { textContainerInset = NSSize(width: side, height: 24) }
        super.setFrameSize(s)
    }
    override var mouseDownCanMoveWindow: Bool { false }
}

struct ReadPage: NSViewRepresentable {
    var article: Article, from: String, size: CGFloat, next: String?
    var near: () -> Void, go: () -> Void, page: () -> Void

    @MainActor final class Keeper: NSObject, NSTextViewDelegate {
        var own: ReadPage
        weak var view: ReadTextView?
        /// Every picture and its place in the text, in order.
        private(set) var cells: [(cell: ReadPictureCell, at: Int)] = []
        private var asked: Set<ObjectIdentifier> = [], running = 0, full = false, seen = 0..<0
        var jobs: [Task<Void, Never>] = [], size: CGFloat = 0, told = false
        /// Pictures held for one article: as drawn, about 25 of them full width. And fetched ahead of the reader at a time.
        static let most = 80_000_000, atOnce = 2
        init(_ o: ReadPage) { own = o }

        func fill() {
            guard let v = view, let store = v.textStorage else { return }
            let old = Dictionary(cells.map { ($0.cell.picture.url, $0.cell) }) { a, _ in a }
            size = own.size; v.column = ReadText.column(own.size)
            let pill = ReadText.paint.pill
            store.setAttributedString(ReadText.make(own.article, from: own.from, size: own.size, next: own.next) { p in old[p.url] ?? ReadPictureCell(p, pill: pill) })
            cells = []
            store.enumerateAttribute(.attachment, in: NSRange(location: 0, length: store.length)) { x, r, _ in if let c = (x as? NSTextAttachment)?.attachmentCell as? ReadPictureCell { cells.append((c, r.location)) } }
            v.linkTextAttributes = [.cursor: NSCursor.pointingHand, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: ReadText.paint.quiet.withAlphaComponent(0.45)]
            v.setFrameSize(v.frame.size); v.whole()
        }
        /// What is seen changed: its pictures at once, then the others of the article, nearest first. And the next article once most
        /// of this one has gone by.
        @objc func look() {
            guard let v = view, let m = v.layoutManager, let c = v.textContainer, let s = v.enclosingScrollView, s.contentView.bounds.height > 0 else { return }
            let bounds = s.contentView.bounds
            if !told, bounds.maxY > v.frame.height * 0.6 { told = true; own.near() }
            guard !cells.isEmpty else { return }
            let wide = bounds.insetBy(dx: 0, dy: -bounds.height).offsetBy(dx: 0, dy: -v.textContainerOrigin.y)
            let r = m.characterRange(forGlyphRange: m.glyphRange(forBoundingRect: wide, in: c), actualGlyphRange: nil)
            seen = r.location..<max(r.location + 1, NSMaxRange(r))
            for x in cells where seen.contains(x.at) { ask(x.cell) }
            ahead()
        }
        private func ahead() {
            while running < Self.atOnce, !full, let n = cells.filter({ !asked.contains(ObjectIdentifier($0.cell)) }).min(by: { far($0.at) < far($1.at) }) { ask(n.cell) }
        }
        /// Below counts as nearer than above: that is where the reading goes.
        private func far(_ at: Int) -> Int { at >= seen.upperBound ? at - seen.upperBound : at < seen.lowerBound ? (seen.lowerBound - at) * 2 : 0 }
        private func ask(_ cell: ReadPictureCell) {
            guard let c = view?.textContainer, c.size.width > 80 else { return }
            let room = ReadPictureCell.room(cell.picture, c.size.width - c.lineFragmentPadding * 2)
            // One made for a narrower column is made anew; until then it stays.
            if let s = cell.shown, s.size.width < room.width * 0.9, s.size.height < room.height * 0.9, cell.made != room.width { asked.remove(ObjectIdentifier(cell)) }
            guard asked.insert(ObjectIdentifier(cell)).inserted else { return }
            let url = cell.picture.url, scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2, colours = (view?.window?.screen ?? NSScreen.main)?.colorSpace?.cgColorSpace
            cell.made = room.width; running += 1
            jobs.append(Task { [weak self, weak cell] in
                let got = await Task.detached(priority: .utility) { () -> NSImage? in await ReadPicture.get(url).map { ReadPicture.ready($0, room: room, scale: scale, colours: colours) } }.value
                guard !Task.isCancelled, let self else { return }
                self.running -= 1
                if let cell, let got { cell.shown = got; self.drawn(cell); self.fit() }
                self.ahead()
            })
        }
        /// Over the limit the farthest go, and come again when they are near.
        private func fit() {
            func bytes(_ i: NSImage) -> Int { i.representations.first.map { $0.pixelsWide * $0.pixelsHigh * 4 } ?? 0 }
            var sum = cells.reduce(0) { $0 + ($1.cell.shown.map(bytes) ?? 0) }
            while sum > Self.most, let x = cells.filter({ $0.cell.shown != nil && !seen.contains($0.at) }).max(by: { far($0.at) < far($1.at) }), let i = x.cell.shown {
                full = true; sum -= bytes(i); x.cell.shown = nil; asked.remove(ObjectIdentifier(x.cell))
            }
        }
        func stop() { jobs.forEach { $0.cancel() }; jobs = []; cells = [] }
        /// Only drawn anew where it stands: nothing is laid out again.
        private func drawn(_ cell: ReadPictureCell) {
            guard let v = view, let store = v.textStorage else { return }
            store.enumerateAttribute(.attachment, in: NSRange(location: 0, length: store.length)) { x, r, stop in
                if (x as? NSTextAttachment)?.attachmentCell as? ReadPictureCell === cell { v.layoutManager?.invalidateDisplay(forCharacterRange: r); stop.pointee = true }
            }
        }
        func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
            guard let s = link as? String else { return true }
            if s == ReadText.next { own.go() } else if s == ReadText.page { own.page() } else if let u = WebText.link(s) { ReadHere.browser(u) }
            return true
        }
        func textView(_ v: NSTextView, willDisplayToolTip t: String, forCharacterAt i: Int) -> String? { t.hasPrefix("reader:") ? nil : URL(string: t)?.host }
    }
    func makeCoordinator() -> Keeper { Keeper(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // The older layout, on purpose: it keeps the room of a picture that is not there yet, and redraws just that one.
        let store = NSTextStorage(), layout = NSLayoutManager(), box = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        layout.allowsNonContiguousLayout = true; box.widthTracksTextView = true; box.lineFragmentPadding = 0
        store.addLayoutManager(layout); layout.addTextContainer(box)
        let v = ReadTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400), textContainer: box)
        v.isEditable = false; v.isSelectable = true; v.drawsBackground = false; v.isAutomaticLinkDetectionEnabled = false; v.isVerticallyResizable = true; v.isHorizontallyResizable = false
        v.autoresizingMask = [.width]; v.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        v.delegate = context.coordinator; v.setAccessibilityLabel(article.title)
        let s = NSScrollView()
        s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay; s.documentView = v
        context.coordinator.view = v
        context.coordinator.fill()
        s.contentView.postsBoundsChangedNotifications = true; s.contentView.postsFrameChangedNotifications = true
        for n in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] { NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Keeper.look), name: n, object: s.contentView) }
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        let k = context.coordinator, changed = k.own.article != article || k.size != size || k.own.next != next
        k.own = self
        guard changed, let v = k.view else { return }
        // Another size of letters: the same words stay at the top.
        let top = v.layoutManager.flatMap { m in v.textContainer.map { m.characterIndexForGlyph(at: m.glyphIndex(for: CGPoint(x: 0, y: max(0, s.contentView.bounds.minY - v.textContainerOrigin.y)), in: $0)) } } ?? 0
        k.fill()
        if s.contentView.bounds.minY > 0, let m = v.layoutManager, let c = v.textContainer {
            
            let r = m.boundingRect(forGlyphRange: m.glyphRange(forCharacterRange: NSRange(location: min(top, max(0, (v.textStorage?.length ?? 1) - 1)), length: 1), actualCharacterRange: nil), in: c)
            s.contentView.setBoundsOrigin(CGPoint(x: 0, y: r.minY + v.textContainerOrigin.y)); s.reflectScrolledClipView(s.contentView)
        }
        k.look()
    }
    static func dismantleNSView(_ s: NSScrollView, coordinator k: Keeper) {
        NotificationCenter.default.removeObserver(k)
        k.stop()
    }
}
