import AppKit

// The terminal's window: this Mac and the servers on the left, tabs on top, one terminal. It opens from the Dev page and has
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
    static var hosts: () -> [String] = { SSHHosts.list() }
    static var folder: () -> URL = { SupportFolder.url }

    /// Shows the window, with a tab on this Mac when it is new.
    static func open() {
        let w = open_ ?? TermWindow()
        if open_ == nil {
            open_ = w
            NSApp.setActivationPolicy(.regular)
            w.newTab(.local)
        }
        NSApp.activate(ignoringOtherApps: true)
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(w.term)
    }
    /// Another theme or language: the same tabs, drawn anew.
    static func restyle() { open_?.build() }
    /// The app is quitting: every program is told to end.
    static func hangUp() { open_?.tabs.forEach { $0.pty?.hangUpNow() } }

    private let store = TermStore(folder: TermWindow.folder())
    private var places: [TermSession.Kind] { store.servers.map { .saved($0) } + Self.hosts().map { .server($0) } }
    private(set) var tabs: [TermSession] = []
    private(set) var at = 0
    var current: TermSession? { tabs.indices.contains(at) ? tabs[at] : nil }

    private(set) var look: FormLook
    private(set) var term: TermView!
    private var root: TermRoot!, side: TermSide!, commands: TermCommands!, strip: TermStrip!, end: TermEndBar!, down: TermRound!, findBar: TermFindBar!, status: TermStatus!
    private var meter = TermMeter(), pulse: Timer?, counted: (tab: ObjectIdentifier, lines: Int, at: UInt64)?
    private var themeWatch: NSKeyValueObservation?

    private static let sizeKey = "terminalFontSize", sideKey = "terminalSideHidden", commandsKey = "terminalCommandsHidden"
    private var fontSize: CGFloat {
        get { let v = UserDefaults.standard.double(forKey: Self.sizeKey); return TermView.sizes.contains(v) ? v : 12.5 }
        set { UserDefaults.standard.set(min(max(newValue, TermView.sizes.lowerBound), TermView.sizes.upperBound), forKey: Self.sizeKey) }
    }

    private static func makeLook() -> FormLook {
        FormLook(.of(theme: theme()), dark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }

    init() {
        look = Self.makeLook()
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        title = L("Terminal", "Terminal")
        minSize = NSSize(width: 560, height: 320)
        tabbingMode = .disallowed
        delegate = self
        build()
        center()
        setFrameAutosaveName("DevBuddyTerminal")
        themeWatch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.build() } }
    }

    // MARK: Parts

    private func build() {
        look = Self.makeLook()
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        backgroundColor = look.ground
        term?.show(nil)
        let words = findBar?.isHidden == false ? findBar.field.stringValue : nil
        term = TermView(colours: TermColours(ground: look.ground, ink: look.ink, quiet: look.quiet, accent: look.accent, dark: look.dark), fontSize: fontSize)
        side = TermSide(look); commands = TermCommands(look)
        side.show(places); commands.show(store.commands)
        side.onLocal = { [weak self] in self?.newTab(.local) }
        side.onServer = { [weak self] server, another in self?.connect(server, another: another) }
        side.onEditServer = { [weak self] in self?.edit(server: $0) }
        side.onRemoveServer = { [weak self] in self?.remove(server: $0) }
        commands.onCommand = { [weak self] in self?.use($0) }
        commands.onEdit = { [weak self] in self?.edit(command: $0) }
        commands.onRemove = { [weak self] in self?.remove(command: $0) }
        strip = TermStrip(look)
        strip.onPick = { [weak self] in self?.pick($0) }
        strip.onClose = { [weak self] in self?.closeTab($0) }
        strip.onNew = { [weak self] in self?.newTab(.local) }
        strip.onSide = { [weak self] in self?.toggleSide() }
        strip.onLog = { [weak self] in self?.showLog() }
        strip.onFind = { [weak self] in self?.showFind() }
        strip.onSettings = { [weak self] in self?.showKeep() }
        strip.onCommands = { [weak self] in self?.toggleCommands() }
        end = TermEndBar(look)
        end.onAgain = { [weak self] in guard let self, let s = self.current else { return }; if !s.start() { NSSound.beep() }; self.refresh(); self.makeFirstResponder(self.term) }
        end.onClose = { [weak self] in guard let self else { return }; self.closeTab(self.at) }
        down = TermRound(look, L("Go to the newest line", "Xuống dòng mới nhất")) { [weak self] in self?.term.scrollToEnd() }
        findBar = TermFindBar(look)
        findBar.field.delegate = self
        findBar.onStep = { [weak self] in self?.step($0) }
        findBar.onClose = { [weak self] in self?.hideFind() }
        term.onScrolled = { [weak self] back in self?.down.isHidden = !back }
        status = TermStatus(look)
        root = TermRoot(side: side, commands: commands, strip: strip, term: term, end: end, down: down, find: findBar, status: status)
        root.sideHidden = UserDefaults.standard.bool(forKey: Self.sideKey)
        root.commandsHidden = UserDefaults.standard.bool(forKey: Self.commandsKey)
        contentView = root
        refresh()
        term.show(current)
        if let words { showFind(); findBar.field.stringValue = words; search() }
        makeFirstResponder(term)
        measure()
    }

    /// Tabs, the line at the end and the marks in the list, as they are now.
    private func refresh() {
        let names = tabs.map(Self.name)
        strip.show(zip(tabs, names).map { ($1, $0.kind != .local, $0.ended != nil) }, at: at)
        title = names.indices.contains(at) ? names[at] : L("Terminal", "Terminal")
        side.mark(open: Set(tabs.filter { $0.ended == nil }.map(\.kind.id)))
        if let s = current, let code = s.ended { end.say(s.kind, code) }
        root.ended = current?.ended != nil
        down.isHidden = current?.anchor == nil
    }
    private static func name(_ s: TermSession) -> String {
        if let name = s.kind.server { return name }
        let t = s.with { $0.title }
        return t.isEmpty ? L("This Mac", "Máy này") : t
    }

    // MARK: What it costs

    /// Once a second, and only while the window can be seen.
    func windowDidChangeOcclusionState(_ n: Notification) { beat() }
    private func beat() {
        guard occlusionState.contains(.visible), !tabs.isEmpty else { pulse?.invalidate(); pulse = nil; return }
        guard pulse == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.measure(again: true) } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        pulse = t
        measure(again: true)
    }
    /// `again`: a new reading; without it only what belongs to the tab in front is said anew.
    private var said = TermStatus.Now()
    private func measure(again: Bool = false) {
        if again {
            meter.sample(tabs.compactMap { $0.pty?.device })
            said.cpu = meter.cpu; said.programs = Int(meter.programs)
            said.logs = tabs.reduce(0) { $0 + $1.with { $0.history.footprint } }
        }
        said.tabs = tabs.count
        guard let s = current else { return }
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

    // MARK: Tabs

    private static func launch(_ kind: TermSession.Kind) -> TermLaunch? {
        switch kind {
        case .local: .shell()
        case .server(let h): .server(h, ssh: ssh)
        case .saved(let s): .server(s, ssh: ssh)
        }
    }

    func newTab(_ kind: TermSession.Kind) {
        guard let launch = Self.launch(kind) else { return NSSound.beep() }
        let g = term.gridSize
        let s = TermSession(kind, launch, cols: max(g.cols, 20), rows: max(g.rows, 5), keep: .saved())
        s.onChange = { [weak self, weak s] in
            guard let self, let s, let i = self.tabs.firstIndex(where: { $0 === s }) else { return }
            // A shell that was left with `exit` has nothing more to say.
            if s.ended == 0, s.kind == .local { return self.remove(i) }
            self.refresh()
        }
        tabs.append(s)
        guard s.start() else {
            tabs.removeLast()
            let a = NSAlert()
            a.messageText = L("The shell could not be started", "Không mở được shell")
            a.informativeText = L("Check your login shell: \(launch.path)", "Kiểm tra lại shell đăng nhập: \(launch.path)")
            a.runModal()
            return
        }
        pick(tabs.count - 1)
    }
    /// Goes to the tab of this server, or opens one.
    func connect(_ server: TermSession.Kind, another: Bool) {
        if !another, let i = tabs.firstIndex(where: { $0.kind.id == server.id }) {
            if tabs[i].ended != nil { tabs[i].start() }
            pick(i)
        } else { newTab(server) }
    }
    func pick(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        at = i
        hideFind()
        term.show(tabs[i])
        refresh()
        measure(); beat()
        makeFirstResponder(term)
    }
    func closeTab(_ i: Int) {
        guard tabs.indices.contains(i), agreed([tabs[i]]) else { return }
        remove(i)
    }
    private func remove(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        let shown = i == at
        if shown { term.show(nil) }
        tabs.remove(at: i).close()
        if tabs.isEmpty { return close() }
        if i < at || at >= tabs.count { at = max(0, at - 1) }
        if shown { pick(at) } else { refresh() }
    }
    /// Asks before a program that is still running is ended.
    private func agreed(_ list: [TermSession]) -> Bool {
        let busy = list.compactMap(\.busyWith)
        guard !busy.isEmpty else { return true }
        let a = NSAlert()
        a.alertStyle = .warning
        let names = Array(Set(busy)).sorted().prefix(4).joined(separator: ", ")
        a.messageText = busy.count == 1 ? L("End \(names)?", "Dừng \(names)?") : L("End \(busy.count) running programs?", "Dừng \(busy.count) chương trình đang chạy?")
        a.informativeText = busy.count == 1 ? L("It is still running in this tab and would be stopped.", "Chương trình vẫn đang chạy trong tab, đóng thì nó dừng theo.")
            : L("Still running: \(names).", "Đang chạy: \(names).")
        a.addButton(withTitle: L("Close and end", "Đóng và dừng"))
        a.addButton(withTitle: L("Keep open", "Để nguyên")).keyEquivalent = "\u{1b}"
        return a.runModal() == .alertFirstButtonReturn
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { agreed(tabs) }
    func windowWillClose(_ notification: Notification) {
        term.show(nil)
        tabs.forEach { $0.close() }
        tabs = []
        themeWatch = nil
        pulse?.invalidate(); pulse = nil
        Self.open_ = nil
        NSApp.setActivationPolicy(.accessory)
    }
    func windowDidBecomeKey(_ notification: Notification) { side.show(places); commands.show(store.commands); refresh() }

    private func toggleSide() {
        root.sideHidden.toggle()
        UserDefaults.standard.set(root.sideHidden, forKey: Self.sideKey)
    }
    private func toggleCommands() {
        if !root.commandsHidden, !root.commandsFit {   // wanted, but the window is too narrow: make room for it
            var f = frame; f.size.width = root.widthForCommands
            if let area = screen?.visibleFrame { f.origin.x = max(area.minX, min(f.minX, area.maxX - f.width)) }
            return setFrame(f, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        root.commandsHidden.toggle()
        UserDefaults.standard.set(root.commandsHidden, forKey: Self.commandsKey)
    }

    // MARK: Keys

    override func performKeyEquivalent(with e: NSEvent) -> Bool { shortcut(e) || super.performKeyEquivalent(with: e) }

    private func shortcut(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown, attachedSheet == nil else { return false }
        let m = e.modifierFlags.intersection([.command, .shift, .control, .option]), key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if e.keyCode == 48, m == .control || m == [.control, .shift] {
            if !tabs.isEmpty { pick((at + (m == .control ? 1 : tabs.count - 1)) % tabs.count) }
            return true
        }
        if m == [.command, .shift] {
            switch key {
            case "g": step(-1)
            case "[", "{": if !tabs.isEmpty { pick((at + tabs.count - 1) % tabs.count) }
            case "]", "}": if !tabs.isEmpty { pick((at + 1) % tabs.count) }
            case "l": showLog()
            case "\\", "|": toggleCommands()
            case "+", "=": zoom(1)
            default: return false
            }
            return true
        }
        guard m == .command else { return false }
        switch key {
        case "t": newTab(.local)
        case "w": closeTab(at)
        case "q": performClose(nil)   // the window, not Dev Buddy: it stays in the menu bar
        case "f": showFind()
        case "g": step(1)
        case ",": showKeep()
        case "k": current?.with { $0.clearAll() }; current?.anchor = nil; current?.selection = nil; current?.send([12]); term.scrollToEnd()
        case "=", "+": zoom(1)
        case "-": zoom(-1)
        case "0": fontSize = 12.5; term.fontSize = fontSize
        case "\\": toggleSide()
        case "m": miniaturize(nil)
        case "1"..."9": let n = Int(key)! - 1; pick(n == 8 ? tabs.count - 1 : n)
        default: return false
        }
        return true
    }
    private func zoom(_ by: CGFloat) { fontSize += by; term.fontSize = fontSize }

    // MARK: Find

    private var hits: [TermSelection] = [], hit = -1, search_ = 0

    private func showFind() {
        findBar.isHidden = false
        root.needsLayout = true
        makeFirstResponder(findBar.field)
    }
    private func hideFind() {
        guard !findBar.isHidden else { return }
        findBar.isHidden = true
        findBar.field.stringValue = ""
        hits = []; hit = -1; search_ += 1
        term.marked = TermFind(""); term.current = nil
        makeFirstResponder(term)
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
        term.marked = TermFind(words)
        guard let s = current, !words.isEmpty else { hits = []; hit = -1; term.current = nil; findBar.count(nil); return }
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
        guard hits.indices.contains(hit) else { term.current = nil; return }
        term.current = hits[hit]
        term.reveal(row: hits[hit].from.row)
    }

    // MARK: Forms

    private func present(_ sheet: TermSheet) {
        beginSheet(sheet) { [weak self] _ in self?.makeFirstResponder(self?.term) }
        sheet.focusFirst()
    }
    /// Why nothing should be typed into this tab just now.
    private static func wall(_ s: TermSession?) -> String? {
        guard let s, s.ended == nil else { return L("This tab has ended. Start it again first.", "Tab này đã dừng. Hãy chạy lại tab trước.") }
        return s.busyWith.map { L("This tab is running \($0). Leave it first.", "Tab này đang chạy \($0). Thoát ra trước đã.") }
    }
    private func type(_ words: String, into s: TermSession?) {
        s?.anchor = nil
        s?.send(words)
        term.scrollToEnd()
    }
    private func showLog() {
        guard attachedSheet == nil, let s = current else { return }
        let sheet = TermLogSheet(look, place: Self.name(s))
        sheet.blocked = { [weak s] in Self.wall(s) }
        sheet.onRun = { [weak self, weak s] command in self?.type(command + "\r", into: s) }
        present(sheet)
    }
    private func showKeep() {
        guard attachedSheet == nil else { return }
        present(TermKeepSheet(look, .saved()) { [weak self] k in
            k.save()
            self?.tabs.forEach { $0.keep(k) }
            self?.term.wake()
            self?.measure()
        })
    }

    // MARK: Saved servers and commands

    /// Changes the file and shows it; answers with what went wrong.
    private func saving(_ body: () throws -> Void) -> String? {
        do { try body() } catch TermStore.Failure.unreadable {
            return L("Not saved: \(store.url.lastPathComponent) is damaged or from a newer version. It was left as it is.",
                     "Chưa lưu: file \(store.url.lastPathComponent) bị hỏng hoặc thuộc bản mới hơn. File vẫn được giữ nguyên.")
        } catch TermStore.Failure.full { return L("Not saved: the list is full.", "Chưa lưu: danh sách đã đầy.") }
        catch { return L("Not saved: the file could not be written.", "Chưa lưu: không ghi được file.") }
        side.show(places); commands.show(store.commands)
        refresh()
        return nil
    }
    private func edit(server old: TermServer?) {
        guard attachedSheet == nil else { return }
        present(TermServerSheet(look, old, others: store.servers) { [weak self] s in
            guard let self else { return nil }
            if let wrong = self.saving({ try self.store.put(s) }) { return wrong }
            let kind = TermSession.Kind.saved(s)
            if let l = Self.launch(kind) { for t in self.tabs where t.kind.id == kind.id { t.become(kind, l) } }
            self.refresh()
            return nil
        })
    }
    private func edit(command old: TermCommand?) {
        guard attachedSheet == nil else { return }
        // What is selected in the terminal is most likely the one to keep.
        let picked = old == nil ? current.flatMap { s in s.selection.map(s.text) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" : ""
        let start = old ?? TermCommand(text: TermCommand.isLine(picked) && picked.count <= 500 ? picked : "")
        present(TermCommandSheet(look, start, new: old == nil) { [weak self] c in self.flatMap { me in me.saving { try me.store.put(c) } } })
    }
    private func remove(server s: TermServer) {
        removing(s.name, L("The server itself and the key file are not touched.", "Server và file key vẫn còn nguyên.")) { try self.store.remove(server: s.id) }
    }
    private func remove(command c: TermCommand) { removing(c.title, c.text) { try self.store.remove(command: c.id) } }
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
            self.makeFirstResponder(self.term)
        }
    }
    /// Types the command at the prompt of the tab in front, and presses Return only when it was saved so.
    func use(_ c: TermCommand) {
        guard attachedSheet == nil else { return }
        if let wall = Self.wall(current) { return tell(wall) }
        type(c.text + (c.runs ? "\r" : ""), into: current)
        makeFirstResponder(term)
    }
    private func tell(_ words: String) {
        let a = NSAlert()
        a.messageText = words
        a.beginSheetModal(for: self) { [weak self] _ in self?.makeFirstResponder(self?.term) }
    }
}

/// Where the parts go. Plain frames, so a drag of the window's edge does no more work than it has to.
final class TermRoot: NSView {
    private let side: NSView, commands: NSView, strip: NSView, term: NSView, end: NSView, down: NSView, find: NSView, status: NSView
    static let sideWidth: CGFloat = 204, leastTerm: CGFloat = 380, top: CGFloat = 36, endHeight: CGFloat = 44
    var sideHidden = false { didSet { (strip as? TermStrip)?.sideHidden = sideHidden; needsLayout = true } }
    var commandsHidden = false { didSet { needsLayout = true } }
    /// The terminal comes first: in a narrow window the commands wait.
    var widthForCommands: CGFloat { (sideHidden ? 0 : Self.sideWidth) + Self.leastTerm + Self.sideWidth }
    var commandsFit: Bool { bounds.width >= widthForCommands }
    var ended = false { didSet { needsLayout = true } }

    init(side: TermSide, commands: TermCommands, strip: TermStrip, term: TermView, end: TermEndBar, down: TermRound, find: TermFindBar, status: TermStatus) {
        self.side = side; self.commands = commands; self.strip = strip; self.term = term; self.end = end; self.down = down; self.find = find; self.status = status
        super.init(frame: NSRect(x: 0, y: 0, width: 1040, height: 640))
        [term, commands, end, down, find, side, strip, status].forEach(addSubview)
        down.isHidden = true; find.isHidden = true
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height - TermStatus.height, left = sideHidden ? 0 : Self.sideWidth, foot = ended ? Self.endHeight : 0
        let showing = !commandsHidden && commandsFit, right = w - (showing ? Self.sideWidth : 0)
        commands.isHidden = !showing
        commands.frame = NSRect(x: w - Self.sideWidth, y: Self.top, width: Self.sideWidth, height: max(0, h - Self.top))
        status.frame = NSRect(x: 0, y: h, width: w, height: TermStatus.height)
        side.isHidden = sideHidden
        side.frame = NSRect(x: 0, y: 0, width: Self.sideWidth, height: h)
        strip.frame = NSRect(x: left, y: 0, width: w - left, height: Self.top)
        let t = NSRect(x: left, y: Self.top, width: right - left, height: max(0, h - Self.top - foot))
        if term.frame != t { term.frame = t }
        end.isHidden = !ended
        end.frame = NSRect(x: left, y: h - foot, width: right - left, height: foot)
        down.frame = NSRect(x: right - 52, y: t.maxY - 48, width: 32, height: 32)
        let f = min(360, t.width - 24)
        find.frame = NSRect(x: right - f - 18, y: Self.top + 8, width: f, height: 40)
    }
}
