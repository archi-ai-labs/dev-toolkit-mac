import AppKit

// The parts of the terminal's window: the list on the left, the tabs, the line at the end of a tab, find.
// Colours and letters are the panel's (FormLook), buttons are the form's (FormButton).

extension FormLook {
    /// A little off the ground: the column on the left, a tab under the pointer.
    func shade(_ part: CGFloat) -> NSColor { Self.mix(ink, into: ground, part) }
    func icon(_ name: String, _ size: CGFloat, _ colour: NSColor, _ weight: NSFont.Weight = .medium) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [colour])))
    }
}

/// One line of the list: the whole of it is the button. Reached with Tab, pressed with Space or Return.
final class TermRowButton: NSButton {
    private let look: FormLook, icon: String?, run: (NSEvent.ModifierFlags) -> Void
    var on = false { didSet { if on != oldValue { needsDisplay = true } } }
    private var hovering = false { didSet { needsDisplay = true; showMore() } }
    /// What else can be done with it: under a button while the pointer or the keyboard is on the line, and with a right click.
    var choices: [TermChoiceItem] = [] { didSet { addMore() } }
    /// Taken hold of and moved.
    var onDrag: ((NSEvent) -> Void)?
    /// A second line, smaller.
    var under = ""
    /// How many are in it: a line that opens a group.
    var count: Int?
    /// A page to go to; `on` is the one that shows.
    var isPage = false
    /// What the button at the end is for.
    var moreHelp = L("Edit or remove", "Sửa hoặc xoá")
    private var more: FormButton?

    init(_ title: String, icon: String?, _ look: FormLook, run: @escaping (NSEvent.ModifierFlags) -> Void) {
        self.look = look; self.icon = icon; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityLabel(title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run(NSApp.currentEvent?.modifierFlags ?? []) }

    override func mouseDown(with e: NSEvent) {
        guard let onDrag, let window else { return super.mouseDown(with: e) }
        isHighlighted = true
        let drag = window.isDrag(e)
        isHighlighted = false
        if drag { onDrag(e) } else { wantsLayer = true; TermMotion.tap(self); pressed() }
    }

    private func addMore() {
        guard more == nil, !choices.isEmpty else { return }
        let b = FormButton("", .link, look, icon: "ellipsis") { [weak self] in self?.openMore() }
        b.toolTip = moreHelp
        b.setAccessibilityLabel(L("More for \(title)", "Thêm lựa chọn cho \(title)"))
        b.isHidden = true
        addSubview(b); more = b
        setAccessibilityCustomActions(choices.map { c in NSAccessibilityCustomAction(name: c.title) { c.run(); return true } })
    }
    private func openMore() {
        guard let b = more, !choices.isEmpty else { return }
        listing = true; showMore()
        TermMenu.open(choices, under: b, look) { [weak self] in self?.listing = false; self?.showMore() }
    }
    private var listing = false
    override func rightMouseDown(with event: NSEvent) { if choices.isEmpty { super.rightMouseDown(with: event) } else { openMore() } }
    private func showMore() {
        let here = window?.firstResponder
        more?.isHidden = !(hovering || listing || here === self || (more != nil && here === more))
        needsDisplay = true
    }
    /// After the keyboard has moved on.
    private func showMoreSoon() { DispatchQueue.main.async { [weak self] in self?.showMore() } }
    override func layout() { super.layout(); more?.frame = NSRect(x: bounds.width - 30, y: (bounds.height - 24) / 2, width: 26, height: 24) }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; showMoreSoon(); scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; showMoreSoon(); return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if isPage, on { look.shade(0.14).setFill(); box.fill() }
        if isHighlighted || hovering { look.ink.withAlphaComponent(isHighlighted ? 0.14 : 0.07).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        if let icon, let i = look.icon(icon, 12.5, look.quiet) {
            i.draw(in: NSRect(x: 10 + (18 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let busy = more?.isHidden == false
        if on, !busy, !isPage {   // a tab is open: a dot, and the letters a little stronger
            look.ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.width - 17, y: bounds.midY - 3, width: 6, height: 6)).fill()
        }
        if let count, !busy {
            let n = NSAttributedString(string: "\(count)", attributes: [.font: look.font(12), .foregroundColor: look.quiet]), s = n.size()
            n.draw(at: NSPoint(x: bounds.width - 12 - s.width, y: ((bounds.height - s.height) / 2).rounded()))
        }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let t = NSAttributedString(string: title, attributes: [.font: look.font(13, on || (count != nil && !isPage) ? .semibold : .regular), .foregroundColor: look.ink, .paragraphStyle: style])
        let h = t.size().height, wide = bounds.width - 36 - (busy ? 32 : 22)
        guard !under.isEmpty else { return t.draw(in: NSRect(x: 36, y: ((bounds.height - h) / 2).rounded(), width: wide, height: h)) }
        t.draw(in: NSRect(x: 36, y: 5, width: wide, height: h))
        let u = NSAttributedString(string: under, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: look.quiet, .paragraphStyle: style])
        u.draw(in: NSRect(x: 36, y: 6 + h, width: wide, height: u.size().height))
    }
}

/// A title with its icon and a plus, over a list of its own.
final class TermSection: NSView {
    private let look: FormLook, icon = NSImageView(), head: NSTextField, add: FormButton
    let scroll = NSScrollView(), list = TermList(), empty = NSTextField(wrappingLabelWithString: "")
    var rows: [TermRowButton] = [] { didSet { oldValue.forEach { $0.removeFromSuperview() }; rows.forEach(list.addSubview); empty.isHidden = !rows.isEmpty; needsLayout = true } }
    /// Between the title and the list.
    var tool: NSView? { didSet { if let tool { addSubview(tool) } } }
    static func height(_ r: TermRowButton) -> CGFloat { r.under.isEmpty ? 30 : 44 }

    init(_ title: String, icon name: String, add help: String, _ look: FormLook, onAdd: @escaping () -> Void) {
        self.look = look
        head = NSTextField(labelWithString: title)
        add = FormButton("", .link, look, icon: "plus", run: onAdd)
        super.init(frame: .zero)
        head.font = look.font(13.5, .semibold); head.textColor = look.ink
        icon.image = look.icon(name, 12.5, look.ink)
        icon.setAccessibilityElement(false)
        add.toolTip = help; add.setAccessibilityLabel(help)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        empty.font = look.font(12); empty.textColor = look.quiet; empty.isSelectable = false
        for v in [icon, head, add, scroll, empty] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    private var listTop: CGFloat { tool.map { $0.isHidden ? 28 : 70 } ?? 28 }

    override func layout() {
        super.layout()
        let w = bounds.width, s = icon.image?.size ?? .zero, y = listTop
        icon.frame = NSRect(x: 18 + (18 - s.width) / 2, y: 3 + (18 - s.height) / 2, width: s.width, height: s.height)
        head.frame = NSRect(x: 42, y: 3, width: w - 84, height: 18)
        add.frame = NSRect(x: w - 38, y: 0, width: 26, height: 24)
        tool?.frame = NSRect(x: 14, y: 28, width: w - 28, height: 34)
        empty.frame = NSRect(x: 18, y: y + 2, width: w - 34, height: 50)
        scroll.frame = NSRect(x: 0, y: y, width: w, height: max(0, bounds.height - y))
var down: CGFloat = 0
        for r in rows { let h = Self.height(r); r.frame = NSRect(x: 8, y: down, width: w - 16, height: h); down += h }
        list.frame = NSRect(x: 0, y: 0, width: w, height: down)
    }
}

/// The left column. In the Station it goes from page to page; beside screens it has the ones of this tab, then the servers.
final class TermSide: NSView, NSTextFieldDelegate {
    var onLocal: () -> Void = {}, onServer: (TermSession.Kind, Bool) -> Void = { _, _ in }
    var onFiles: ((TermSession.Kind) -> Void)?, onDrag: (TermSession.Kind, NSEvent) -> Void = { _, _ in }
    var onEditServer: (TermServer?) -> Void = { _ in }, onRemoveServer: (TermServer) -> Void = { _ in }
    var onShelf: (TermShelf) -> Void = { _ in }, onScreen: (Int) -> Void = { _ in }, onDragScreen: (Int, NSEvent) -> Void = { _, _ in }, onSplit: (NSView) -> Void = { _ in }
    private let look: FormLook
    private var places: [TermSession.Kind] = [], shown: [TermSession.Kind] = [], opened = Set<String>()
    private let local: TermRowButton, rule = NSView()
    private let filter = NSTextField(), filterBox: FormBox
    private var servers: TermSection!, screens: TermSection!, pages: [(TermShelf, TermRowButton)] = []
    private var names: [String] = []
    private static let filterFrom = 9
    /// The page of the Station that shows; nil beside screens.
    private var shelf: TermShelf?

    init(_ look: FormLook) {
        self.look = look
        filterBox = FormBox(filter, look)
        weak var me: TermSide?
        local = TermRowButton(L("This Mac", "Máy này"), icon: "laptopcomputer", look) { _ in me?.onLocal() }
        super.init(frame: .zero)
        me = self
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        local.onDrag = { me?.onDrag(.local, $0) }
        local.toolTip = L("Another terminal on this Mac", "Mở thêm terminal trên máy này")
        rule.wantsLayer = true; rule.layer?.backgroundColor = look.shade(0.12).cgColor
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink
        filter.placeholderAttributedString = NSAttributedString(string: L("e.g. web", "VD: web"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(L("Find a server", "Tìm server"))
        filter.delegate = self
        servers = TermSection(L("Servers", "Server"), icon: "server.rack", add: L("Add a server", "Thêm server"), look) { me?.onEditServer(nil) }
        servers.tool = filterBox
        screens = TermSection(L("In this tab", "Đang xem chung"), icon: "square.grid.2x2", add: L("Another screen in this tab", "Thêm một màn vào tab này"), look) { if let me { me.onSplit(me.screens) } }
        pages = TermShelf.allCases.map { p in
            let b = TermRowButton(p.name, icon: p.icon, look) { _ in me?.onShelf(p) }
            b.isPage = true
            return (p, b)
        }
        for v in [local, rule, screens, servers] as [NSView] + pages.map(\.1) { addSubview(v) }
        fill()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    /// `shelf`: in the Station, at that page.
    func show(shelf: TermShelf?, counts: [TermShelf: Int], screens list: [(name: String, ended: Bool)], front: Int) {
        self.shelf = shelf
        for (p, b) in pages {
            b.isHidden = shelf == nil; b.on = p == shelf; b.count = counts[p]; b.needsDisplay = true
            b.setAccessibilitySelected(p == shelf); b.setAccessibilityLabel("\(p.name), \(counts[p] ?? 0)")
        }
        for v in [local, rule, servers] as [NSView] { v.isHidden = shelf != nil }
        screens.isHidden = shelf != nil || list.count < 2
        let now = list.map { $0.ended ? L("\($0.name) (ended)", "\($0.name) (đã dừng)") : $0.name }
        if now != names {
            names = now
            screens.rows = now.enumerated().map { i, n in
                let b = TermRowButton(n, icon: nil, look) { [weak self] _ in self?.onScreen(i) }
                b.isPage = true; b.toolTip = n
                b.onDrag = { [weak self] e in self?.onDragScreen(i, e) }
                return b
            }
        }
        for (i, r) in screens.rows.enumerated() { r.on = i == front; r.setAccessibilitySelected(i == front) }
        needsLayout = true
    }
    func show(_ list: [TermSession.Kind]) { if list != places { places = list; fill() } }
    func mark(open: Set<String>) {
        opened = open
        for (k, r) in zip(shown, servers.rows) { r.on = open.contains(k.id); r.setAccessibilityValue(r.on ? L("tab open", "đang mở tab") : nil) }
    }
    func controlTextDidChange(_ n: Notification) { fill() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)), let first = shown.first { onServer(first, false); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { filter.stringValue = ""; fill(); return true }
        return false
    }

    private func fill() {
        filterBox.isHidden = places.count < Self.filterFrom
        if filterBox.isHidden { filter.stringValue = "" }
        let words = filter.stringValue.trimmingCharacters(in: .whitespaces)
        shown = places.filter { TermRecipe.found(words, in: $0.server ?? "") }
        servers.rows = shown.map { k in
            let b = TermRowButton(k.server ?? "", icon: nil, look) { [weak self] m in self?.onServer(k, m.contains(.option)) }
            let another = TermChoiceItem(title: L("Open another tab", "Mở thêm tab"), icon: "plus.square.on.square", run: { [weak self] in self?.onServer(k, true) })
            let files = onFiles.map { f in [TermChoiceItem(title: L("Files", "Xem file"), icon: "folder", run: { f(k) })] } ?? []
            b.onDrag = { [weak self] e in self?.onDrag(k, e) }
            if case .saved(let s) = k {
                b.toolTip = [s.name, s.place, s.note].filter { !$0.isEmpty }.joined(separator: "\n")
                b.choices = [another] + files + [TermChoiceItem(title: L("Edit…", "Sửa…"), icon: "pencil", run: { [weak self] in self?.onEditServer(s) }),
                             TermChoiceItem(title: L("Remove…", "Xoá…"), icon: "trash", run: { [weak self] in self?.onRemoveServer(s) })]
            } else {
                b.toolTip = (k.server ?? "") + "\n~/.ssh/config\n" + L("Option-click: another tab", "Giữ Option và bấm: mở thêm tab")
                b.choices = [another] + files
            }
            return b
        }
        servers.empty.stringValue = places.isEmpty ? L("Press + to add one. Those in ~/.ssh/config show here too.", "Bấm + để thêm. Server trong ~/.ssh/config cũng hiện ở đây.")
            : L("No server by that name.", "Không có server nào tên như vậy.")
        mark(open: opened)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        for (i, p) in pages.enumerated() { p.1.frame = NSRect(x: 8, y: TermRoot.top + 4 + CGFloat(i) * 34, width: w - 16, height: 32) }
        var y = TermRoot.top + 4
        if !screens.isHidden {   // at most half the column; the rest of a long list scrolls
            let h = min(28 + CGFloat(screens.rows.count) * 30, max(118, (bounds.height - y) * 0.5))
            screens.frame = NSRect(x: 0, y: y + 2, width: w, height: h); y += h + 12
            rule.frame = NSRect(x: 18, y: y, width: w - 36, height: 1); y += 9
            local.frame = NSRect(x: 8, y: y, width: w - 16, height: 32); y += 38
        } else {
            local.frame = NSRect(x: 8, y: y, width: w - 16, height: 32); y += 42
            rule.frame = NSRect(x: 18, y: y, width: w - 36, height: 1); y += 10
        }
        servers.frame = NSRect(x: 0, y: y, width: w, height: max(0, bounds.height - y - 8))
    }
}

/// The saved commands, in a column of their own on the right: by group, one or more of them open. Below them, shut until asked for, the library.
final class TermCommands: NSView, NSTextFieldDelegate {
    var onCommand: (TermCommand) -> Void = { _ in }, onEdit: (TermCommand?) -> Void = { _ in }, onRemove: (TermCommand) -> Void = { _ in }, onKeep: (TermRecipe) -> Void = { _ in }
    private let look: FormLook, filter = NSTextField(), box: FormBox
    private var saved: [TermCommand] = [], section: TermSection!, shut: Set<String>, open: Set<String>
    private static let key = "terminalGroupsShut", openKey = "terminalLibraryOpen", library = "*"

    init(_ look: FormLook) {
        self.look = look
        box = FormBox(filter, look)
        shut = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
        open = Set(UserDefaults.standard.stringArray(forKey: Self.openKey) ?? [Self.library])
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink
        filter.placeholderAttributedString = NSAttributedString(string: L("e.g. docker", "VD: docker"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(L("Find a command", "Tìm lệnh"))
        filter.delegate = self
        section = TermSection(L("Commands", "Lệnh hay dùng"), icon: "star", add: L("Save a command", "Lưu một lệnh"), look) { [weak self] in self?.onEdit(nil) }
        section.tool = box
        addSubview(section)
        fill()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func show(_ kept: [TermCommand]) { if kept != saved { saved = kept; fill() } }
    func controlTextDidChange(_ n: Notification) { fill() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        guard s == #selector(NSResponder.cancelOperation(_:)) else { return false }
        filter.stringValue = ""; fill()
        return true
    }

    private func fill() {
        let words = filter.stringValue.trimmingCharacters(in: .whitespaces)
        func fits(_ s: String) -> Bool { TermRecipe.found(words, in: s) }
        let list = saved.filter { words.isEmpty || fits($0.name) || fits($0.text) || fits($0.group) }
        var rows: [TermRowButton] = list.filter { $0.group.isEmpty }.map(row)
        let groups = Set(list.map(\.group)).subtracting([""]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        for g in groups {
            let inside = list.filter { $0.group == g }, open = !words.isEmpty || !shut.contains(g)
            rows.append(head(g, open ? "chevron.down" : "chevron.right", inside.count, open) { [weak self] in self?.flip(g) })
            if open { rows += inside.map(row) }
        }
        let library = TermRecipe.groups(words), all = words.isEmpty ? open.contains(Self.library) : true
        if !library.isEmpty {
            rows.append(head(TermShelf.library.name, all ? "books.vertical.fill" : "books.vertical", library.reduce(0) { $0 + $1.list.count }, all) { [weak self] in self?.flipLibrary(Self.library) })
            if all {
                for g in library {
                    let on = !words.isEmpty || open.contains(g.name)
                    rows.append(head(g.name, on ? "chevron.down" : "chevron.right", g.list.count, on) { [weak self] in self?.flipLibrary(g.name) })
                    if on { rows += g.list.map(row) }
                }
            }
        }
        section.empty.stringValue = L("No command like that.", "Không có lệnh nào như vậy.")
        section.rows = rows
    }
    private func head(_ name: String, _ icon: String, _ n: Int, _ open: Bool, _ run: @escaping () -> Void) -> TermRowButton {
        let h = TermRowButton(name, icon: icon, look) { _ in run() }
        h.count = n
        h.setAccessibilityLabel(L("\(name), \(n) commands", "\(name), \(n) lệnh")); h.setAccessibilityExpanded(open)
        return h
    }
    private func row(_ r: TermRecipe) -> TermRowButton {
        let b = TermRowButton(r.name, icon: r.changes ? "exclamationmark.triangle" : nil, look) { [weak self] _ in self?.onCommand(r.command) }
        b.under = r.shown
        b.moreHelp = L("Save to my commands", "Lưu vào lệnh của tôi")
        b.toolTip = r.shown + "\n" + (r.changes ? L("Changes something on that machine", "Lệnh này có thay đổi trên máy đó") + "\n" : "")
            + (r.isOpen ? L("Click: types it, you add the name and press Return", "Bấm: gõ sẵn, bạn gõ thêm tên rồi nhấn Return") : L("Click: types it, you press Return", "Bấm: gõ sẵn, bạn nhấn Return"))
        if r.changes { b.setAccessibilityLabel(r.name + ", " + L("changes something", "có thay đổi máy")) }
        b.choices = [TermChoiceItem(title: L("Save to my commands…", "Lưu vào lệnh của tôi…"), icon: "star", run: { [weak self] in self?.onKeep(r) })]
        return b
    }
    private func row(_ c: TermCommand) -> TermRowButton {
        let b = TermRowButton(c.title, icon: nil, look) { [weak self] _ in self?.onCommand(c) }
        if !c.name.isEmpty { b.under = c.text }
        b.toolTip = c.text + "\n" + (c.runs ? L("Click: runs in this tab", "Bấm: chạy ngay trong tab này") : L("Click: types it, you press Return", "Bấm: gõ sẵn, bạn nhấn Return"))
        b.choices = [TermChoiceItem(title: L("Edit…", "Sửa…"), icon: "pencil", run: { [weak self] in self?.onEdit(c) }),
                     TermChoiceItem(title: L("Remove…", "Xoá…"), icon: "trash", run: { [weak self] in self?.onRemove(c) })]
        return b
    }
    /// The lines slide to where they go; the ones that come fade in.
    private func flip(_ g: String) {
        if shut.remove(g) == nil { shut.insert(g) }
        UserDefaults.standard.set(shut.sorted(), forKey: Self.key)
        redraw()
    }
    private func flipLibrary(_ g: String) {
        if open.remove(g) == nil { open.insert(g) }
        UserDefaults.standard.set(open.sorted(), forKey: Self.openKey)
        redraw()
    }
    private func redraw() {
        let was = Dictionary(section.rows.map { ($0.title + $0.under, $0.frame) }, uniquingKeysWith: { a, _ in a })
        fill()
        section.layoutSubtreeIfNeeded()
        for r in section.rows { r.wantsLayer = true; TermMotion.glide(r, from: was[r.title + r.under], scales: false) }
    }
    override func layout() { super.layout(); section.frame = NSRect(x: 0, y: 12, width: bounds.width, height: max(0, bounds.height - 20)) }
}
final class TermList: NSView { override var isFlipped: Bool { true } }

/// The tabs. They share the width there is; the names shorten before anything is cut off.
final class TermStrip: NSView {
    struct Tab { var id: ObjectIdentifier, name: String, icon: String, ended = false }
    var onPick: (Int) -> Void = { _ in }, onClose: (Int) -> Void = { _ in }, onDrag: (Int, NSEvent) -> Void = { _, _ in }, onMenu: (Int, NSView) -> Void = { _, _ in }
    var onNew: () -> Void = {}, onSide: () -> Void = {}, onLog: () -> Void = {}, onFind: () -> Void = {}, onSettings: () -> Void = {}, onCommands: () -> Void = {}
    var onSplit: (NSView) -> Void = { _ in }, onTogether: () -> Void = {}
    var sideHidden = false { didSet { needsLayout = true } }
    /// The window has the whole display, and its three buttons are away.
    var full = false { didSet { needsLayout = true } }
    private let look: FormLook
    private var tabs: [(id: ObjectIdentifier, view: TermTab)] = []
    private var side: FormButton!, new: FormButton!, split: FormButton!, log: FormButton!, find: FormButton!, gear: FormButton!, stars: FormButton!, together: TermChoice!

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        side = tool("", "sidebar.left", L("Show or hide the list for this tab", "Hiện hoặc ẩn danh sách ở tab này"), "⌘\\") { [weak self] in self?.onSide() }
        new = tool("", "plus", L("New tab: servers, keys, commands", "Tab mới: server, key, lệnh"), "⌘T") { [weak self] in self?.onNew() }
        split = tool("", "rectangle.split.2x1", L("Another screen beside this one", "Thêm một màn bên cạnh"), "⌘D") { [weak self] in guard let self else { return }; self.onSplit(self.split) }
        log = tool("", "text.alignleft", L("View log", "Xem log"), "⇧⌘L") { [weak self] in self?.onLog() }
        find = tool("", "magnifyingglass", L("Find", "Tìm"), "⌘F") { [weak self] in self?.onFind() }
        gear = tool("", "gearshape", L("Settings", "Cài đặt"), "⌘,") { [weak self] in self?.onSettings() }
        stars = tool("", "sidebar.right", L("Show or hide the saved commands", "Hiện hoặc ẩn lệnh hay dùng"), "⇧⌘\\") { [weak self] in self?.onCommands() }
        together = TermChoice(L("Type in all", "Gõ mọi màn"), icon: nil, look, radio: false) { [weak self] in self?.onTogether() }
        together.toolTip = L("What you type goes to every screen of this tab", "Gõ một màn, mọi màn trong tab này cùng nhận") + "  ⇧⌘I"
        for v in [side, new, split, log, find, gear, stars, together] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityLabel(L("Tabs", "Các tab"))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    private func tool(_ title: String, _ icon: String, _ help: String, _ keys: String, _ run: @escaping () -> Void) -> FormButton {
        weak var me: NSView?
        let b = FormButton(title, .link, look, icon: icon) { if let me { TermMotion.tap(me) }; run() }
        me = b
        b.wantsLayer = true
        b.toolTip = help + "  " + keys
        b.setAccessibilityLabel(help)
        return b
    }

    /// `screens`: a tab with a terminal is in front. `all`: typing in all is on; nil where there is only one.
    func show(_ list: [Tab], at: Int, screens: Bool, all: Bool?, commands: Bool = true, side showsSide: Bool = true) {
        let was = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, TermMotion.seen($0.view)) }), first = tabs.isEmpty
        for t in tabs where !list.contains(where: { $0.id == t.id }) { t.view.removeFromSuperview() }
        let old = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, $0.view) })
        let same = tabs.map(\.id) == list.map(\.id)
        tabs = list.map { l in
            if let v = old[l.id] { return (l.id, v) }
            let v = TermTab(look)
            func i() -> Int? { tabs.firstIndex { $0.id == l.id } }
            v.onPick = { [weak self] in if let k = i() { self?.onPick(k) } }
            v.onClose = { [weak self] in if let k = i() { self?.onClose(k) } }
            v.onDrag = { [weak self] e in if let k = i() { self?.onDrag(k, e) } }
            v.onMenu = { [weak self, weak v] in if let k = i(), let v { self?.onMenu(k, v) } }
            addSubview(v)
            return (l.id, v)
        }
        for (k, t) in tabs.enumerated() { t.view.show(list[k].name, icon: list[k].icon, ended: list[k].ended, on: k == at) }
        for b in [split, log, find] as [FormButton] { b.isHidden = !screens }
        stars.isHidden = !commands; side.isHidden = !showsSide
        together.isHidden = all == nil; together.on = all == true
        needsLayout = true
        guard !same, !first else { return }
        layoutSubtreeIfNeeded()
        for t in tabs { TermMotion.glide(t.view, from: was[t.id], scales: false) }
    }

    // MARK: Dropping. Points are in this view.

    /// The tab under the pointer, when it is well inside it.
    func tab(at p: NSPoint) -> Int? { tabs.firstIndex { $0.view.frame.insetBy(dx: $0.view.frame.width * 0.22, dy: -4).contains(p) } }
    /// The place between two tabs that is nearest.
    func gap(at p: NSPoint) -> Int? { bounds.contains(p) ? tabs.filter { $0.view.frame.midX < p.x }.count : nil }
    /// Lights the tab something would go into, or the line between two.
    func light(tab: Int?, gap: Int?) {
        for (k, t) in tabs.enumerated() { t.view.lit = k == tab }
        guard let gap else { mark.isHidden = true; return }
        if mark.superview == nil { mark.wantsLayer = true; mark.layer?.backgroundColor = look.accent.cgColor; mark.layer?.cornerRadius = 1.5; addSubview(mark) }
        let x = tabs.isEmpty ? new.frame.minX : gap < tabs.count ? tabs[gap].view.frame.minX - 3 : (tabs.last?.view.frame.maxX ?? 0) + 1
        mark.isHidden = false; mark.frame = NSRect(x: x, y: 5, width: 3, height: 26)
    }
    private let mark = NSView()

    override func layout() {
        super.layout()
        var x: CGFloat = sideHidden && !full ? 80 : 8   // room for the window's three buttons
        if !side.isHidden { side.frame = NSRect(x: x, y: 5, width: 30, height: 26); x += 36 }
        var right = bounds.width - 6
        for b in [stars, gear, find, log, split] as [FormButton] where !b.isHidden { right -= 32; b.frame = NSRect(x: right, y: 5, width: 30, height: 26) }
        if !together.isHidden { let w = together.intrinsicContentSize.width; right -= w + 8; together.frame = NSRect(x: right, y: 4, width: w, height: 28) }
        let room = right - 12 - 34 - x
        let w = tabs.isEmpty ? 0 : min(190, max(30, (room / CGFloat(tabs.count)).rounded(.down)))
        for (i, t) in tabs.enumerated() { t.view.frame = NSRect(x: x + CGFloat(i) * w, y: 4, width: max(0, w - 3), height: 28) }
        new.frame = NSRect(x: x + CGFloat(tabs.count) * w + 2, y: 5, width: 30, height: 26)
    }
}

final class TermTab: NSButton {
    var onPick: () -> Void = {}, onClose: () -> Void = {}, onDrag: (NSEvent) -> Void = { _ in }, onMenu: () -> Void = {}
    /// Something dragged would go into this tab.
    var lit = false { didSet { if lit != oldValue { needsDisplay = true } } }
    private let look: FormLook
    private var icon = "", on = false
    private var hovering = false { didSet { needsDisplay = true; showClose() } }
    private var x: FormButton!

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        x = FormButton("", .link, look, icon: "xmark") { [weak self] in self?.onClose() }
        x.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        x.toolTip = L("Close tab", "Đóng tab")
        addSubview(x)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { onPick() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with e: NSEvent) { if window?.isDrag(e) == true { onDrag(e) } else { TermMotion.tap(self); onPick() } }
    override func rightMouseDown(with event: NSEvent) { onMenu() }
    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { onClose() } }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else if e.keyCode == 125 { onMenu() } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    func show(_ name: String, icon: String, ended: Bool, on: Bool) {
        title = name; self.icon = ended ? "stop.circle" : icon; self.on = on
        toolTip = name
        x.setAccessibilityLabel(L("Close \(name)", "Đóng \(name)"))
        setAccessibilityLabel(name + (ended ? ", " + L("ended", "đã dừng") : ""))
        setAccessibilityValue(on ? 1 : 0)
        showClose(); needsDisplay = true
    }
    private func showClose() { x.isHidden = !(hovering || (on && bounds.width > 100)) || bounds.width < 64 }
    override func layout() { super.layout(); x.frame = NSRect(x: bounds.width - 26, y: 2, width: 24, height: 24); showClose() }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        // The one in front is of the page's own colour.
        if on { (look.page ?? look.ground).setFill(); box.fill(); look.shade(look.dark ? 0.2 : 0.16).setStroke(); box.lineWidth = 1; box.stroke() } else if hovering { look.ink.withAlphaComponent(0.06).setFill(); box.fill() }
        if lit { look.accent.withAlphaComponent(0.2).setFill(); box.fill() }
        if lit || window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        let colour = on ? look.ink : look.quiet
        if let i = look.icon(icon, 11, colour) {
            i.draw(in: NSRect(x: 9 + (16 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let room = bounds.width - 30 - (x.isHidden ? 8 : 28)
        guard room > 12 else { return }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingMiddle
        let t = NSAttributedString(string: title, attributes: [.font: look.font(12.5, on ? .semibold : .regular), .foregroundColor: colour, .paragraphStyle: style])
        let h = t.size().height
        t.draw(in: NSRect(x: 30, y: ((bounds.height - h) / 2).rounded(), width: room, height: h))
    }
}
private extension NSAccessibility.Subrole { static let tabButtonSubrole = NSAccessibility.Subrole(rawValue: "AXTabButton") }

/// Shown when a tab's program is gone: what happened, and what to do about it.
final class TermEndBar: NSView {
    var onAgain: () -> Void = {}, onClose: () -> Void = {}
    private let look: FormLook, words = NSTextField(labelWithString: ""), icon = NSImageView()
    private var again: FormButton!, shut: FormButton!

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.shade(0.06).cgColor
        words.font = look.font(13); words.textColor = look.ink; words.lineBreakMode = .byTruncatingTail
        again = FormButton(L("Start again", "Chạy lại"), .primary, look) { [weak self] in self?.onAgain() }
        shut = FormButton(L("Close", "Đóng"), .plain, look) { [weak self] in self?.onClose() }
        for v in [icon, words, again, shut] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func say(_ kind: TermSession.Kind, _ code: Int32) {
        var server = false
        if let h = kind.server {
            server = true
            words.stringValue = code == 0 ? L("Signed out of \(h)", "Đã thoát khỏi \(h)") : L("The connection to \(h) ended", "Mất kết nối tới \(h)")
        } else { words.stringValue = L("The shell ended, code \(code)", "Shell đã dừng, mã \(code)") }
        words.toolTip = words.stringValue
        icon.image = look.icon(code == 0 ? "checkmark.circle" : "exclamationmark.triangle", 13, code == 0 ? look.quiet : look.warn)
        again.title = server ? L("Connect again", "Kết nối lại") : L("Start again", "Chạy lại")
        again.setAccessibilityLabel(again.title)
        again.invalidateIntrinsicContentSize()
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let h = bounds.height, a = again.intrinsicContentSize, s = shut.intrinsicContentSize
        guard h > 0 else { return }
        again.frame = NSRect(x: bounds.width - a.width - 10, y: (h - 32) / 2, width: a.width, height: 32)
        shut.frame = NSRect(x: again.frame.minX - s.width - 8, y: (h - 32) / 2, width: s.width, height: 32)
        icon.frame = NSRect(x: 12, y: (h - 18) / 2, width: 18, height: 18)
        shut.isHidden = again.frame.minX - s.width < 90   // a narrow screen: starting again comes first, closing is in its bar
        words.frame = NSRect(x: 38, y: (h - 18) / 2, width: max(0, (shut.isHidden ? again : shut).frame.minX - 50), height: 18)
        words.isHidden = words.frame.width < min(100, words.intrinsicContentSize.width)   // the sign says it, and the screen above it
        icon.toolTip = words.stringValue
    }
}

/// The arrow back to the newest line.
final class TermRound: NSButton {
    private let look: FormLook, run: () -> Void
    init(_ look: FormLook, _ help: String, run: @escaping () -> Void) {
        self.look = look; self.run = run
        super.init(frame: .zero)
        isBordered = false; title = ""; toolTip = help; focusRingType = .none
        setAccessibilityLabel(help)
        target = self; action = #selector(pressed)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override var mouseDownCanMoveWindow: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        let c = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        look.shade(isHighlighted ? 0.24 : 0.12).setFill(); c.fill()
        look.edge.setStroke(); c.lineWidth = 1; c.stroke()
        if let i = look.icon("arrow.down", 13, look.ink, .semibold) { i.draw(in: NSRect(x: (bounds.width - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
    }
}

/// The line at the bottom: the log of the tab in front on the left, what the terminal costs on the right.
final class TermStatus: NSView {
    struct Now: Equatable {
        var lines = 0, most = 0, bytes = 0, mostBytes = 0, speed = 0
        var cpu = 0.0, programs = 0, logs = 0, tabs = 0
        /// So many screens get what is typed; 0 or 1: only the one in front.
        var typing = 0
        /// No screen in front: only what everything costs.
        var plain = false
    }
    static let height: CGFloat = 26
    private let look: FormLook
    private let kept: Item, log: Item, speed: Item, cpu: Item, ram: Item, all: Item

    init(_ look: FormLook) {
        self.look = look
        func item(_ icon: String, _ widest: String) -> Item { Item(icon, widest: widest, look) }
        kept = item("text.alignleft", L("200,000 / 200,000 lines", "200.000 / 200.000 dòng"))
        log = item("tray.full", L("Log 256 / 256 MB", "Log 256 / 256 MB"))
        speed = item("arrow.down.to.line", L("000,000 lines/s", "000.000 dòng/s"))
        cpu = item("cpu", "CPU 000%"); ram = item("memorychip", "RAM 0,00 GB")
        all = Item("keyboard", widest: L("Typing in 16 screens", "Đang gõ vào 16 màn"), look, colour: look.accent)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        for v in [all, kept, log, speed, cpu, ram] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(L("Terminal status", "Tình trạng terminal"))
        kept.toolTip = L("Lines kept in this tab, and the most it keeps", "Số dòng đang giữ trong tab này, và mức tối đa")
        log.toolTip = L("Memory for the log of this tab, and the most it takes", "RAM cho log của tab này, và mức tối đa")
        speed.toolTip = L("New lines in this tab", "Số dòng mới trong tab này")
        cpu.toolTip = L("All tabs: reading, drawing and the programs in them. 100% is one core.", "Mọi tab: đọc log, vẽ chữ và các chương trình trong tab. 100% là một nhân.")
        say(Now())
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    private static func number(_ x: Double, _ digits: Int = 0) -> String {
        let f = digits == 0 ? whole : tenth
        f.groupingSeparator = L(",", "."); f.decimalSeparator = L(".", ",")
        return f.string(from: x as NSNumber) ?? ""
    }
    private static let whole = make(0), tenth = make(1)
    private static func make(_ d: Int) -> NumberFormatter { let f = NumberFormatter(); f.numberStyle = .decimal; f.usesGroupingSeparator = true; f.minimumFractionDigits = d; f.maximumFractionDigits = d; return f }
    /// "3,2" under ten, "32" from there on.
    private static func short(_ x: Double) -> String { number(x, x < 9.95 ? 1 : 0) }
    static func size(_ bytes: Int) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb < 1000 ? short(mb) + " MB" : number(mb / 1024, 1) + " GB"
    }

    func say(_ n: Now) {
        let f = Self.number
        if plain != n.plain { plain = n.plain; needsLayout = true }
        if typing != (n.typing > 1) { typing = n.typing > 1; needsLayout = true }
        all.say(L("Typing in \(n.typing) screens", "Đang gõ vào \(n.typing) màn"))
        kept.say(f(Double(n.lines), 0) + " / " + f(Double(n.most), 0) + L(" lines", " dòng"))
        log.say("Log " + Self.short(Double(n.bytes) / 1_048_576) + " / " + Self.size(n.mostBytes))
        speed.say(f(Double(n.speed), 0) + L(" lines/s", " dòng/s"))
        cpu.say("CPU " + Self.short(n.cpu) + "%")
        ram.say("RAM " + Self.size(n.programs + n.logs))
        ram.toolTip = L("All \(n.tabs) screens: \(Self.size(n.logs)) of log, \(Self.size(n.programs)) for the programs in them",
                        "Cả \(n.tabs) màn: \(Self.size(n.logs)) log, \(Self.size(n.programs)) cho các chương trình trong tab")
    }

    private var typing = false, plain = false
    /// What does not fit goes, the least needed first; nothing is cut off.
    override func layout() {
        super.layout()
        let gap: CGFloat = 18, room = bounds.width - 24
        var shown = (typing ? [all] : []) + (plain ? [] : [kept, log, speed]) + [cpu, ram]
        for v in [log, speed, kept] where shown.reduce(-gap, { $0 + $1.widest + gap }) > room { shown.removeAll { $0 === v } }
        for v in [all, kept, log, speed, cpu, ram] { v.isHidden = !shown.contains { $0 === v } }
        var x: CGFloat = 12
        for v in [all, kept, log, speed] where !v.isHidden { v.frame = NSRect(x: x, y: 1, width: v.widest, height: bounds.height - 1); x += v.widest + gap }
        x = bounds.width - 12
        for v in [ram, cpu] { x -= v.widest; v.frame = NSRect(x: x, y: 1, width: v.widest, height: bounds.height - 1); x -= gap }
    }

    /// An icon and a number. Its place is kept for the longest it can be, so nothing beside it moves.
    final class Item: NSView {
        let widest: CGFloat
        private let icon = NSImageView(), words = NSTextField(labelWithString: "")
        init(_ name: String, widest text: String, _ look: FormLook, colour: NSColor? = nil) {
            words.font = look.mono ? look.font(11.5) : .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
            words.textColor = colour ?? look.quiet
            icon.image = look.icon(name, 10.5, colour ?? look.quiet)
            icon.setAccessibilityElement(false)
            widest = (NSAttributedString(string: text, attributes: [.font: words.font!]).size().width + 26).rounded(.up)
            super.init(frame: .zero)
            addSubview(icon); addSubview(words)
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        func say(_ s: String) { if words.stringValue != s { words.stringValue = s } }
        override func layout() {
            super.layout()
            let s = icon.image?.size ?? .zero, h = words.intrinsicContentSize.height
            icon.frame = NSRect(x: (16 - s.width) / 2, y: (bounds.height - s.height) / 2, width: s.width, height: s.height)
            words.frame = NSRect(x: 18, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 18, height: h)
        }
    }
}

final class TermFindBar: NSView {
    let field = NSTextField()
    var onStep: (Int) -> Void = { _ in }, onClose: () -> Void = {}
    private let look: FormLook, words = NSTextField(labelWithString: "")
    private var up: FormButton!, down: FormButton!, shut: FormButton!, icon = NSImageView()

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.shade(0.09).cgColor
        layer?.cornerRadius = min(look.small + 2, 10); layer?.borderWidth = 1; layer?.borderColor = look.edge.cgColor
        icon.image = look.icon("magnifyingglass", 12, look.quiet)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = look.font(13); field.textColor = look.ink
        field.cell?.isScrollable = true; field.cell?.wraps = false; field.cell?.usesSingleLineMode = true
        field.placeholderAttributedString = NSAttributedString(string: L("e.g. timeout", "VD: timeout"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        field.setAccessibilityLabel(L("Find in this tab", "Tìm trong tab này"))
        words.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); words.textColor = look.quiet; words.alignment = .right
        up = button("chevron.up", L("Previous", "Kết quả trước"), "⇧⌘G") { [weak self] in self?.onStep(-1) }
        down = button("chevron.down", L("Next", "Kết quả sau"), "⌘G") { [weak self] in self?.onStep(1) }
        shut = button("xmark", L("Close find", "Đóng tìm"), "esc") { [weak self] in self?.onClose() }
        for v in [icon, field, words, up, down, shut] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    private func button(_ icon: String, _ help: String, _ keys: String, _ run: @escaping () -> Void) -> FormButton {
        let b = FormButton("", .link, look, icon: icon, run: run)
        b.toolTip = help + "  " + keys; b.setAccessibilityLabel(help)
        return b
    }
    /// Which one of how many. nil: nothing is being looked for.
    func count(_ n: (Int, Int)?) {
        words.stringValue = n.map { $0.1 == 0 ? L("None", "Không có") : "\($0.0)/\($0.1)" } ?? ""
        words.setAccessibilityLabel(words.stringValue)
    }
    override func layout() {
        super.layout()
        let h = bounds.height, y = (h - 26) / 2
        shut.frame = NSRect(x: bounds.width - 34, y: y, width: 28, height: 26)
        down.frame = NSRect(x: shut.frame.minX - 28, y: y, width: 28, height: 26)
        up.frame = NSRect(x: down.frame.minX - 28, y: y, width: 28, height: 26)
        words.frame = NSRect(x: up.frame.minX - 74, y: (h - 16) / 2, width: 68, height: 16)
        icon.frame = NSRect(x: 10, y: (h - 16) / 2, width: 16, height: 16)
        field.frame = NSRect(x: 32, y: (h - 18) / 2, width: max(40, words.frame.minX - 38), height: 18)
    }
}
