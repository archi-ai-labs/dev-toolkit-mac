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

    private func addMore() {
        guard more == nil, !choices.isEmpty else { return }
        let b = FormButton("", .link, look, icon: "ellipsis") { [weak self] in self?.openMore() }
        b.toolTip = L("Edit or remove", "Sửa hoặc xoá")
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
        if isHighlighted || hovering { look.ink.withAlphaComponent(isHighlighted ? 0.14 : 0.07).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        if let icon, let i = look.icon(icon, 12.5, look.quiet) {
            i.draw(in: NSRect(x: 10 + (18 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let busy = more?.isHidden == false
        if on, !busy {   // a tab is open: a dot, and the letters a little stronger
            look.ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.width - 17, y: bounds.midY - 3, width: 6, height: 6)).fill()
        }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let t = NSAttributedString(string: title, attributes: [.font: look.font(13, on ? .semibold : .regular), .foregroundColor: look.ink, .paragraphStyle: style])
        let h = t.size().height
        t.draw(in: NSRect(x: 36, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 36 - (busy ? 32 : 22), height: h))
    }
}

/// A title with its icon and a plus, over a list of its own.
final class TermSection: NSView {
    private let look: FormLook, icon = NSImageView(), head: NSTextField, add: FormButton
    let scroll = NSScrollView(), list = TermList(), empty = NSTextField(wrappingLabelWithString: "")
    var rows: [TermRowButton] = [] { didSet { oldValue.forEach { $0.removeFromSuperview() }; rows.forEach(list.addSubview); empty.isHidden = !rows.isEmpty; needsLayout = true } }
    /// Between the title and the list.
    var tool: NSView? { didSet { if let tool { addSubview(tool) } } }
    private static let row: CGFloat = 30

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
        list.frame = NSRect(x: 0, y: 0, width: w, height: CGFloat(rows.count) * Self.row)
        for (i, r) in rows.enumerated() { r.frame = NSRect(x: 8, y: CGFloat(i) * Self.row, width: w - 16, height: Self.row) }
    }
}

/// This Mac and the servers: saved here, then those of ~/.ssh/config.
final class TermSide: NSView, NSTextFieldDelegate {
    var onLocal: () -> Void = {}, onServer: (TermSession.Kind, Bool) -> Void = { _, _ in }
    var onEditServer: (TermServer?) -> Void = { _ in }, onRemoveServer: (TermServer) -> Void = { _ in }
    private let look: FormLook
    private var places: [TermSession.Kind] = [], shown: [TermSession.Kind] = [], opened = Set<String>()
    private let local: TermRowButton, rule = NSView()
    private let filter = NSTextField(), filterBox: FormBox
    private var servers: TermSection!
    private static let filterFrom = 9

    init(_ look: FormLook) {
        self.look = look
        filterBox = FormBox(filter, look)
        weak var me: TermSide?
        local = TermRowButton(L("This Mac", "Máy này"), icon: "laptopcomputer", look) { _ in me?.onLocal() }
        super.init(frame: .zero)
        me = self
        wantsLayer = true
        layer?.backgroundColor = look.shade(look.dark ? 0.035 : 0.03).cgColor
        local.toolTip = L("New tab on this Mac", "Mở tab mới trên máy này")
        rule.wantsLayer = true; rule.layer?.backgroundColor = look.shade(0.12).cgColor
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink
        filter.placeholderAttributedString = NSAttributedString(string: L("e.g. web", "VD: web"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(L("Find a server", "Tìm server"))
        filter.delegate = self
        servers = TermSection(L("Servers", "Server"), icon: "server.rack", add: L("Add a server", "Thêm server"), look) { me?.onEditServer(nil) }
        servers.tool = filterBox
        for v in [local, rule, servers] as [NSView] { addSubview(v) }
        fill()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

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
        shown = places.filter { words.isEmpty || $0.server?.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        servers.rows = shown.map { k in
            let b = TermRowButton(k.server ?? "", icon: nil, look) { [weak self] m in self?.onServer(k, m.contains(.option)) }
            let another = TermChoiceItem(title: L("Open another tab", "Mở thêm tab"), icon: "plus.square.on.square", run: { [weak self] in self?.onServer(k, true) })
            if case .saved(let s) = k {
                b.toolTip = [s.name, s.place, s.note].filter { !$0.isEmpty }.joined(separator: "\n")
                b.choices = [another, TermChoiceItem(title: L("Edit…", "Sửa…"), icon: "pencil", run: { [weak self] in self?.onEditServer(s) }),
                             TermChoiceItem(title: L("Remove…", "Xoá…"), icon: "trash", run: { [weak self] in self?.onRemoveServer(s) })]
            } else {
                b.toolTip = (k.server ?? "") + "\n~/.ssh/config\n" + L("Option-click: another tab", "Giữ Option và bấm: mở thêm tab")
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
        local.frame = NSRect(x: 8, y: TermRoot.top + 4, width: w - 16, height: 32)
        rule.frame = NSRect(x: 18, y: local.frame.maxY + 10, width: w - 36, height: 1)
        let top = rule.frame.maxY + 9
        servers.frame = NSRect(x: 0, y: top, width: w, height: max(0, bounds.height - top - 8))
    }
}

/// The saved commands, in a column of their own on the right.
final class TermCommands: NSView {
    var onCommand: (TermCommand) -> Void = { _ in }, onEdit: (TermCommand?) -> Void = { _ in }, onRemove: (TermCommand) -> Void = { _ in }
    private let look: FormLook
    private var saved: [TermCommand] = [], section: TermSection!

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.shade(look.dark ? 0.035 : 0.03).cgColor
        section = TermSection(L("Commands", "Lệnh hay dùng"), icon: "star", add: L("Save a command", "Lưu một lệnh"), look) { [weak self] in self?.onEdit(nil) }
        section.empty.stringValue = L("Press + to save a command you use often.", "Bấm + để lưu lệnh hay dùng.")
        addSubview(section)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func show(_ kept: [TermCommand]) {
        guard kept != saved else { return }
        saved = kept
        section.rows = kept.map { c in
            let b = TermRowButton(c.title, icon: nil, look) { [weak self] _ in self?.onCommand(c) }
            b.toolTip = c.text + "\n" + (c.runs ? L("Click: runs in this tab", "Bấm: chạy ngay trong tab này") : L("Click: types it, you press Return", "Bấm: gõ sẵn, bạn nhấn Return"))
            b.choices = [TermChoiceItem(title: L("Edit…", "Sửa…"), icon: "pencil", run: { [weak self] in self?.onEdit(c) }),
                         TermChoiceItem(title: L("Remove…", "Xoá…"), icon: "trash", run: { [weak self] in self?.onRemove(c) })]
            return b
        }
    }
    override func layout() { super.layout(); section.frame = NSRect(x: 0, y: 12, width: bounds.width, height: max(0, bounds.height - 20)) }
}
final class TermList: NSView { override var isFlipped: Bool { true } }

/// The tabs. They share the width there is; the names shorten before anything is cut off.
final class TermStrip: NSView {
    var onPick: (Int) -> Void = { _ in }, onClose: (Int) -> Void = { _ in }
    var onNew: () -> Void = {}, onSide: () -> Void = {}, onLog: () -> Void = {}, onFind: () -> Void = {}, onSettings: () -> Void = {}, onCommands: () -> Void = {}
    var sideHidden = false { didSet { needsLayout = true } }
    private let look: FormLook
    private var tabs: [TermTab] = []
    private var side: FormButton!, new: FormButton!, log: FormButton!, find: FormButton!, gear: FormButton!, stars: FormButton!
    private let line = NSView()

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        side = tool("", "sidebar.left", L("Show or hide the servers", "Hiện hoặc ẩn danh sách server"), "⌘\\") { [weak self] in self?.onSide() }
        new = tool("", "plus", L("New tab on this Mac", "Mở tab mới trên máy này"), "⌘T") { [weak self] in self?.onNew() }
        log = tool(L("View log", "Xem log"), "text.alignleft", L("Follow a log in this tab", "Theo dõi log trong tab này"), "⇧⌘L") { [weak self] in self?.onLog() }
        find = tool("", "magnifyingglass", L("Find", "Tìm"), "⌘F") { [weak self] in self?.onFind() }
        gear = tool("", "gearshape", L("How much log to keep", "Giữ bao nhiêu log"), "⌘,") { [weak self] in self?.onSettings() }
        stars = tool("", "sidebar.right", L("Show or hide the saved commands", "Hiện hoặc ẩn lệnh hay dùng"), "⇧⌘\\") { [weak self] in self?.onCommands() }
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.1).cgColor
        for v in [line, side, new, log, find, gear, stars] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityLabel(L("Tabs", "Các tab"))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    private func tool(_ title: String, _ icon: String, _ help: String, _ keys: String, _ run: @escaping () -> Void) -> FormButton {
        let b = FormButton(title, .link, look, icon: icon, run: run)
        b.toolTip = help + "  " + keys
        b.setAccessibilityLabel(help)
        return b
    }

    func show(_ list: [(name: String, server: Bool, ended: Bool)], at: Int) {
        while tabs.count > list.count { tabs.removeLast().removeFromSuperview() }
        while tabs.count < list.count { let i = tabs.count; let t = TermTab(look, pick: { [weak self] in self?.onPick(i) }, close: { [weak self] in self?.onClose(i) }); tabs.append(t); addSubview(t) }
        for (i, t) in tabs.enumerated() { t.show(list[i].name, server: list[i].server, ended: list[i].ended, on: i == at) }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        line.frame = NSRect(x: 0, y: h - 1, width: bounds.width, height: 1)
        var x: CGFloat = sideHidden ? 80 : 8   // room for the window's three buttons
        side.frame = NSRect(x: x, y: 5, width: 30, height: 26); x += 36
        let logWidth = log.intrinsicContentSize.width
        stars.frame = NSRect(x: bounds.width - 40, y: 5, width: 30, height: 26)
        gear.frame = NSRect(x: stars.frame.minX - 34, y: 5, width: 30, height: 26)
        find.frame = NSRect(x: gear.frame.minX - 34, y: 5, width: 30, height: 26)
        log.frame = NSRect(x: find.frame.minX - logWidth - 4, y: 5, width: logWidth, height: 26)
        let room = log.frame.minX - 12 - 34 - x
        let w = tabs.isEmpty ? 0 : min(180, max(30, (room / CGFloat(tabs.count)).rounded(.down)))
        for (i, t) in tabs.enumerated() { t.frame = NSRect(x: x + CGFloat(i) * w, y: 4, width: max(0, w - 3), height: 28) }
        new.frame = NSRect(x: x + CGFloat(tabs.count) * w + 2, y: 5, width: 30, height: 26)
    }
}

final class TermTab: NSButton {
    private let look: FormLook, pick: () -> Void
    private var server = false, ended = false, on = false
    private var hovering = false { didSet { needsDisplay = true; showClose() } }
    private var x: FormButton!

    init(_ look: FormLook, pick: @escaping () -> Void, close: @escaping () -> Void) {
        self.look = look; self.pick = pick
        super.init(frame: .zero)
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        x = FormButton("", .link, look, icon: "xmark", run: close)
        x.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        x.toolTip = L("Close tab", "Đóng tab") + "  ⌘W"
        addSubview(x)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { pick() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    func show(_ name: String, server: Bool, ended: Bool, on: Bool) {
        title = name; self.server = server; self.ended = ended; self.on = on
        toolTip = name
        x.setAccessibilityLabel(L("Close \(name)", "Đóng \(name)"))
        setAccessibilityLabel(name + (ended ? ", " + L("ended", "đã dừng") : ""))
        setAccessibilityValue(on ? 1 : 0)
        showClose(); needsDisplay = true
    }
    private func showClose() { x.isHidden = !(hovering || on) || bounds.width < 64 }
    override func layout() { super.layout(); x.frame = NSRect(x: bounds.width - 26, y: 2, width: 24, height: 24); showClose() }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on { look.shade(look.dark ? 0.12 : 0.09).setFill(); box.fill() } else if hovering { look.ink.withAlphaComponent(0.06).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        let colour = on ? look.ink : look.quiet
        if let i = look.icon(ended ? "stop.circle" : server ? "server.rack" : "laptopcomputer", 11, colour) {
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
        shut = FormButton(L("Close tab", "Đóng tab"), .plain, look) { [weak self] in self?.onClose() }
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
        words.frame = NSRect(x: 38, y: (h - 18) / 2, width: max(0, shut.frame.minX - 50), height: 18)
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
    }
    static let height: CGFloat = 26
    private let look: FormLook, line = NSView()
    private let kept: Item, log: Item, speed: Item, cpu: Item, ram: Item

    init(_ look: FormLook) {
        self.look = look
        func item(_ icon: String, _ widest: String) -> Item { Item(icon, widest: widest, look) }
        kept = item("text.alignleft", L("200,000 / 200,000 lines", "200.000 / 200.000 dòng"))
        log = item("tray.full", L("Log 256 / 256 MB", "Log 256 / 256 MB"))
        speed = item("arrow.down.to.line", L("000,000 lines/s", "000.000 dòng/s"))
        cpu = item("cpu", "CPU 000%"); ram = item("memorychip", "RAM 0,00 GB")
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.shade(look.dark ? 0.06 : 0.05).cgColor
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.12).cgColor
        for v in [line, kept, log, speed, cpu, ram] as [NSView] { addSubview(v) }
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
        kept.say(f(Double(n.lines), 0) + " / " + f(Double(n.most), 0) + L(" lines", " dòng"))
        log.say("Log " + Self.short(Double(n.bytes) / 1_048_576) + " / " + Self.size(n.mostBytes))
        speed.say(f(Double(n.speed), 0) + L(" lines/s", " dòng/s"))
        cpu.say("CPU " + Self.short(n.cpu) + "%")
        ram.say("RAM " + Self.size(n.programs + n.logs))
        ram.toolTip = L("All \(n.tabs) tabs: \(Self.size(n.logs)) of log, \(Self.size(n.programs)) for the programs in them",
                        "Cả \(n.tabs) tab: \(Self.size(n.logs)) log, \(Self.size(n.programs)) cho các chương trình trong tab")
    }

    /// What does not fit goes, the least needed first; nothing is cut off.
    override func layout() {
        super.layout()
        line.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        let gap: CGFloat = 18, room = bounds.width - 24
        var shown = [kept, log, speed, cpu, ram]
        for v in [log, speed, kept] where shown.reduce(-gap, { $0 + $1.widest + gap }) > room { shown.removeAll { $0 === v } }
        for v in [kept, log, speed, cpu, ram] { v.isHidden = !shown.contains { $0 === v } }
        var x: CGFloat = 12
        for v in [kept, log, speed] where !v.isHidden { v.frame = NSRect(x: x, y: 1, width: v.widest, height: bounds.height - 1); x += v.widest + gap }
        x = bounds.width - 12
        for v in [ram, cpu] { x -= v.widest; v.frame = NSRect(x: x, y: 1, width: v.widest, height: bounds.height - 1); x -= gap }
    }

    /// An icon and a number. Its place is kept for the longest it can be, so nothing beside it moves.
    final class Item: NSView {
        let widest: CGFloat
        private let icon = NSImageView(), words = NSTextField(labelWithString: "")
        init(_ name: String, widest text: String, _ look: FormLook) {
            words.font = look.mono ? look.font(11.5) : .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
            words.textColor = look.quiet
            icon.image = look.icon(name, 10.5, look.quiet)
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
