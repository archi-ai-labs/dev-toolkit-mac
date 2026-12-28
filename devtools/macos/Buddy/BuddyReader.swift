import AppKit
import SwiftUI

// Reading a headline here instead of in the browser: one quiet window that takes the place of the list and gives it back. The page
// is fetched (ReadFetch), its article taken out (ReadArticle) and drawn as text (ReadText). What cannot be shown whole says so in
// one line and offers the browser. Nothing of what is read is kept, logged, or shown to an AI.

/// Whether headlines open here. Kept with the choices about the news.
enum ReadHere {
    private static let key = "buddy.out.reader"
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    /// Google hides the paper's address behind a script, a film is no text, and a project's page is no article.
    static func can(_ link: String) -> Bool {
        guard let u = WebText.link(link), let h = u.host?.lowercased(), PublicPlace.url(u) != nil else { return false }
        return !["news.google.com", "youtube.com", "youtu.be", "github.com", "x.com", "twitter.com", "facebook.com", "tiktok.com"].contains { h == $0 || h.hasSuffix("." + $0) }
    }
}

/// Articles read, or being read, for as long as the reader may want them back: a few, in memory only.
@MainActor final class ReadShelf {
    static let shared = ReadShelf()
    static let most = 8, keeps = 900.0
    private var jobs: [String: (task: Task<Article.Result, Never>, at: Double)] = [:]

    func want(_ link: String, ahead: Bool = false) -> Task<Article.Result, Never>? {
        guard ReadHere.can(link), let u = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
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
    @Published var step = ReadText.usual { didSet { UserDefaults.standard.set(step, forKey: "buddy.out.readerSize") } }
    var back: () -> Void = {}
    var backTo = ""
    private var turn = 0

    init() { if let s = UserDefaults.standard.object(forKey: "buddy.out.readerSize") as? Int, ReadText.sizes.indices.contains(s) { step = s } }

    var now: Headline? { list.indices.contains(at) ? list[at] : nil }
    var following: Headline? { list.indices.contains(at + 1) ? list[at + 1] : nil }
    var size: CGFloat { ReadText.sizes[step] }

    func show(_ h: Headline, in all: [Headline]) {
        list = all.filter { $0.link == h.link || ReadHere.can($0.link) }
        at = list.firstIndex { $0.link == h.link } ?? 0
        load()
    }
    func go(_ by: Int) { guard list.indices.contains(at + by) else { return }; at += by; load() }
    func load() {
        turn += 1
        let mine = turn
        guard let h = now, let job = ReadShelf.shared.want(h.link) else { stage = .no(.refused); return }
        stage = .loading
        Task {
            let r = await job.value
            guard mine == turn else { return }   // gone on meanwhile
            switch r { case .whole(let a): stage = .article(a); case .no(let w): stage = .no(w) }
        }
    }
    /// Far enough into this one that the next is likely.
    func near() { if let n = following { _ = ReadShelf.shared.want(n.link, ahead: true) } }
    func bigger(_ by: Int) { step = by == 0 ? ReadText.usual : min(max(step + by, 0), ReadText.sizes.count - 1) }
    func browser() { if let u = now.flatMap({ WebText.link($0.link) }) { NSWorkspace.shared.open(u) } }
    /// The window is gone: nothing is held.
    func clear() { turn += 1; list = []; at = 0; stage = .loading }

    func from(_ a: Article?) -> String {
        guard let h = now else { return "" }
        let day = (a?.at ?? h.at).map { t -> String in
            let f = DateFormatter(); f.locale = Locale(identifier: Lang.current == .vi ? "vi_VN" : "en_GB"); f.dateFormat = Lang.current == .vi ? "HH:mm, d/M/yyyy" : "HH:mm, d MMM yyyy"
            return f.string(from: Date(timeIntervalSince1970: t))
        }
        return [h.source.isEmpty ? URL(string: h.link)?.host?.replacingOccurrences(of: "www.", with: "") : h.source, day].compactMap { $0 }.joined(separator: " · ")
    }
    static func words(_ w: Article.Why) -> String {
        switch w {
        case .locked: L("This one is for the paper's subscribers.", "Bài này cần đăng nhập hoặc trả phí.")
        case .video: L("This one is a video.", "Bài này là video.")
        case .none, .cut: L("The whole article could not be read here.", "Không lấy được trọn bài này.")
        case .refused: L("The paper only lets a browser read this.", "Báo này chỉ cho đọc bằng trình duyệt.")
        case .offline: L("The paper does not answer.", "Báo chưa trả lời.")
        }
    }
    /// For a test picture.
    func pretend(_ l: [Headline], _ s: Stage) { turn += 1; list = l; at = 0; stage = s }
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
    private static let sizeKey = "buddy.out.readerWindow"

    /// False: this one is for the browser. `back` brings back what the headline was pressed in.
    func open(_ h: Headline, in all: [Headline], back: @escaping () -> Void) -> Bool {
        guard ReadHere.on, ReadHere.can(h.link), NSApp.currentEvent?.modifierFlags.contains(.command) != true else { return false }
        model.back = { [weak self] in self?.close(); back() }
        model.show(h, in: all)
        if panel == nil {
            let p = ReadPanel()
            p.delegate = self
            p.press = { [weak self] in self?.press($0) ?? false }
            panel = p
        }
        guard let p = panel else { return false }
        let area = (p.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let kept = (UserDefaults.standard.array(forKey: Self.sizeKey) as? [Double]).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil } ?? CGSize(width: 600, height: 760)
        let was = p.isVisible
        if !was { p.setContentSize(CGSize(width: min(max(kept.width, p.minSize.width), area.width - 40), height: min(max(kept.height, p.minSize.height), area.height - 24))) }
        dress(p)
        if !was, let o = spot(p.frame.size) { p.setFrameOrigin(o) }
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
        panel.orderOut(nil); panel.contentView = nil; self.panel = nil
        model.clear(); model.back = {}
    }
    func windowDidEndLiveResize(_ n: Notification) { if let s = panel?.frame.size { UserDefaults.standard.set([Double(s.width), Double(s.height)], forKey: Self.sizeKey) } }

    private func press(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown else { return false }
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift]), key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods.subtracting(.shift) == .command {
            switch key {
            case "+", "=": model.bigger(1)
            case "-", "_": model.bigger(-1)
            case "0": model.bigger(0)
            case "o": model.browser()
            case "w": close()
            case "[": model.back()
            // Without a menu bar of its own the window has nobody to hand these to.
            case "c": NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            case "a": NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            default: return false
            }
            return true
        }
        guard mods.subtracting(.shift).isEmpty else { return false }
        switch e.keyCode {
        case 53: model.back()
        case 123: model.go(-1)
        case 124: model.go(1)
        case 36: guard case .no(let w) = model.stage else { return false }; if w == .offline { model.load() } else { model.browser() }
        default: return ReadScroll.move(panel?.contentView, e.keyCode, shift: mods.contains(.shift))
        }
        return true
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
    private var ground: Color { BuddyTheme.now.seeThrough ? Tone.solid : Tone.surface }   // long words need a still ground

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Button { m.back() } label: {
                    HStack(spacing: 6) { Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium)); Text(m.backTo).font(.system(size: 14)) }
                        .foregroundStyle(Tone.quiet).frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hint(L("Back: Esc", "Quay lại: Esc")).accessibilityLabel(L("Back to \(m.backTo)", "Quay lại \(m.backTo)"))
                Spacer(minLength: 12)
                if m.list.count > 1 {
                    IconButton("arrow.left", L("Previous: ←", "Bài trước: ←")) { m.go(-1) }.disabled(m.at == 0)
                    IconButton("arrow.right", L("Next: →", "Bài tiếp: →")) { m.go(1) }.disabled(m.following == nil)
                        .onHover { if $0 { m.near() } }
                }
                IconButton("safari", L("Open in the browser: ⌘O", "Mở trong trình duyệt: ⌘O")) { m.browser() }
            }
            .padding(.leading, 18).padding(.trailing, 12).frame(height: 48)
            ZStack {
                switch m.stage {
                case .loading: waiting
                case .article(let a): ReadPage(article: a, from: m.from(a), size: m.size, next: m.following?.title, near: { m.near() }, go: { m.go(1) }, page: { m.browser() }).id(m.now?.link)
                case .no(let w): sorry(w)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Tone.ink).buddyHints()
        .background(ground)
        .clipShape(RoundedRectangle(cornerRadius: BuddyTheme.now.inner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: BuddyTheme.now.inner, style: .continuous).strokeBorder(Tone.line))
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
        .frame(maxWidth: column).padding(.horizontal, 36).padding(.top, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore).accessibilityLabel(L("Reading the page", "Đang lấy bài"))
    }
    private func sorry(_ w: Article.Why) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            top
            Text(ReaderModel.words(w)).font(.system(size: 15)).foregroundStyle(w == .offline ? Tone.warn : Tone.ink)
            HStack(spacing: 10) {
                if w == .offline { Choice(L("Try again", "Thử lại"), main: true) { m.load() } }
                Choice(L("Open in the browser", "Mở trong trình duyệt"), main: w != .offline) { m.browser() }
            }
        }
        .frame(maxWidth: column).padding(.horizontal, 36).padding(.top, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The text itself: macOS's text view, which selects, copies, reads aloud and scrolls on its own.
final class ReadTextView: NSTextView {
    /// Its words stay in a column in the middle, whatever the width.
    var column: CGFloat = 540
    override func setFrameSize(_ s: NSSize) {
        let side = max(36, ((s.width - column) / 2).rounded())
        if textContainerInset.width != side { textContainerInset = NSSize(width: side, height: 12) }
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
        var cells: [ReadPictureCell] = [], asked: Set<ObjectIdentifier> = [], jobs: [Task<Void, Never>] = [], size: CGFloat = 0, told = false
        init(_ o: ReadPage) { own = o }

        func fill() {
            guard let v = view, let store = v.textStorage else { return }
            let old = Dictionary(cells.map { ($0.picture.url, $0) }) { a, _ in a }
            cells = []; size = own.size; v.column = ReadText.column(own.size)
            let pill = ReadText.paint.pill
            store.setAttributedString(ReadText.make(own.article, from: own.from, size: own.size, next: own.next) { p in
                let c = old[p.url] ?? ReadPictureCell(p, pill: pill)
                self.cells.append(c); return c
            })
            v.linkTextAttributes = [.cursor: NSCursor.pointingHand, .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: ReadText.paint.quiet.withAlphaComponent(0.45)]
            v.setFrameSize(v.frame.size)
        }
        /// Pictures within a screen of what is seen; and the next article once most of this one has gone by.
        @objc func look() {
            guard let v = view, let m = v.layoutManager, let c = v.textContainer, let s = v.enclosingScrollView, let store = v.textStorage, s.contentView.bounds.height > 0 else { return }
            let seen = s.contentView.bounds
            if !told, seen.maxY > v.frame.height * 0.6 { told = true; own.near() }
            let wide = seen.insetBy(dx: 0, dy: -seen.height).offsetBy(dx: 0, dy: -v.textContainerOrigin.y)
            let chars = m.characterRange(forGlyphRange: m.glyphRange(forBoundingRect: wide, in: c), actualGlyphRange: nil)
            store.enumerateAttribute(.attachment, in: chars) { x, r, _ in
                guard let cell = (x as? NSTextAttachment)?.attachmentCell as? ReadPictureCell, cell.shown == nil, asked.insert(ObjectIdentifier(cell)).inserted else { return }
                let url = cell.picture.url
                jobs.append(Task { [weak self, weak cell] in
                    let got = await Task.detached(priority: .utility) { await ReadPicture.get(url) }.value
                    guard !Task.isCancelled, let self, let cell, let got else { return }
                    cell.shown = NSImage(cgImage: got, size: NSSize(width: got.width, height: got.height))
                    self.drawn(cell)
                })
            }
        }
        /// Only drawn anew where it stands: nothing is laid out again.
        private func drawn(_ cell: ReadPictureCell) {
            guard let v = view, let store = v.textStorage else { return }
            store.enumerateAttribute(.attachment, in: NSRange(location: 0, length: store.length)) { x, r, stop in
                if (x as? NSTextAttachment)?.attachmentCell as? ReadPictureCell === cell { v.layoutManager?.invalidateDisplay(forCharacterRange: r); stop.pointee = true }
            }
        }
        func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
            guard let s = link as? String else { return true }
            if s == ReadText.next { own.go() } else if s == ReadText.page { own.page() } else if let u = WebText.link(s) { NSWorkspace.shared.open(u) }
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
            m.ensureLayout(for: c); v.sizeToFit()
            let r = m.boundingRect(forGlyphRange: m.glyphRange(forCharacterRange: NSRange(location: min(top, max(0, (v.textStorage?.length ?? 1) - 1)), length: 1), actualCharacterRange: nil), in: c)
            s.contentView.setBoundsOrigin(CGPoint(x: 0, y: r.minY + v.textContainerOrigin.y)); s.reflectScrolledClipView(s.contentView)
        }
        k.look()
    }
    static func dismantleNSView(_ s: NSScrollView, coordinator k: Keeper) {
        NotificationCenter.default.removeObserver(k)
        k.jobs.forEach { $0.cancel() }; k.cells = []
    }
}
