import AppKit
import SwiftUI

// Weather, news and what you follow, to look at: the Brief tab of the chat window (the weather in a strip, one list under it) and
// a small panel of three lines beside the buddy. Both show what BuddyOutside read; no AI has a part in it.

@MainActor final class BriefModel: ObservableObject {
    enum Page: Equatable { case home, city, add, topic(String), choose, papers }

    /// The list under the weather strip (the weather itself only while it is off), and what is open on it.
    @Published private(set) var part = OutsidePart.news
    /// The strip is open: the hours of rain, the next days, the city.
    @Published var sky = false
    @Published var page = Page.home
    /// The line open in the small panel.
    @Published var line: OutsidePart?

    @Published private(set) var on: Set<OutsidePart> = []
    @Published private(set) var weather: Weather?
    @Published private(set) var follows: [Follow] = []
    @Published private(set) var news: BuddyOutside.News?
    /// The papers and topics picked; the feeds the person added; and what the page to pick from shows first, set when it opens so
    /// nothing jumps under the pointer.
    @Published private(set) var choice = NewsChoice(sources: [])
    @Published private(set) var papers: [NewsSource] = []
    @Published private(set) var shown: (topics: [String], papers: [String]) = ([], [])
    @Published var allTopics = false
    /// Being read now, and those the last try could not reach.
    @Published private(set) var reading: Set<OutsidePart> = []
    @Published private(set) var lost: Set<OutsidePart> = []
    @Published private(set) var now = Date().timeIntervalSince1970
    /// What was new in a topic when it was opened: opening it marks it as seen.
    @Published private(set) var fresh: Set<String> = []

    @Published var draft = ""
    /// Why the last city or topic was not taken.
    @Published private(set) var trouble: String?
    @Published private(set) var trying = false
    @Published private(set) var toast: (text: String, undo: (() -> Void)?)?
    private var toastEnd: Task<Void, Never>?

    var outside: BuddyOutside?
    /// Switches a part with what goes with it. Set by the controller.
    var onSwitch: (OutsidePart, Bool) -> Void = { BuddyOutside.set($0, $1) }
    /// Another city, or something followed or dropped.
    var onChange: () -> Void = {}
    var close: () -> Void = {}
    /// From the small panel to the tab.
    var openTab: (OutsidePart) -> Void = { _ in }

    func sync() {
        now = Date().timeIntervalSince1970
        on = Set(OutsidePart.allCases.filter(BuddyOutside.isOn))
        weather = outside?.shown.flatMap { $0.city == BuddyOutside.city ? $0 : nil }
        follows = outside?.follows ?? []
        lost.formIntersection(on)
        choice = BuddyOutside.choice; papers = NewsSource.all + BuddyOutside.ownPapers.compactMap(NewsSource.own)
        if !on.contains(.news) { news = nil }
        if part == .weather, on.contains(.weather) { part = OutsidePart.place(nil, was: part, on: on).part }   // switched on elsewhere
        if case .topic(let u) = page, !follows.contains(where: { $0.url == u }) { page = .home }
        BuddyTabs.shared.fresh = on.contains(.follow) && follows.contains { !$0.fresh.isEmpty }
    }

    /// Reads a part again when what is kept is old. The headlines are read only from here and from the chat: when looked at.
    func load(_ p: OutsidePart) {
        sync()
        guard let outside, on.contains(p), !reading.contains(p) else { return }
        if p == .weather, BuddyOutside.city == nil { return }
        reading.insert(p)
        // Other papers or topics since: the old headlines are not theirs.
        if p == .news, news?.from != choice { news = nil }
        let asked = choice
        Task {
            var ok = true
            switch p {
            case .weather: if weather == nil || now - (weather?.at ?? 0) > 600 { ok = await outside.readWeather() }
            case .news:
                let n = await outside.readNews()
                if on.contains(.news), n == nil || n?.from == BuddyOutside.choice { news = n }
                ok = n.map { Date().timeIntervalSince1970 - $0.at < BuddyOutside.newsKeeps } ?? false
            case .follow: await outside.readFollows(); ok = !outside.followLost
            }
            reading.remove(p)
            if ok { lost.remove(p) } else { lost.insert(p) }
            sync()
            if p == .news, asked != choice, !picking { load(.news) }   // picked anew while it was read
        }
    }

    // MARK: What is pressed

    func show(_ p: OutsidePart) { part = p; go(.home); load(p) }
    /// The tab comes up, at what was asked for or where it was.
    func open(_ asked: OutsidePart?) {
        sync(); NewsPictures.shared.again()
        (part, sky) = OutsidePart.place(asked, was: part, on: on)
        go(asked == .weather && needsCity ? .city : .home)
        load(.weather); load(part)
    }
    var needsCity: Bool { on.contains(.weather) && BuddyOutside.city == nil && weather == nil }
    /// Everything on again: one press for the strip and the list under it.
    func retry() { NewsPictures.shared.again(all: true); for p in on { load(p) } }
    func go(_ p: Page) {
        let picked = picking
        page = p; draft = ""; trouble = nil
        if picking { arrange() } else if picked, news?.from != choice { load(.news) }
        guard case .topic(let u) = p, let f = follows.first(where: { $0.url == u }) else { return }
        fresh = Set(f.fresh)
        outside?.looked(u); sync()
    }
    /// Back from what is open; false when there is nothing to go back from.
    func back() -> Bool {
        if page == .choose, !draft.isEmpty { draft = ""; trouble = nil; return true }
        if page != .home { go(page == .papers ? .choose : .home); return true }
        if sky { sky = false; return true }
        return false
    }

    func turnOn(_ p: OutsidePart) {
        onSwitch(p, true); sync()
        (part, sky) = (OutsidePart.place(p, was: part, on: on).part, on == [.weather])
        go(p == .weather && needsCity ? .city : .home); load(p)
    }

    // MARK: The papers and topics

    var picking: Bool { page == .choose || page == .papers }
    private func arrange() {
        allTopics = false
        shown = (NewsChoice.six(choice.topics, NewsField.allCases.map(\.rawValue)), NewsChoice.six(choice.sources.map(\.id), NewsSource.first))
    }
    /// What is typed points at.
    var found: (topics: [String], sources: [NewsSource], add: NewsChoice.Extra?) { NewsChoice.find(draft, topics: choice.topics, sources: papers) }
    /// Kept at once; read when the page is left.
    private func keep(_ c: NewsChoice) { choice = c; BuddyOutside.choice = c }
    func flip(topic t: String) {
        trouble = nil
        var c = choice
        if let i = c.topics.firstIndex(of: t) { c.topics.remove(at: i) }
        else if c.topics.count < NewsChoice.mostTopics { c.topics.append(t) }
        else { trouble = L("\(NewsChoice.mostTopics) topics is the most. Drop one first.", "Tối đa \(NewsChoice.mostTopics) chủ đề, bỏ bớt một mục trước nhé."); return }
        keep(c)
    }
    func flip(paper s: NewsSource) {
        trouble = nil
        var ids = Set(choice.sources.map(\.id))
        if ids == [s.id] { trouble = L("At least one paper stays on.", "Cần ít nhất một báo."); return }
        ids.formSymmetricDifference([s.id])
        keep(NewsChoice(sources: papers.filter { ids.contains($0.id) }, topics: choice.topics))
    }
    func allNews() { keep(NewsChoice(sources: choice.sources)); load(.news) }
    /// Return: the first one found, or what was typed.
    func enter() {
        let f = found
        if let t = f.topics.first { flip(topic: t) } else if let s = f.sources.first { flip(paper: s) } else if let a = f.add { take(a) }
    }
    func take(_ a: NewsChoice.Extra) {
        guard !trying else { return }
        switch a {
        case .word(let w):
            guard let t = NewsChoice.topic(w), !choice.topics.contains(t) else { return }
            flip(topic: t)
            if trouble == nil { draft = ""; arrange() }
        case .link(let u):
            trying = true; trouble = nil
            Task {
                let got = await BuddyOutside.paper(u)
                trying = false
                switch got {
                case .ok(let s):
                    sync()
                    if !choice.sources.contains(where: { $0.id == s.id }) { flip(paper: s) }
                    draft = ""; if picking { arrange() } else { load(.news) }
                case .full: trouble = L("\(NewsSource.mostOwn) added papers is the most.", "Chỉ thêm được tối đa \(NewsSource.mostOwn) báo.")
                case .notFeed: trouble = L("There is no feed at that address.", "Địa chỉ này không có nguồn tin RSS hay Atom.")
                case .offline: trouble = L("No network. Try again in a moment.", "Đang mất mạng, lát nữa thử lại nhé.")
                }
            }
        }
    }
    /// Takes an added paper out for good.
    func forget(_ s: NewsSource) {
        if choice.sources.map(\.id) == [s.id] { trouble = L("At least one paper stays on.", "Cần ít nhất một báo."); return }
        BuddyOutside.ownPapers.removeAll { $0 == s.id }; sync()
    }

    func read(_ h: Headline, of f: Follow? = nil) {
        if let u = Headline.web(h.link) { NSWorkspace.shared.open(u) }
        if let f { outside?.looked(f.url); sync() }
    }

    func pick(_ c: City) { BuddyOutside.city = c; onChange(); go(.home); load(.weather) }
    func findCity() {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !trying else { return }
        trying = true; trouble = nil
        Task {
            let r = await BuddyOutside.find(name)
            trying = false
            guard page == .city else { return }
            switch r {
            case .found(let c): pick(c)
            case .unknown: trouble = L("No place called “\(name)”.", "Không tìm thấy nơi nào tên “\(name)”.")
            case .offline: trouble = L("No network. Try again in a moment.", "Đang mất mạng, lát nữa thử lại nhé.")
            }
        }
    }

    func add(_ typed: String) {
        guard let outside, !trying, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        trying = true; trouble = nil
        Task {
            let r = await outside.add(typed)
            trying = false
            switch r {
            case .ok(let f): sync(); if part == .follow { go(.home) }; onChange(); say(L("Following \(f.name)", "Đã theo dõi \(f.name)"))
            case .already(let n): trouble = L("You already follow \(n).", "Bạn đang theo dõi \(n) rồi.")
            case .full: trouble = L("\(Follow.most) is the most. Stop one first.", "Tối đa \(Follow.most) mục, bỏ bớt một mục trước nhé.")
            case .notFeed: trouble = L("There is no feed at that address.", "Địa chỉ này không có nguồn tin RSS hay Atom.")
            case .offline: trouble = L("No network. Try again in a moment.", "Đang mất mạng, lát nữa thử lại nhé.")
            case .empty: trouble = L("Type a topic or a link.", "Gõ một chủ đề hoặc link.")
            }
        }
    }
    func stop(_ f: Follow) {
        guard let was = outside?.remove(f.url) else { return }
        page = .home; sync(); onChange()
        say(L("Stopped following \(f.name)", "Đã bỏ theo dõi \(f.name)")) { [weak self] in
            self?.outside?.restore(was.follow, at: was.at); self?.sync(); self?.onChange()
        }
    }

    private func say(_ t: String, undo: (() -> Void)? = nil) {
        toastEnd?.cancel()
        toast = (t, undo)
        toastEnd = Task { [weak self] in try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { self?.toast = nil } }
    }
    func undo() { let u = toast?.undo; toastEnd?.cancel(); toast = nil; u?() }

    /// Made-up readings, to draw every state in a test picture.
    func pretend(on: Set<OutsidePart>, weather: Weather?, news: [Headline]?, follows: [Follow], fresh: Set<String> = [], reading: Set<OutsidePart> = [], lost: Set<OutsidePart> = [], toast: String? = nil, choice: NewsChoice = NewsChoice(sources: NewsSource.read(nil)), failed: Set<String> = [], now: Double) {
        self.on = on; self.weather = weather; self.news = news.map { .init(at: now, items: $0, failed: failed, from: choice) }; self.choice = choice; papers = NewsSource.all; self.follows = follows; self.fresh = fresh
        self.reading = reading; self.lost = lost; self.toast = toast.map { ($0, {}) }; self.now = now
    }
    func pretend(part: OutsidePart, sky: Bool = false, page: Page = .home, draft: String = "") { self.part = part; self.sky = sky; self.page = page; self.draft = draft; arrange() }
}

/// The two windows.
@MainActor final class BuddyBrief {
    let model = BriefModel()
    private var tab: ChatPanel?, peek: ChatPanel?
    private var minute: Timer?, clicks: Any?
    /// Where a chat-sized window stands, and where one stands over the buddy's head. Set by BuddyController.
    var spot: (CGSize) -> CGPoint? = { _ in nil }
    var peekSpot: (CGSize) -> CGPoint? = { _ in nil }
    /// The tab opened: the other two windows step aside.
    var onOpen: () -> Void = {}

    init(_ outside: BuddyOutside) {
        model.outside = outside
        BuddyOutside.onIdle = { NewsPictures.shared.forget() }
        outside.onRead = { [weak self] in self?.model.sync() }
        model.close = { [weak self] in self?.close() }
        model.openTab = { [weak self] in self?.open($0) }
        model.sync()
    }

    var visible: Bool { tab?.isVisible == true }
    var frame: CGRect? { visible ? tab?.frame : nil }
    var peeking: Bool { peek?.isVisible == true }
    var peekFrame: CGRect? { peeking ? peek?.frame : nil }

    // MARK: The tab

    func open(_ part: OutsidePart? = nil, page: BriefModel.Page = .home) {
        closePeek()
        if tab == nil {
            let w = ChatPanel(title: L("Brief", "Bản tin"))
            w.contentView = tabView
            w.onEscape = { [weak self] in if self?.model.back() == false { self?.close() } }
            tab = w
        }
        tab?.appearance = BuddyTheme.now.appearance
        model.open(part)
        if page != .home { model.go(page) }
        place(); onOpen()
        tab?.makeKeyAndOrderFront(nil)
        keepTime()
    }
    func close() { tab?.orderOut(nil); keepTime() }

    // MARK: The three lines

    /// `line`: opened at that line. With nothing switched on there is nothing to glance at: the tab offers the switches.
    func glance(_ line: OutsidePart? = nil) {
        model.sync(); NewsPictures.shared.again()
        guard !model.on.isEmpty else { return open(line) }
        close()   // the same things twice
        if peek == nil {
            let w = ChatPanel(title: L("At a glance", "Xem nhanh"))
            w.contentView = peekView
            w.onEscape = { [weak self] in self?.closePeek() }
            peek = w
        }
        peek?.appearance = BuddyTheme.now.appearance
        model.line = line.flatMap { model.on.contains($0) ? $0 : nil }
        for p in model.on { model.load(p) }
        fit()
        peek?.makeKeyAndOrderFront(nil)
        // A click anywhere else puts it away; needs no permission. Clicks in the app's own windows do not come here.
        if clicks == nil {
            clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.closePeek() } }
        }
        keepTime()
    }
    func closePeek() {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        peek?.orderOut(nil); keepTime()
    }

    /// As tall as what it shows.
    private func fit(_ size: CGSize? = nil) {
        guard let peek, let s = size ?? (peek.contentView as? ChatHost<AnyView>)?.fittingSize, s.height > 0 else { return }
        let to = CGSize(width: PeekView.width, height: s.height.rounded(.up))
        guard to != peek.frame.size || !peek.isVisible else { return }
        peek.setFrame(CGRect(origin: peekSpot(to) ?? peek.frame.origin, size: to), display: true)
    }

    // MARK: Both

    func place() {
        if let tab, let o = spot(tab.frame.size) { tab.setFrameOrigin(o) }
        if let peek, peek.isVisible, let o = peekSpot(peek.frame.size) { peek.setFrameOrigin(o) }
    }
    /// The look changed: drawn anew.
    func restyle() {
        tab?.appearance = BuddyTheme.now.appearance; peek?.appearance = BuddyTheme.now.appearance
        tab?.contentView = tabView; peek?.contentView = peekView
    }
    func stop() { close(); closePeek(); tab?.close(); peek?.close(); tab = nil; peek = nil }

    private var tabView: NSView { ChatHost(rootView: BriefView(m: model)) }
    private var peekView: NSView {
        let h = ChatHost(rootView: AnyView(PeekView(m: model).onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.fit($0) }))
        h.sizingOptions = [.intrinsicContentSize]
        return h
    }

    /// "8 phút" keeps counting while somebody looks; nothing runs otherwise.
    private func keepTime() {
        minute?.invalidate(); minute = nil
        guard visible || peeking else { return }
        minute = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.model.sync() } }
    }
}
