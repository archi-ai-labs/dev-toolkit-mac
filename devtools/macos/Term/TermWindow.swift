import AppKit

// The terminal's window: the screens of a tab on the left, tabs on top, and one to sixteen screens in each. It opens from the Dev page and has
// nothing in the menu bar. While it is open Dev Buddy is in the Dock and in Cmd-Tab like any app with a window.

@MainActor
final class TermWindow: NSWindow, NSWindowDelegate, NSTextFieldDelegate {
    private static var open_: TermWindow?
    static var isOpen: Bool { open_ != nil }
    /// The window that gets the keys.
    static var isFront: Bool { open_?.isKeyWindow == true }
    /// The panel's theme, set at launch.
    static var theme: () -> String? = { nil }
    /// Stand-ins for a test copy: another program in place of ssh, names in place of the person's own.
    static var ssh = "/usr/bin/ssh"
    /// Shown without taking the keyboard from what the person is doing.
    static var isQuiet = false
    static var hosts: () -> [String] = { SSHHosts.list() }
    static var folder: () -> URL = { SupportFolder.url }

    /// Shows the window, at the Station when it is new.
    static func open() {
        let w = open_ ?? TermWindow()
        if open_ == nil {
            open_ = w
            if !isQuiet { NSApp.setActivationPolicy(.regular) }
            w.newPage()
        }
        w.waits = false; backUntil = 0
        if isQuiet { return w.orderFrontRegardless() }
        NSApp.activate(ignoringOtherApps: true)
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        w.focusAgain()
    }
    /// The global shortcut: the terminal comes up ready to type, a new one with a shell on this Mac. Pressed again while it has the
    /// keyboard, it goes away and the app before it is back; its programs run on.
    static func toggle() {
        if let w = open_, w.isKeyWindow, w.isVisible {
            if !w.styleMask.contains(.fullScreen) { w.orderOut(nil) }
            if let app = cameFrom, !app.isTerminated { NSApp.yieldActivation(to: app); app.activate(from: .current) }
            cameFrom = nil
            return
        }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() { cameFrom = front }
        let new = open_ == nil
        open()
        if new { open_?.open([.local]) }
    }
    private static var cameFrom: NSRunningApplication?

    /// Where the window stood among those of other apps when Dev Buddy was last made the app in front. macOS brings the window
    /// forward with it, whatever that was for.
    private static var place: (above: Int, front: pid_t?, at: TimeInterval)?
    private static var backUntil: TimeInterval = 0
    /// It was put back behind the others, and does not take the keyboard (which would bring it forward) until it is asked for.
    private var waits = false
    override var canBecomeKey: Bool { !waits }
    override var canBecomeMain: Bool { !waits }
    /// For `applicationWillBecomeActive`: the order is still the old one then.
    static func notePlace() {
        place = nil
        if ProcessInfo.processInfo.systemUptime >= backUntil { open_?.waits = false }
        guard let w = open_, w.isVisible, !w.isMiniaturized,
              let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        let usual = all.filter { $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowNumber as String] is Int }
        guard let i = usual.firstIndex(where: { $0[kCGWindowNumber as String] as? Int == w.windowNumber }), i > 0, let above = usual[i - 1][kCGWindowNumber as String] as? Int else { return }   // it was on top already: it stays there
        let now = ProcessInfo.processInfo.systemUptime
        place = (above, (usual[0][kCGWindowOwnerPID as String] as? Int32).flatMap { $0 == getpid() ? nil : $0 }, now)
        if now < backUntil { DispatchQueue.main.async { stepBack() } }
    }
    /// Dev Buddy came to the front for something else: the terminal goes back under the window it was under. True when it stood
    /// behind another app. Called before the app is in front, it holds for the next moment too.
    @discardableResult
    static func stepBack() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        backUntil = now + 1.5
        guard let w = open_, let p = place, now - p.at < 2 else { return !NSApp.isActive }
        w.waits = true
        // Again a moment later: macOS may bring it forward only after the click was told.
        for t in [0, 0.03, 0.12, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak w] in if let w, w.waits { w.order(.below, relativeTo: p.above) } }
        }
        return true
    }
    /// The panel that a notification opened is shut: the keyboard goes back to the app the person was in, not to the terminal.
    static func panelShut() {
        guard open_?.waits == true, let pid = place?.front else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {   // a click on another window has been taken by then
            guard open_?.waits == true, NSApp.isActive, NSApp.keyWindow == nil, let app = NSRunningApplication(processIdentifier: pid) else { return }
            NSApp.yieldActivation(to: app)
            app.activate(from: .current)
        }
    }
    /// Another theme or language: the same tabs, drawn anew.
    static func restyle() { open_?.build(); if let w = open_, w.isKeyWindow { TermBar.show(for: w) } }
    /// The app is quitting: every program is told to end.
    static func hangUp() { open_?.recall.saveNow(); open_?.sessions.forEach { $0.pty?.hangUpNow() }; open_?.tabs.forEach { ($0.page as? FileDesk)?.close() } }

    let store = TermStore(folder: TermWindow.folder())
    var places: [TermSession.Kind] { store.servers.map { .saved($0) } + Self.hosts().map { .server($0) } }
    var tabs: [TermSpace] = []
    /// The tab that what is chosen in the Station goes into, when it was asked for from there.
    private weak var joining: TermSpace?
    var at = 0
    var space: TermSpace? { tabs.indices.contains(at) ? tabs[at] : nil }
    var sessions: [TermSession] { tabs.flatMap(\.panes) }
    /// The screen that has the keyboard.
    var current: TermSession? { space.flatMap { $0.body == .screens ? $0.current : nil } }
    var term: TermView? { stage?.focused?.term }

    var look: FormLook
    var root: TermRoot!, stage: TermStage!, start: TermStart!, files: TermFilesView!, strip: TermStrip!
    private var side: TermSide!, aside: TermPanel!, findBar: TermFindBar!, status: TermStatus!
    private var meter = TermMeter(), pulse: Timer?, counted: (tab: ObjectIdentifier, lines: Int, at: UInt64)?
    private var themeWatch: NSKeyValueObservation?

    private static let sizeKey = "terminalFontSize"
    private var fontSize: CGFloat {
        get { let v = UserDefaults.standard.double(forKey: Self.sizeKey); return TermView.sizes.contains(v) ? v : 12.5 }
        set { UserDefaults.standard.set(min(max(newValue, TermView.sizes.lowerBound), TermView.sizes.upperBound), forKey: Self.sizeKey) }
    }

    /// Dev Buddy's own look, from which a theme of the terminal starts.
    static func appLook() -> FormLook {
        FormLook(.of(theme: theme()), dark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }

    init() {
        look = TermTheme.saved.look(Self.appLook())
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        title = L("Terminal", "Terminal")
        minSize = NSSize(width: 560, height: 320)
        tabbingMode = .disallowed
        collectionBehavior.insert(.fullScreenPrimary)
        delegate = self
        build()
        center()
        setFrameAutosaveName("DevBuddyTerminal")
        themeWatch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.build() } }
    }

    // MARK: Parts

    func build() {
        look = TermTheme.saved.look(Self.appLook())
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        let behind = look.behind
        backgroundColor = behind.ground
        stage?.show([], front: 0, big: false, moves: false)
        let words = findBar?.isHidden == false ? findBar.field.stringValue : nil
        stage = TermStage(look)
        // The same page and place as before, in other colours: they may have been picked on the panel itself.
        let old = (start: start, aside: aside, root: root), held = aside.map { a in (firstResponder as? NSView)?.isDescendant(of: a) == true } ?? false
        start = TermStart(look); aside = TermPanel(look, app: Self.appLook())
        start.onOpen = { [weak self] in self?.open($0) }
        start.onGroup = { [weak self] in self?.open(group: $0) }
        start.onServer = { [weak self] in self?.edit(server: $0) }
        start.onRemoveServer = { [weak self] in self?.remove(server: $0) }
        start.onServerWith = { [weak self] in self?.edit(server: TermServer(key: $0), new: true) }
        start.onAddCommand = { [weak self] in self?.edit(command: nil) }
        start.deck.acts.keep = { [weak self] in self?.edit(command: $0) }
        start.onLibrary = { [weak self] in self?.showLibrary($0) }
        for d in [start.deck, aside.deck, aside.library] {
            d.onKeep = { [weak self] in self?.edit(command: $0.command, new: true) }
            d.onEdit = { [weak self] in self?.edit(command: $0) }
            d.onName = { [weak self] in self?.edit(command: $0, naming: true) }
            d.onRemove = { [weak self] in self?.remove(command: $0) }
            d.onAdd = { [weak self] in self?.edit(command: TermCommand(group: $0), new: true) }
            d.onRename = { [weak self] in self?.rename(folder: $0) }
            d.onUngroup = { [weak self] in self?.remove(folder: $0) }
        }
        start.onNewGroup = { [weak self] in self?.edit(group: TermGroup(places: $0), new: true) }
        start.onEditGroup = { [weak self] in self?.edit(group: $0) }
        start.onJoin = { [weak self] in self?.join($0, $1) }
        start.onRemoveGroup = { [weak self] in self?.remove(group: $0) }
        start.onDrag = { [weak self] kind, e in self?.drag(.place(kind), e) }
        start.onFiles = { [weak self] in self?.openFiles($0) }
        files = TermFilesView(look)
        files.host = self
        files.onTerminal = { [weak self] in self?.newTab($0) }
        for v in [stage, start, files] as [NSView] { look.frame(v) }
        side = TermSide(behind)
        side.onShelf = { [weak self] in guard let self else { return }; self.start.turn(to: $0); self.refresh(); self.focusScreen() }
        side.onScreen = { [weak self] i in guard let self, let t = self.space, t.panes.indices.contains(i) else { return }; if t.big { t.focus(on: t.panes[i]); self.arrange() }; self.focus(on: t.panes[i]) }
        side.onDragScreen = { [weak self] i, e in guard let self, let t = self.space, t.panes.indices.contains(i) else { return }; self.drag(.screen(t.panes[i]), e) }
        side.onSplit = { [weak self] in self?.splitMenu(under: $0) }
        aside.onRun = { [weak self] in self?.use($0, runs: true) }
        aside.onPaste = { [weak self] in self?.use($0) }
        aside.onKeep = { [weak self] c, ready in self?.edit(command: c, new: ready) }
        aside.settings.onTheme = { [weak self] in if $0 != TermTheme.saved { TermTheme.saved = $0; self?.build() } }
        aside.settings.onKeep = { [weak self] in self?.keep($0) }
        aside.settings.onKeys = { [weak self] in self?.showKeys() }
        aside.onAdd = { [weak self] in self?.edit(command: nil) }
        aside.onShut = { [weak self] in self?.root.over = false; self?.focusScreen() }
        aside.past.source = { [weak self] in self?.recall.all ?? [] }
        aside.past.isOn = TermRecall.isOn()
        aside.past.onSave = { [weak self] in self?.edit(command: TermCommand(text: $0.text), new: true) }
        aside.past.onRemove = { [weak self] in self?.recall.remove($0); self?.aside.past.changed() }
        aside.past.onTurn = { [weak self] in self?.record($0) }
        aside.past.onClear = { [weak self] in self?.clearPast() }
        strip = TermStrip(behind); strip.full = isFull
        strip.onPick = { [weak self] in self?.pick($0) }
        strip.onClose = { [weak self] in self?.closeTab($0) }
        strip.onDrag = { [weak self] i, e in guard let self, self.tabs.indices.contains(i) else { return }; self.drag(.tab(self.tabs[i]), e) }
        strip.onMenu = { [weak self] in self?.tabMenu($0, under: $1) }
        strip.onNew = { [weak self] in self?.newPage() }
        strip.onSplit = { [weak self] in self?.splitMenu(under: $0) }
        strip.onTogether = { [weak self] in self?.toggleTogether() }
        strip.onSide = { [weak self] in self?.toggleSide() }
        strip.onLog = { [weak self] in self?.showLog() }
        strip.onFind = { [weak self] in self?.showFind() }
        strip.onAside = { [weak self] in self?.toggleAside() }
        findBar = TermFindBar(look)
        findBar.field.delegate = self
        findBar.onStep = { [weak self] in self?.step($0) }
        findBar.onClose = { [weak self] in self?.hideFind() }
        status = TermStatus(behind) { [weak self] in self?.run(.keys) }
        showLists()
        if let s = old.start { start.follow(s) }
        if let a = old.aside { aside.follow(a) }
        root = TermRoot(side: side, aside: aside, strip: strip, stage: stage, pages: [start, files], find: findBar, status: status, as: old.root)
        contentView = root
        arrange()
        if let words { showFind(); findBar.field.stringValue = words; search() }
        if held, root.shown { root.layoutSubtreeIfNeeded(); aside.focus() } else { focusScreen() }
        measure()
    }
    private func showLists() {
        aside.show(store.commands, folders: store.folders)
        showStation()
    }
    private func showStation() { start.show(places, recent: store.recent, groups: store.groups, keys: TermServer.keys(), commands: store.commands, folders: store.folders) }
    func focusScreen() {
        if let term { makeFirstResponder(term) } else if space?.body == .start { start.focus() } else if space?.body == .files { files.focus() }
    }

    /// The tab in front, laid out. `moves`: its screens glide to where they go.
    func arrange(moves: Bool = false) {
        let s = space, on = s?.body == .screens
        stage.isHidden = !on; start.isHidden = s?.body != .start; files.isHidden = s?.body != .files
        files.show(s?.page as? FileDesk)
        root.screens = on
        let hidden = s?.showsSide == false
        if hidden != root.sideHidden {   // it comes in by itself; the page is simply where it should be
            root.sideHidden = hidden
            if !hidden { root.layoutSubtreeIfNeeded(); TermMotion.glide(side, from: side.frame.offsetBy(dx: -TermRoot.sideWidth, dy: 0), scales: false) }
        }
        let old = stage.panes
        stage.show(on ? s!.panes.map { p in old.first { $0.session === p } ?? pane(p) } : [], front: s?.focus ?? 0, big: s?.big ?? false, moves: moves)
        refresh()
    }
    private func pane(_ s: TermSession) -> TermPane {
        let p = TermPane(s, look, TermTheme.saved.terminal(look), fontSize: fontSize)
        p.onAgain = { [weak self, weak s] in guard let self, let s else { return }; self.alone { if s.start() { self.tabs.first { $0.panes.contains { $0 === s } }?.together = false } else { NSSound.beep() } }; self.refresh(); self.focus(on: s) }
        p.onClose = { [weak self, weak s] in if let s { self?.closeScreen(s) } }
        p.onBig = { [weak self, weak s] in if let s { self?.toggleBig(s) } }
        p.onApart = { [weak self, weak s] in if let s { self?.apart(s) } }
        p.onDrag = { [weak self, weak s] e in if let s { self?.drag(.screen(s), e) } }
        p.onFocus = { [weak self, weak s] in
            guard let self, let s, let space = self.space, space.current !== s else { return }
            self.closeFind()
            space.focus(on: s)
            self.arrange(); self.measure()
        }
        p.term.others = { [weak self, weak s] in
            guard let space = self?.space, space.together else { return [] }
            return space.typists.filter { $0 !== s && $0.pty != nil }
        }
        return p
    }
    private func focus(on s: TermSession) { if let p = stage.panes.first(where: { $0.session === s }) { makeFirstResponder(p.term) } }

    /// Tabs, the screens' own bars and the marks in the list, as they are now.
    func refresh() {
        let names = tabs.map(Self.name)
        strip.show(zip(tabs, names).map { t, n in
            TermStrip.Tab(id: ObjectIdentifier(t), name: n, icon: Self.icon(t), ended: !t.panes.isEmpty && t.panes.allSatisfy { $0.ended != nil }, alone: t.panes.count < 2)
        }, at: at, screens: space?.body == .screens, all: (space?.panes.count ?? 0) > 1 ? space?.reach : nil, side: (space?.panes.count ?? 0) > 1)
        title = names.indices.contains(at) ? names[at] : L("Terminal", "Terminal")
        side.show(shelf: space?.body == .start ? start.shelf : nil, counts: start.counts, screens: space?.panes.map { (Self.name($0), $0.ended != nil) } ?? [], front: space?.focus ?? 0)
        guard let s = space else { return }
        root.onServer = s.current?.kind.server != nil
        aside.show(place: current?.kind.id, local: current?.kind == .local, screens: s.body == .screens ? s.reach : 0)
        for p in stage.panes {
            p.show(.init(title: Self.name(p.session), server: p.session.kind != .local, many: s.panes.count > 1, front: p.session === s.current, together: s.together && p.session.ended == nil, big: s.big))
        }
    }
    static func name(_ s: TermSession) -> String {
        if let name = s.kind.server { return name }
        let t = s.with { $0.title }
        return t.isEmpty ? L("This Mac", "Máy này") : t
    }
    static func name(_ t: TermSpace) -> String {
        if !t.name.isEmpty { return t.name }
        if let d = t.page as? FileDesk { return L("Files · \(d.name)", "File · \(d.name)") }
        guard t.body != .start, let c = t.current else { return L("Station", "Trạm") }
        return name(c) + (t.panes.count > 1 ? " +\(t.panes.count - 1)" : "")
    }
    private static func icon(_ t: TermSpace) -> String {
        if t.body != .screens { return t.body == .start ? "house" : "folder" }
        return t.panes.count > 1 ? "square.grid.2x2" : t.current?.kind == .local ? "laptopcomputer" : "server.rack"
    }

    // MARK: What it costs

    /// Once a second, and only while the window can be seen.
    func windowDidChangeOcclusionState(_ n: Notification) { beat() }
    func beat() {
        guard occlusionState.contains(.visible), !tabs.isEmpty else { pulse?.invalidate(); pulse = nil; return }
        guard pulse == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.measure(again: true) } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        pulse = t
        measure(again: true)
    }
    /// `again`: a new reading; without it only what belongs to the screen in front is said anew.
    private var said = TermStatus.Now()
    func measure(again: Bool = false) {
        let all = sessions
        if again {
            meter.sample(all.compactMap { $0.pty?.device })
            said.cpu = meter.cpu; said.programs = Int(meter.programs)
            said.logs = all.reduce(0) { $0 + $1.with { $0.history.footprint } }
        }
        said.tabs = all.count
        said.typing = space?.reach ?? 0
        said.plain = current == nil
        guard let s = current else {
            said.lines = 0; said.bytes = 0; said.speed = 0; counted = nil
            return status.say(said)
        }
        let (lines, total) = s.with { core -> (Int, Int) in
            said.most = core.history.limit; said.mostBytes = core.history.bytesLimit; said.bytes = core.history.bytes
            return (core.history.count, core.linesCome)
        }
        said.lines = lines
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        if let c = counted, c.tab == ObjectIdentifier(s) {
            if now - c.at > 500_000_000 { said.speed = Int((Double(max(0, total - c.lines)) / (Double(now - c.at) / 1e9)).rounded()); counted = (c.tab, total, now) }
        } else { said.speed = 0; counted = (ObjectIdentifier(s), total, now) }
        status.say(said)
    }

    // MARK: Tabs and screens

    static func launch(_ kind: TermSession.Kind) -> TermLaunch? {
        switch kind {
        case .local: .shell()
        case .server(let h): .server(h, ssh: ssh)
        case .saved(let s): .server(s, ssh: ssh)
        }
    }

    /// A tab of its own for this place.
    func newTab(_ kind: TermSession.Kind) {
        let t = TermSpace(.screens)
        if put([kind], in: t) { tabs.append(t); pick(tabs.count - 1) }
    }
    /// The page to choose from; the one that is open already, if there is one.
    func newPage() {
        if let i = tabs.firstIndex(where: { $0.body == .start }) { return pick(i) }
        tabs.append(TermSpace(.start))
        pick(tabs.count - 1)
    }
    /// Opens these places in that tab and starts them. False when none could be.
    @discardableResult
    private func put(_ kinds: [TermSession.Kind], in t: TermSpace, at i: Int? = nil) -> Bool {
        guard kinds.count <= t.room else { full(); return false }
        var failed: TermLaunch?
        let g = term?.gridSize ?? (cols: 100, rows: 30)
        var list: [TermSession] = []
        for kind in kinds {
            guard let launch = Self.launch(kind) else { continue }
            let s = TermSession(kind, launch, cols: max(g.cols, 20), rows: max(g.rows, 5), keep: .saved())
            s.onChange = { [weak self, weak s] in
                guard let self, let s else { return }
                // A shell that was left with `exit` has nothing more to say.
                if s.ended == 0, s.kind == .local { return self.drop(s) }
                self.refresh()
            }
            s.records = TermRecall.isOn()
            s.onRan = { [weak self, weak s] c in if let self, let s { self.recall.add(c, place: s.kind.id, name: s.kind.server ?? ""); self.aside.past.changed() } }
            if s.start() { list.append(s); if kind != .local { store.visited(kind.id) } } else { failed = launch }
        }
        if let failed {
            let a = NSAlert()
            a.messageText = L("The shell could not be started", "Không mở được shell")
            a.informativeText = L("Check your login shell: \(failed.path)", "Kiểm tra lại shell đăng nhập: \(failed.path)")
            a.runModal()
        }
        guard !list.isEmpty else { if failed == nil { NSSound.beep() }; return false }
        alone { t.add(list, at: i) }
        showStation()
        return true
    }
    /// The files of a server and of this Mac. One page for each server.
    func openFiles(_ kind: TermSession.Kind) {
        if let i = tabs.firstIndex(where: { ($0.page as? FileDesk)?.kind.id == kind.id }) { return pick(i) }
        guard let d = FileDesk(kind, ssh: Self.ssh) else { return NSSound.beep() }
        let t = TermSpace(.files)
        t.page = d
        store.visited(kind.id)
        if let s = space, s.body == .start { tabs[at] = t } else { tabs.append(t); at = tabs.count - 1 }
        closeFind()
        arrange(); TermMotion.turn(files); measure(); beat(); focusScreen()
    }
    /// Beside the screen in front, or at that place; in a page to choose from, instead of it.
    func open(_ kinds: [TermSession.Kind], at i: Int? = nil) {
        guard let t = space else { return }
        guard put(kinds, in: t, at: i ?? (t.body == .screens ? t.focus + 1 : nil)) else { return }
        if let to = joining, to !== t, tabs.contains(where: { $0 === to }) { joining = nil; start.joining = nil; return merge(t, into: to) }
        closeFind()
        arrange(moves: true); measure(); focusScreen()
    }
    private func open(group g: TermGroup) {
        guard let t = space else { return }
        let all = [.local] + places, kinds = g.found(in: all), gone = g.missing(from: all).map(g.name(ofMissing:))
        if !kinds.isEmpty {
            t.name = g.name; t.saved = g.id
            open(kinds)
            if t.body == .start { t.name = ""; t.saved = nil; return }
        }
        if !gone.isEmpty { tell(missing: gone, of: g, none: kinds.isEmpty) }
    }
    /// The others are open; this says who is not, and leads to where that is put right.
    private func tell(missing names: [String], of g: TermGroup, none: Bool) {
        guard attachedSheet == nil else { return }
        let who = names.prefix(4).joined(separator: ", ") + (names.count > 4 ? "…" : ""), a = NSAlert()
        a.messageText = none ? L("No server of “\(g.name)” is there any more", "Nhóm “\(g.name)” không còn server nào")
            : L("“\(g.name)” opened without \(who)", "Đã mở nhóm “\(g.name)”, còn thiếu \(who)")
        a.informativeText = L("\(none ? who + ": " : "")removed from the list or renamed. The group still has its place; edit the group to take it out or pick another.",
                              "\(none ? who + ": " : "")server đã bị xoá hoặc đổi tên. Nhóm vẫn giữ chỗ của server đó; sửa nhóm để bỏ ra hoặc chọn server khác.")
        a.addButton(withTitle: L("Close", "Đóng")).keyEquivalent = "\r"
        a.addButton(withTitle: L("Edit the group…", "Sửa nhóm…"))
        a.beginSheetModal(for: self) { [weak self] r in
            guard let self else { return }
            a.window.orderOut(nil)
            if r == .alertSecondButtonReturn { self.edit(group: g) } else { self.focusAgain() }
        }
    }
    func pick(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        if tabs[i] !== space || !findBar.isHidden { closeFind() }
        let other = tabs[i] !== space
        joining = nil; start.joining = nil
        at = i
        arrange()
        if other { TermMotion.turn(stage.isHidden ? start.isHidden ? files : start : stage) }
        measure(); beat()
        focusScreen()
    }
    func closeTab(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        let t = tabs[i]
        // The last page: the window goes with it.
        if tabs.count == 1, t.body == .start, keepsDraft({ [weak self] in self?.closeTab(0) }) { return }
        guard agreed(t.panes, copying: (t.page as? FileDesk)?.isCopying == true), let k = tabs.firstIndex(where: { $0 === t }) else { return }
        if t.body != .start { closed = closed.suffix(9) + [Closed(kinds: t.panes.map(\.kind), files: (t.page as? FileDesk)?.kind, name: t.name, saved: t.saved, at: k)] }
        t.panes.forEach { $0.close() }
        (t.page as? FileDesk)?.close()
        gone(k)
    }
    /// The tabs that were closed, the latest last: only where they led to, nothing of what was in them.
    private struct Closed { var kinds: [TermSession.Kind], files: TermSession.Kind?, name: String, saved: String?, at: Int }
    private var closed: [Closed] = []
    /// The last one again, with new terminals in it.
    private func reopen() {
        guard let c = closed.popLast() else { return NSSound.beep() }
        if let f = c.files { return openFiles(f) }
        let t = TermSpace(.screens)
        t.name = c.name; t.saved = c.saved
        guard put(c.kinds, in: t) else { return }
        let i = min(c.at, tabs.count)
        tabs.insert(t, at: i)
        if i <= at { at += 1 }   // the one in front moved over
        pick(i)
    }
    private func closeScreen(_ s: TermSession) { if agreed([s]) { drop(s) } }
    /// Cmd-W: the screen in front, and with the last one the tab.
    private func closeFront() { if let s = current, space!.panes.count > 1 { closeScreen(s) } else { closeTab(at) } }
    private func drop(_ s: TermSession) {
        guard let i = tabs.firstIndex(where: { $0.panes.contains { $0 === s } }) else { return }
        let had = i == at && firstResponder is TermView
        if i == at { closeFind() }
        s.close()
        tabs[i].take(s)
        if tabs[i].panes.isEmpty { return gone(i) }
        guard i == at else { return refresh() }
        arrange(moves: true); measure()
        if had { focusScreen() }
    }
    /// The tab is no more.
    private func gone(_ i: Int) {
        let shown = i == at
        if shown { closeFind() }
        let wasStation = tabs.remove(at: i).body == .start
        if tabs.isEmpty { return wasStation ? close() : newPage() }   // the last terminal gone: back to where one is chosen
        if i < at || at >= tabs.count { at = max(0, at - 1) }
        if shown { pick(at) } else { refresh() }
    }
    func full() {
        tell(L("A tab holds \(TermTiling.most) screens at most.", "Một tab chứa tối đa \(TermTiling.most) màn."))
    }

    private func toggleBig(_ s: TermSession) {
        guard let t = space, t.panes.count > 1 else { return }
        t.focus(on: s); t.big.toggle()
        arrange(moves: true); measure(); focusScreen()
    }
    /// Runs what puts a screen in or starts one again. Typing in all goes off with it, and that is said.
    private func alone(_ change: () -> Void) {
        let was = tabs.count(where: \.together)
        change()
        if tabs.count(where: \.together) < was { note(L("There is another screen, so you type in one only. To type in all again:", "Có thêm màn nên đã tắt gõ vào mọi màn. Bật lại:"), .together) }
    }
    /// A short line under the tabs that goes by itself.
    private func note(_ words: String, _ act: TermAct? = nil) {
        let r = strip.convert(strip.bounds, to: root)
        TermHintBoard.shared.say(words, act, under: NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 6), in: root, look)
    }
    private func toggleTogether() {
        guard let t = space, t.panes.count > 1 else { return }
        t.together.toggle()
        // From a form the keyboard stays in the form: what is typed there is never for the screens.
        refresh(); measure(); focusAgain()
    }
    /// Out of its tab, into one of its own right after it.
    func apart(_ s: TermSession, at i: Int? = nil) {
        guard let from = tabs.firstIndex(where: { $0.panes.contains { $0 === s } }), tabs[from].panes.count > 1 else { return }
        tabs[from].take(s)
        let t = TermSpace(.screens); t.add([s])
        let to = min(i ?? from + 1, tabs.count)
        tabs.insert(t, at: to)
        pick(to)
    }
    /// All the screens of one tab into another.
    func merge(_ a: TermSpace, into b: TermSpace, at i: Int? = nil) {
        guard a !== b, !a.panes.isEmpty else { return }
        guard a.panes.count <= b.room else { return full() }
        let list = a.panes
        list.forEach(a.take)
        if b.name.isEmpty { b.name = a.name; b.saved = a.saved }
        alone { b.add(list, at: i) }
        tabs.removeAll { $0 === a }
        showing(b)
    }
    /// Goes to a tab after screens or tabs were moved about.
    func showing(_ t: TermSpace) {
        let same = space === t
        at = tabs.firstIndex { $0 === t } ?? 0
        closeFind()
        arrange(moves: same || !stage.panes.isEmpty); measure(); beat(); focusScreen()
    }
    private func walk(_ dx: Int, _ dy: Int) {
        guard let t = space, t.body == .screens, let i = TermTiling.next(from: t.focus, dx: dx, dy: dy, in: stage.spots) else { return }
        if t.big { closeFind(); t.focus(on: t.panes[i]); arrange(); measure(); focusScreen() } else { focus(on: t.panes[i]) }
    }
    /// The screen in front one place on, or the tab when it is the only one.
    private func shift(_ by: Int) {
        guard let t = space else { return }
        if let s = t.current, t.panes.count > 1 {
            let to = t.focus + by
            guard t.panes.indices.contains(to) else { return }
            t.move(s, to: by > 0 ? to + 1 : to)
            arrange(moves: true)
        } else if tabs.indices.contains(at + by) { tabs.swapAt(at, at + by); at += by; refresh() }
    }

    private func splitMenu(under v: NSView) {
        guard let t = space, t.body == .screens, attachedSheet == nil else { return }
        guard t.room > 0 else { return full() }
        func item(_ k: TermSession.Kind, keys: String = "", apart: Bool = false) -> TermChoiceItem {
            TermChoiceItem(title: k.server ?? L("This Mac", "Máy này"), keys: keys, icon: k == .local ? "laptopcomputer" : "server.rack", apart: apart) { [weak self] in self?.open([k]) }
        }
        let same = t.current?.kind ?? .local
        var rest = places.filter { $0.id != same.id }
        rest.sort { (store.recent.firstIndex(of: $0.id) ?? 99) < (store.recent.firstIndex(of: $1.id) ?? 99) }
        var list = [item(same, keys: TermKeys.label(.split))]
        if same != .local { list.append(item(.local)) }
        for (i, k) in rest.prefix(8).enumerated() { list.append(item(k, apart: i == 0)) }
        if rest.count > 8 {
            list.append(TermChoiceItem(title: L("Other servers…", "Server khác…"), icon: "house", apart: true) { [weak self, weak t] in
                guard let self, let t else { return }
                self.start.turn(to: .servers); self.newPage()
                self.joining = t; self.start.joining = Self.name(t)
            })
        }
        TermMenu.open(list, under: v, width: 240, look)
    }
    private func tabMenu(_ i: Int, under v: NSView) {
        guard tabs.indices.contains(i), attachedSheet == nil else { return }
        let t = tabs[i]
        var list: [TermChoiceItem] = []
        if !t.panes.isEmpty {
            list.append(TermChoiceItem(title: L("Rename…", "Đổi tên…"), icon: "pencil") { [weak self] in self?.rename(t) })
            if t.panes.count >= TermGroup.fewest { list.append(TermChoiceItem(title: L("Save as a group…", "Lưu thành nhóm…"), icon: "square.grid.2x2") { [weak self] in self?.save(group: t) }) }
            for (n, o) in tabs.filter({ $0 !== t && $0.body == .screens && $0.room >= t.panes.count }).prefix(5).enumerated() {
                list.append(TermChoiceItem(title: L("Into “\(Self.name(o))”", "Gộp vào “\(Self.name(o))”"), icon: "arrow.right.square", apart: n == 0) { [weak self] in self?.merge(t, into: o) })
            }
        }
        list.append(TermChoiceItem(title: L("Close", "Đóng"), keys: i == at && t.panes.count < 2 ? TermKeys.label(.close) : "", icon: "xmark", apart: !list.isEmpty) { [weak self] in if let k = self?.tabs.firstIndex(where: { $0 === t }) { self?.closeTab(k) } })
        TermMenu.open(list, under: v, width: 240, look)
    }
    private func rename(_ t: TermSpace) {
        guard attachedSheet == nil else { return }
        present(TermNameSheet(look, L("Name of the tab", "Tên tab"), L("Left empty, the tab is called after its server.", "Để trống thì tab lấy tên server."), t.name, needed: false) { [weak self] n in
            t.name = n; self?.refresh(); return nil
        })
    }
    private func save(group t: TermSpace) {
        let old = t.saved.flatMap { id in store.groups.first { $0.id == id } }
        edit(group: TermGroup(id: old?.id ?? UUID().uuidString, name: t.name, places: t.panes.map(\.kind.id)), new: true) { [weak self, weak t] g in
            guard let self else { return nil }
            var g = g
            if let old, old.name != g.name { g.id = UUID().uuidString }   // the same name again: its new screens; another name: another group
            if let wrong = self.saving({ try self.store.put(g) }) { return wrong }
            t?.name = g.name; t?.saved = g.id
            self.refresh()
            return nil
        }
    }

    /// Asks before a program that is still running is ended.
    private func agreed(_ list: [TermSession], copying: Bool = false) -> Bool {
        if copying {
            let a = NSAlert()
            a.messageText = L("Stop copying files?", "Dừng chép file?")
            a.informativeText = L("The file under way is dropped; those that are done stay.", "File đang chép dở bị bỏ, file đã chép xong vẫn còn.")
            a.addButton(withTitle: L("Close and stop", "Đóng và dừng"))
            a.addButton(withTitle: L("Keep copying", "Chép tiếp")).keyEquivalent = "\u{1b}"
            guard a.runModal() == .alertFirstButtonReturn else { return false }
        }
        let busy = list.compactMap(\.busyWith)
        guard !busy.isEmpty else { return true }
        let a = NSAlert()
        a.alertStyle = .warning
        let names = Array(Set(busy)).sorted().prefix(4).joined(separator: ", ")
        a.messageText = busy.count == 1 ? L("End \(names)?", "Dừng \(names)?") : L("End \(busy.count) running programs?", "Dừng \(busy.count) chương trình đang chạy?")
        a.informativeText = busy.count == 1 ? L("It is still running and would be stopped.", "Chương trình vẫn đang chạy, đóng thì nó dừng theo.")
            : L("Still running: \(names).", "Đang chạy: \(names).")
        a.addButton(withTitle: L("Close and end", "Đóng và dừng"))
        a.addButton(withTitle: L("Keep open", "Để nguyên")).keyEquivalent = "\u{1b}"
        return a.runModal() == .alertFirstButtonReturn
    }

    /// Something is typed in a form: it is asked about on the panel, and `then` runs when it may go.
    private func keepsDraft(_ then: @escaping () -> Void) -> Bool {
        guard let f = aside.form, f.changed else { return false }
        if !root.shown { root.flip(visit: true); lent = true }
        aside.showForm(); root.layoutSubtreeIfNeeded()
        f.ask { [weak self] in self?.aside.takeForm(); then() }
        return true
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { !keepsDraft { [weak self] in self?.performClose(nil) } && agreed(sessions, copying: tabs.contains { ($0.page as? FileDesk)?.isCopying == true }) }
    func windowWillClose(_ notification: Notification) {
        recall.saveNow()
        stage.show([], front: 0, big: false, moves: false)
        sessions.forEach { $0.close() }
        tabs.forEach { ($0.page as? FileDesk)?.close() }
        files.show(nil)
        tabs = []
        themeWatch = nil
        pulse?.invalidate(); pulse = nil
        Self.open_ = nil
        TermBar.hide()
        NSApp.setActivationPolicy(.accessory)
    }
    func windowDidBecomeKey(_ notification: Notification) { showLists(); refresh(); TermBar.show(for: self) }
    /// A form of its own over the window leaves the menu where it is.
    func windowDidResignKey(_ notification: Notification) { DispatchQueue.main.async { [weak self] in if self?.isKeyWindow != true, self?.attachedSheet == nil { TermBar.hide() } } }

    private func toggleSide() {
        guard let t = space, t.panes.count > 1 else { return }   // the Station is nothing without it, and one terminal has nothing to list
        root.slide { root.sideHidden.toggle() }
        t.side = !root.sideHidden
    }
    /// `typing`: opened from the keyboard, so the search has it next.
    private func toggleAside(typing: Bool = false) {
        root.flip(); lent = false
        if root.shown, typing || aside.isForm { aside.focus() } else if !root.shown || firstResponder === self { focusScreen() }
    }
    /// The settings, on the panel; asked for again, back to what was there.
    private func toggleSettings() {
        let open = root.shown
        if !open { root.flip(visit: true) }
        let stays = aside.turnSettings(open: open)
        if !stays { root.leave() }
        if aside.page == .settings || aside.isForm, stays { aside.focus() } else { focusScreen() }
    }
    private func showLibrary(_ words: String) {
        if !root.shown { root.flip() }
        aside.showLibrary(words); aside.focus()
    }
    /// New limits for the logs, at once; asked first where lines that are kept now would go.
    private func keep(_ k: TermKeep) {
        guard attachedSheet == nil else { return aside.settings.show(.saved(), .saved) }
        func take() {
            k.save()
            sessions.forEach { $0.keep(k) }
            stage.panes.forEach { $0.term.wake() }
            aside.settings.show(k, .saved); measure()
        }
        let cut = sessions.count { s in s.with { k.cuts(lines: $0.history.count, bytes: $0.history.bytes) } }
        guard cut > 0 else { return take() }
        let a = NSAlert()
        a.messageText = L("Drop the oldest lines now?", "Bỏ các dòng cũ nhất ngay bây giờ?")
        a.informativeText = L(cut == 1 ? "1 screen has more than this in its log. What is over goes, and cannot be brought back." : "\(cut) screens have more than this in their logs. What is over goes, and cannot be brought back.",
                              "\(cut) màn đang giữ log nhiều hơn mức này. Phần vượt mức sẽ mất, không lấy lại được.")
        a.addButton(withTitle: L("Drop them", "Bỏ dòng cũ")).hasDestructiveAction = true
        a.addButton(withTitle: L("Keep them", "Giữ nguyên")).keyEquivalent = "\u{1b}"
        a.beginSheetModal(for: self) { [weak self] r in if r == .alertFirstButtonReturn { take() } else { self?.aside.settings.show(.saved(), .saved) } }
    }

    // MARK: The history

    private lazy var recall = TermRecall(folder: store.url.deletingLastPathComponent())
    private func record(_ on: Bool) {
        TermRecall.turn(on: on)
        sessions.forEach { $0.records = on }
        aside.past.isOn = on
    }
    private func clearPast() {
        guard attachedSheet == nil else { return }
        let a = NSAlert(), n = recall.all.count
        a.messageText = L("Clear the whole history?", "Xoá toàn bộ lịch sử?")
        a.informativeText = L("\(n) commands of every server go, and cannot be brought back. Saved commands stay.", "\(n) lệnh của mọi server sẽ mất, không lấy lại được. Các lệnh đã lưu vẫn còn.")
        a.addButton(withTitle: L("Clear all", "Xoá tất cả")).hasDestructiveAction = true
        a.addButton(withTitle: L("Keep", "Giữ lại")).keyEquivalent = "\u{1b}"
        a.beginSheetModal(for: self) { [weak self] r in
            if r == .alertFirstButtonReturn { self?.recall.clear(); self?.aside.past.changed() }
            self?.focusAgain()
        }
    }

    // MARK: The whole display

    var isFull: Bool { styleMask.contains(.fullScreen) }
    func windowWillEnterFullScreen(_ notification: Notification) { strip.full = true }
    func windowWillExitFullScreen(_ notification: Notification) { strip.full = false }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { strip.full = false }
    func windowDidFailToExitFullScreen(_ window: NSWindow) { strip.full = true }

    /// The tabs and the list lie over the title bar, so macOS never sees two clicks there: they are taken here.
    override func sendEvent(_ e: NSEvent) {
        if waits, e.type == .leftMouseDown { waits = false; makeKeyAndOrderFront(nil) }
        // A panel that lies over the terminal goes when the terminal beside it is wanted again.
        if e.type == .leftMouseDown, attachedSheet == nil, let root, root.over, root.isPage(root.convert(e.locationInWindow, from: nil)) { root.over = false }
        super.sendEvent(e)
        guard e.type == .leftMouseUp, e.clickCount == 2, !isFull, attachedSheet == nil, let root, isTop(e.locationInWindow, root) else { return }
        let d = UserDefaults.standard
        switch TermTopClick(action: d.string(forKey: "AppleActionOnDoubleClick"), old: d.bool(forKey: "AppleMiniaturizeOnDoubleClick")) {
        case .zoom: super.zoom(nil)
        case .minimize: miniaturize(nil)
        case .nothing: break
        }
    }
    private func isTop(_ p: NSPoint, _ root: TermRoot) -> Bool {
        let at = root.convert(p, from: nil)
        guard at.y >= 0, at.y < TermRoot.top, let v = contentView?.superview?.hitTest(p) else { return false }
        return v === strip || v === side || v === root
    }

    // MARK: Keys

    override func performKeyEquivalent(with e: NSEvent) -> Bool { shortcut(e) || super.performKeyEquivalent(with: e) }

    /// Which key does what is in `TermKeys`.
    private func shortcut(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown, attachedSheet == nil, let s = TermKeys.stroke(e.modifierFlags, e.charactersIgnoringModifiers ?? "", e.keyCode) else { return false }
        switch s {
        case .tab(let n): pick(n == 9 ? tabs.count - 1 : n - 1)
        case .act(let a): if !e.isARepeat || Self.repeats.contains(a) { run(a) }
        }
        return true
    }
    /// Held down, these go on.
    private static let repeats: Set<TermAct> = [.nextTab, .previousTab, .left, .right, .up, .down, .moveLeft, .moveRight, .next, .previous, .larger, .smaller]

    /// Whether there is something for it to work on just now.
    func can(_ a: TermAct) -> Bool {
        let screens = space?.body == .screens, several = (space?.panes.count ?? 0) > 1
        return switch a {
        case .newTab, .commands, .settings, .keys, .full, .minimize, .shut: true
        case .close: !tabs.isEmpty
        case .reopen: !closed.isEmpty
        case .nextTab, .previousTab: tabs.count > 1
        case .split, .splitChoose, .log, .next, .previous, .clear, .larger, .smaller, .usual: screens
        case .find: screens || space?.body == .files
        case .left, .right, .up, .down, .big, .together, .side: screens && several
        case .moveLeft, .moveRight: several || tabs.count > 1
        case .files: screens && current?.kind != .local
        case .again: space?.body == .files
        }
    }
    func run(_ a: TermAct) {
        guard attachedSheet == nil else { return }
        if a == .together, !can(a) { 
            return space?.body == .screens ? note(L("That needs two screens or more. Add one:", "Cần từ hai màn trở lên. Thêm một màn:"), .splitChoose) : note(L("That needs a tab with two screens or more", "Cần một tab có từ hai màn trở lên"))
        }
        guard can(a) else { return NSSound.beep() }
        switch a {
        case .newTab: newPage()
        case .close: closeFront()
        case .reopen: reopen()
        case .nextTab: pick((at + 1) % tabs.count)
        case .previousTab: pick((at + tabs.count - 1) % tabs.count)
        case .split: if let s = current { open([s.kind]) }
        case .splitChoose: strip.askSplit()
        case .left: walk(-1, 0)
        case .right: walk(1, 0)
        case .up: walk(0, -1)
        case .down: walk(0, 1)
        case .moveLeft: shift(-1)
        case .moveRight: shift(1)
        case .big: if let s = current { toggleBig(s) }
        case .together: toggleTogether()
        case .commands: toggleAside(typing: true)
        case .log: showLog()
        case .files: if let k = current?.kind { openFiles(k) }
        case .find: if space?.body == .files { files.column(files.left.table === firstResponder ? .mac : .server).flipFilter() } else { showFind() }
        case .next: step(1)
        case .previous: step(-1)
        case .clear: current?.with { $0.clearAll() }; current?.anchor = nil; current?.selection = nil; current?.send([12]); term?.scrollToEnd()
        case .larger: zoom(1)
        case .smaller: zoom(-1)
        case .usual: zoom(12.5 - fontSize)
        case .again: (space?.page as? FileDesk)?.again(.mac); (space?.page as? FileDesk)?.again(.server)
        case .full: toggleFullScreen(nil)
        case .side: toggleSide()
        case .settings: toggleSettings()
        case .keys: showKeys()
        case .minimize: miniaturize(nil)
        case .shut: performClose(nil)   // the window, not Dev Buddy: it stays in the menu bar
        }
    }
    @objc func pickFromBar(_ i: NSMenuItem) { if let a = (i.representedObject as? String).flatMap(TermAct.init) { run(a) } }
    override func validateMenuItem(_ i: NSMenuItem) -> Bool {
        guard i.action == #selector(pickFromBar(_:)) else { return super.validateMenuItem(i) }
        guard let a = (i.representedObject as? String).flatMap(TermAct.init) else { return false }
        i.state = (a == .commands && root.shown) || (a == .settings && root.shown && aside.page == .settings) || (a == .together && space?.together == true) || (a == .side && !root.sideHidden && can(.side)) ? .on : .off
        return attachedSheet == nil && can(a)
    }
    private func zoom(_ by: CGFloat) { fontSize += by; stage.panes.forEach { $0.term.fontSize = fontSize } }

    // MARK: Find

    private var hits: [TermSelection] = [], hit = -1, search_ = 0

    private func showFind() {
        guard term != nil else { return }
        root.over = false
        findBar.isHidden = false
        root.needsLayout = true
        makeFirstResponder(findBar.field)
    }
    private func hideFind() { closeFind(); focusScreen() }
    private func closeFind() {
        guard !findBar.isHidden else { return }
        findBar.isHidden = true
        findBar.field.stringValue = ""
        hits = []; hit = -1; search_ += 1
        term?.marked = TermFind(""); term?.current = nil
    }
    func controlTextDidChange(_ n: Notification) { search() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)): hideFind()
        case #selector(NSResponder.insertNewline(_:)): step(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? 1 : -1)
        default: return false
        }
        return true
    }
    /// Looks through everything away from the main thread, and lands on the newest match.
    private func search(then move: Int = 0) {
        let words = findBar.field.stringValue
        search_ += 1
        term?.marked = TermFind(words)
        guard let s = current, !words.isEmpty else { hits = []; hit = -1; term?.current = nil; findBar.count(nil); return }
        let mine = search_, before = hits.indices.contains(hit) && move != 0 ? hits[hit] : nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = s.find(words)
            DispatchQueue.main.async {
                guard let self, self.search_ == mine else { return }
                self.hits = found
                let was = before.flatMap { b in found.firstIndex { $0 == b } }
                self.hit = found.isEmpty ? -1 : was.map { ($0 + move + found.count) % found.count } ?? found.count - 1
                self.showHit()
            }
        }
    }
    /// The next one down (1) or up (-1). Looked for again each time, as new lines keep coming.
    private func step(_ by: Int) {
        guard !findBar.isHidden else { return showFind() }
        search(then: by)
    }
    private func showHit() {
        findBar.count(hits.isEmpty ? (0, 0) : (hit + 1, hits.count))
        guard hits.indices.contains(hit) else { term?.current = nil; return }
        term?.current = hits[hit]
        term?.reveal(row: hits[hit].from.row)
    }

    // MARK: Forms

    func present(_ sheet: TermSheet) {
        beginSheet(sheet) { [weak self] _ in self?.focusAgain() }
        sheet.focusFirst()
    }
    /// Why nothing should be typed into these screens just now.
    private static func wall(_ list: [TermSession]) -> String? {
        let up = list.filter { $0.ended == nil }
        guard !up.isEmpty else { return L("This screen has ended. Start it again first.", "Màn này đã dừng. Hãy chạy lại trước.") }
        let busy = up.compactMap(\.busyWith)
        guard let first = busy.first else { return nil }
        return up.count == 1 ? L("This screen is running \(first). Leave it first.", "Màn này đang chạy \(first). Thoát ra trước đã.")
            : L("\(busy.count) of the screens are busy (\(first)). Leave that first, or press \(TermKeys.label(.together)) to type in one only.", "\(busy.count) màn đang bận (\(first)). Thoát ra trước, hoặc nhấn \(TermKeys.label(.together)) để chỉ gõ vào một màn.")
    }
    private func type(_ words: String, into list: [TermSession]) {
        for s in list { s.anchor = nil; s.send(words) }
        term?.scrollToEnd()
    }
    private func showLog() {
        guard attachedSheet == nil, let s = current else { return }
        let list = space?.typists ?? [s]
        let sheet = TermLogSheet(look, place: list.count == 1 ? Self.name(s) : L("\(list.count) screens", "\(list.count) màn"))
        sheet.blocked = { Self.wall(list) }
        sheet.onRun = { [weak self] command in self?.type(command + "\r", into: list) }
        present(sheet)
    }

    // MARK: Saved servers and commands

    /// Changes the file and shows it; answers with what went wrong.
    private func saving(_ body: () throws -> Void) -> String? {
        do { try body() } catch TermStore.Failure.unreadable {
            return L("Not saved: \(store.url.lastPathComponent) is damaged or from a newer version. It was left as it is.",
                     "Chưa lưu: file \(store.url.lastPathComponent) bị hỏng hoặc thuộc bản mới hơn. File vẫn được giữ nguyên.")
        } catch TermStore.Failure.full { return L("Not saved: the list is full.", "Chưa lưu: danh sách đã đầy.") }
        catch { return L("Not saved: the file could not be written.", "Chưa lưu: không ghi được file.") }
        showLists()
        refresh()
        return nil
    }
    /// Opens a form on the panel, and the panel for it if it is shut. One at a time: the one that is open goes first, and only after
    /// a question when something was typed in it.
    private func fill(_ make: @escaping (FormLook) -> TermForm, then: @escaping () -> Void = {}) {
        guard attachedSheet == nil else { return }
        if keepsDraft({ [weak self] in self?.fill(make, then: then) }) { return }
        let shown = root.shown
        if home == nil { home = whereFrom() }
        if !shown { lent = true; aside.takeForm(); aside.start() }
        aside.open(make) { [weak self] saved in
            guard let self else { return }
            let back = self.home, lent = self.lent || self.root.held
            self.home = nil; self.lent = false
            if lent { self.root.leave() }
            if saved { then() }
            if let back { back() } else { self.focusScreen() }
        }
        if shown { aside.slideForm() } else { root.flip(visit: true) }
        root.layoutSubtreeIfNeeded()
        aside.form?.focusFirst()
    }
    /// The panel was opened only for a form, and shuts after it.
    private var lent = false
    /// Back to where the keyboard was when the form was opened.
    private var home: (() -> Void)?
    private func whereFrom() -> () -> Void {
        let r = firstResponder as? NSView, v = (r as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? r
        if aside.isFinding { return { [weak self] in if let self { if self.root.shown { self.aside.focusFinding() } else { self.focusScreen() } } } }
        // A button that was clicked is not where the person was; one that was pressed with a key is.
        guard let v, !(v is TermView), !v.isDescendant(of: start) || !(v is NSTextField), NSApp.currentEvent?.type == .keyDown else { return { [weak self] in self?.focusScreen() } }
        return { [weak self, weak v] in if let self { if let v, v.window === self, !v.isHiddenOrHasHiddenAncestor { self.makeFirstResponder(v) } else { self.focusScreen() } } }
    }
    /// The keyboard goes to the page again, unless the person is in the middle of a form.
    private func focusAgain() { if aside?.isForm == true, aside.form!.hasKeyboard { return }; focusScreen() }

    private func edit(server old: TermServer?, new: Bool = false) {
        var kept: String?
        fill({ [weak self] look in
            TermServerForm(look, old, new: new || old == nil, others: self?.store.servers ?? []) { [weak self] s in
                guard let self else { return nil }
                if let wrong = self.saving({ try self.store.put(s) }) { return wrong }
                let kind = TermSession.Kind.saved(s)
                if let l = Self.launch(kind) { for t in self.sessions where t.kind.id == kind.id { t.become(kind, l) } }
                self.refresh()
                kept = kind.id
                return nil
            }
        }) { [weak self] in if let kept { self?.start.reveal(place: kept) } }
    }
    private func edit(command old: TermCommand?, new: Bool = false, naming: Bool = false) {
        // What is selected in the terminal is most likely the one to keep.
        let picked = old == nil ? current.flatMap { s in s.selection.map(s.text) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" : ""
        let first = old ?? TermCommand(text: TermCommand.isLine(picked) && picked.count <= 500 ? picked : "")
        fill({ [weak self] look in
            let s = self?.store
            return TermCommandForm(look, first, new: new || old == nil, groups: s?.folders ?? [], all: s?.commands ?? [], closed: (s?.servers.map(\.address) ?? []) + Self.hosts(), naming: naming) { [weak self] c in
                self.flatMap { me in me.saving { try me.store.put(c) } }
            }
        }) { [weak self] in
            guard let self else { return }
            for d in [self.aside.deck, self.start.deck] where !d.isHiddenOrHasHiddenAncestor { d.reveal(command: first.id) }
        }
    }
    private func edit(group old: TermGroup, new: Bool = false, keep: ((TermGroup) -> String?)? = nil) {
        var kept: String?
        fill({ [weak self] look in
            TermGroupForm(look, old, new: new, all: [.local] + (self?.places ?? []), others: self?.store.groups ?? []) { [weak self] g in
                guard let self else { return nil }
                if let keep { return keep(g) }
                if let wrong = self.saving({ try self.store.put(g) }) { return wrong }
                // A tab opened from it goes by its name, unless it was given another.
                for t in self.tabs where t.saved == g.id && t.name == old.name { t.name = g.name }
                self.refresh()
                kept = g.id
                return nil
            }
        }) { [weak self] in if let kept { self?.start.reveal(group: kept) } }
    }
    private func join(_ k: TermSession.Kind, _ g: TermGroup) {
        guard attachedSheet == nil else { return }
        var g = g
        guard g.places.contains(k.id) || g.turn(k.id) else { return full() }
        if let wrong = saving({ try store.put(g) }) { tell(wrong) } else { start.reveal(group: g.id) }
    }
    private func remove(server s: TermServer) {
        let groups = store.groups.filter { $0.places.contains("saved:" + s.id) }.map { "“\($0.name)”" }, kept = L("The server itself and the key file are not touched.", "Server và file key vẫn còn nguyên.")
        let more = groups.isEmpty ? kept : kept + " " + L("The group \(groups.joined(separator: ", ")) will open without it.", "Nhóm \(groups.joined(separator: ", ")) sẽ mở thiếu server này.")
        removing(s.name, more) { try self.store.remove(server: s.id) }
    }
    /// A new one is made by naming it in the form of a command.
    private func rename(folder old: String) {
        guard attachedSheet == nil else { return }
        present(TermFolderSheet(look, old, groups: store.folders) { [weak self] name in
            guard let self else { return nil }
            var folds = TermFolds.saved()
            folds.rename("commands/" + old, to: "commands/" + name)
            let wrong = self.saving { try self.store.rename(folder: old, to: name); folds.save() }
            if wrong == nil { for d in [self.start.deck, self.aside.deck] { d.reveal(folder: name) } }
            return wrong
        })
    }
    private func remove(folder name: String) {
        let n = store.commands.count { $0.group == name }
        let what = n == 0 ? L("There is nothing in it.", "Nhóm này đang trống.") : L("Only the group goes; its commands stay, in no group.", "Chỉ xoá nhóm. \(n) lệnh trong nhóm vẫn còn, nằm ngoài nhóm.")
        removing(L("the group “\(name)”", "nhóm “\(name)”"), what) { try self.store.remove(folder: name); var f = TermFolds.saved(); f.forget("commands/" + name); f.save() }
    }
    private func remove(command c: TermCommand) { removing(c.title, c.text) { try self.store.remove(command: c.id) } }
    private func remove(group g: TermGroup) { removing(L("the group “\(g.name)”", "nhóm “\(g.name)”"), L("Only the group goes; its servers stay.", "Chỉ xoá nhóm, các server trong nhóm vẫn còn.")) { try self.store.remove(group: g.id) } }
    private func removing(_ name: String, _ more: String, _ body: @escaping () throws -> Void) {
        guard attachedSheet == nil else { return }
        let a = NSAlert()
        let short = name.count > 60 ? name.prefix(60) + "…" : name
        a.messageText = L("Remove \(short) from the list?", "Xoá \(short) khỏi danh sách?")
        a.informativeText = String(more.prefix(300))
        a.addButton(withTitle: L("Remove", "Xoá")).hasDestructiveAction = true
        a.addButton(withTitle: L("Keep", "Giữ lại")).keyEquivalent = "\u{1b}"
        a.beginSheetModal(for: self) { [weak self] r in
            guard let self else { return }
            if r == .alertFirstButtonReturn, let wrong = self.saving(body) { self.tell(wrong) }
            self.focusAgain()
        }
    }
    /// Types the command at the prompt of the tab in front, and presses Return only when it was saved so.
    /// Typed at the prompt; `runs`: and run there, only ever by its Run button.
    func use(_ c: TermCommand, runs: Bool = false) {
        guard attachedSheet == nil else { return }
        guard let list = space?.typists, current != nil else { return tell(L("Open a screen first.", "Hãy mở một màn trước.")) }
        if let wall = Self.wall(list) { return tell(wall) }
        guard let words = runs ? c.run : c.typed else { return }
        type(words, into: list)
        root.over = false
        focusScreen()
    }
    private func showKeys() { if attachedSheet == nil { present(TermKeysSheet(look)) } }
    func tell(_ words: String) {
        let a = NSAlert()
        a.messageText = words
        a.beginSheetModal(for: self) { [weak self] _ in self?.focusAgain() }
    }
}

/// Where the parts go: tabs along the top, the list on the left, the page, and the panel at its right. Plain frames, so a drag of the
/// window's edge does no more work than it has to.
final class TermRoot: NSView {
    private let side: NSView, aside: TermPanel, strip: TermStrip, stage: TermStage, pages: [NSView], find: NSView, status: NSView
    private let edge: TermEdge
    static let sideWidth: CGFloat = 188, top: CGFloat = 40, rim: CGFloat = 8, endHeight: CGFloat = 44
    var sideHidden = false { didSet { strip.sideHidden = sideHidden; needsLayout = true } }
    /// Screens are in front.
    var screens: Bool { get { stand.screens } set { 
        guard newValue != stand.screens else { return }
        // A form that is being filled in stays beside whatever is in front.
        let stays = shown && aside.isForm
        if !stays { over = false }
        stand.screens = newValue
        if stays, docks, !stand.open { stand.visit = true; held = true }
        needsLayout = true
    } }
    /// The panel is open only because a form was open on it when another kind of page came to the front.
    private(set) var held = false
    /// The screen in front is on a server.
    var onServer: Bool { get { stand.onServer } set { if newValue != stand.onServer { stand.onServer = newValue; needsLayout = true } } }
    /// Open beside the page.
    private var stand = TermAsideStand(chosen: TermAside.isOpen)
    /// Open over the page, for the moment.
    var over = false {
        didSet {
            guard over != oldValue else { return }
            needsLayout = true
            let away = aside.frame.width + 40
            guard over else { if !docks { up = false; strip.aside = false; TermMotion.leave(aside, by: away) }; return }
            layoutSubtreeIfNeeded()
            TermMotion.glide(aside, from: aside.frame.offsetBy(dx: aside.frame.width + 40, dy: 0), scales: false)
        }
    }
    /// It was there when things were last laid out.
    private var up = false
    /// The width the person chose, for every window; while the edge is dragged, the one under the pointer.
    private var chosen = TermAsideWidth.saved()
    private var width: TermAsideWidth { TermAsideWidth(chosen: chosen, room: bounds.width - (sideHidden ? Self.rim : Self.sideWidth) - Self.rim * 2) }
    private var docks: Bool { width.docks }
    var shown: Bool { docks ? stand.open : over }
    /// The button: opens or shuts it, in the way there is room for. `visit`: only for now, and not remembered.
    func flip(visit: Bool = false) {
        guard docks else { over.toggle(); return }
        var next = stand
        let tell = next.flip(visit: visit)
        if tell { TermAside.isOpen = next.chosen }
        move(next)
    }
    /// The visit is over. Where the panel is open anyway it stays, at its own page.
    func leave() {
        held = false
        guard docks else { over = false; return }
        var next = stand; next.visit = false
        if next.open { stand = next; aside.start() } else { move(next) }
    }
    private func move(_ next: TermAsideStand) {
        let was = aside.frame
        slide { stand = next }
        let far = aside.frame.width + 40
        if next.open { return TermMotion.glide(aside, from: aside.frame.offsetBy(dx: far, dy: 0), scales: false) }
        aside.isHidden = false; aside.frame = was; strip.aside = false
        TermMotion.leave(aside, by: far)
    }

    // MARK: How wide the panel is

    private static let changed = Notification.Name("TermAsideWidth")
    private var start: CGFloat = 0, pause: DispatchWorkItem?
    /// The edge went `dx` to the left since it was taken hold of. The text stands still until the hand rests; only then are the
    /// programs told of a new size.
    private func drag(_ dx: CGFloat) {
        let next = width.dragged(from: start, by: dx)
        pause?.cancel()
        let rest = DispatchWorkItem { [weak self] in self?.hold(false) }
        pause = rest
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: rest)
        guard next != aside.frame.width else { return }
        hold(true)
        chosen = next
        needsLayout = true; layoutSubtreeIfNeeded()
    }
    private func hold(_ on: Bool) { for p in stage.panes { p.term.holds = on } }
    /// Chosen: remembered, and the other windows follow.
    private func settle(_ w: CGFloat) {
        pause?.cancel(); pause = nil
        TermAsideWidth.save(w)
        NotificationCenter.default.post(name: Self.changed, object: nil)
        layoutSubtreeIfNeeded()
        hold(false)
    }
    private func watchWidth() {
        edge.onTake = { [weak self] in if let self { self.start = self.aside.frame.width } }
        edge.onMove = { [weak self] in self?.drag($0) }
        edge.onDrop = { [weak self] in if let self { self.settle(self.chosen) } }
        edge.onStep = { [weak self] n in
            guard let self else { return }
            // From what is seen: in a narrow window that is less than what was chosen, and pressing for more must not lose the rest.
            let now = self.aside.frame.width, next = self.width.dragged(from: now, by: CGFloat(n) * TermAsideWidth.step)
            if next != now { self.settle(next) }
        }
        edge.onUsual = { [weak self] in self?.settle(TermAsideWidth.usual) }
        NotificationCenter.default.addObserver(self, selector: #selector(widthChanged), name: Self.changed, object: nil)
    }
    @objc private func widthChanged() { chosen = TermAsideWidth.saved(); needsLayout = true }

    /// On the page, and not on the panel over it.
    func isPage(_ p: NSPoint) -> Bool { stage.frame.contains(p) && !aside.frame.contains(p) }

    /// `pages`: what can be there in place of the screens. `old`: the one it takes the place of, open or shut as that was.
    init(side: TermSide, aside: TermPanel, strip: TermStrip, stage: TermStage, pages: [NSView], find: TermFindBar, status: TermStatus, as old: TermRoot? = nil) {
        self.side = side; self.aside = aside; self.strip = strip; self.stage = stage; self.pages = pages; self.find = find; self.status = status
        edge = TermEdge(aside.look)
        super.init(frame: NSRect(x: 0, y: 0, width: 1040, height: 640))
        ([stage] + pages + [find, aside, edge, side, strip, status] as [NSView]).forEach(addSubview)
        find.isHidden = true; aside.isHidden = true; edge.isHidden = true
        watchWidth()
        guard let old else { return }
        frame = old.frame; sideHidden = old.sideHidden
        stand = old.stand; over = old.over; up = old.up; held = old.held
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    /// A column comes or goes: what is beside it moves over.
    func slide(_ change: () -> Void) {
        let all = [side, stage] + pages, was = all.map { $0.isHidden ? nil : TermMotion.seen($0) }
        change()
        needsLayout = true; layoutSubtreeIfNeeded()
        for (v, f) in zip(all, was) where !v.isHidden {
            let from = f ?? (v === side ? v.frame.offsetBy(dx: -Self.sideWidth, dy: 0) : v.frame)
            v.wantsLayer = true
            TermMotion.glide(v, from: from, scales: false)
        }
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height - TermStatus.height, shown = shown
        if shown != up { up = shown; if shown { aside.start() } }
        status.frame = NSRect(x: 0, y: h, width: w, height: TermStatus.height)
        side.isHidden = sideHidden
        side.frame = NSRect(x: 0, y: Self.top, width: Self.sideWidth, height: max(0, h - Self.top))
        strip.frame = NSRect(x: 0, y: 0, width: w, height: Self.top)
        // The page never touches the window's own edge.
        let x = sideHidden ? Self.rim : Self.sideWidth, all = NSRect(x: x, y: Self.top, width: max(0, w - Self.rim - x), height: max(0, h - Self.top))
        var t = all
        let wide = width
        if shown, docks { t.size.width -= wide.width + Self.rim }
        if stage.frame != t { stage.frame = t }
        for v in pages where v.frame != t { v.frame = t }
        let d = wide.width, p = NSRect(x: all.maxX - d, y: all.minY, width: d, height: all.height)
        if shown || aside.layer?.animation(forKey: "leave") == nil {
            if shown { aside.layer?.removeAnimation(forKey: "leave") }
            aside.isHidden = !shown; aside.floats = !docks; strip.aside = shown
            if aside.frame != p { aside.frame = p }
        }
        edge.isHidden = !shown; edge.width = d; edge.limit = wide.limit
        // Over the gap and a little of the panel, where nothing is to be pressed.
        let e = NSRect(x: p.minX - Self.rim, y: p.minY, width: TermEdge.width, height: p.height)
        if edge.frame != e { edge.frame = e }
        let f = min(360, t.width - 24)
        find.frame = NSRect(x: t.maxX - f - 10, y: Self.top + 10, width: f, height: 40)
    }
}
