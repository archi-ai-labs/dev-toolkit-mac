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
    private var hovering = false { didSet { needsDisplay = true } }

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
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if isHighlighted || hovering { look.ink.withAlphaComponent(isHighlighted ? 0.14 : 0.07).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        if let icon, let i = look.icon(icon, 12.5, look.quiet) {
            i.draw(in: NSRect(x: 10 + (18 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if on {   // a tab is open: a dot, and the letters a little stronger
            look.ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.width - 17, y: bounds.midY - 3, width: 6, height: 6)).fill()
        }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let t = NSAttributedString(string: title, attributes: [.font: look.font(13, on ? .semibold : .regular), .foregroundColor: look.ink, .paragraphStyle: style])
        let h = t.size().height
        t.draw(in: NSRect(x: 36, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 36 - 22, height: h))
    }
}

/// This Mac and the servers of ~/.ssh/config.
final class TermSide: NSView, NSTextFieldDelegate {
    var onLocal: () -> Void = {}, onHost: (String, Bool) -> Void = { _, _ in }
    private let look: FormLook
    private var hosts: [String] = [], opened = Set<String>()
    private let local: TermRowButton
    private let head = NSTextField(labelWithString: L("Servers", "Server")), headIcon = NSImageView(), rule = NSView()
    private let filter = NSTextField(), filterBox: FormBox
    private let scroll = NSScrollView(), list = TermList()
    private let empty = NSTextField(wrappingLabelWithString: L("Add a Host to ~/.ssh/config and it shows here.", "Thêm Host vào ~/.ssh/config, server sẽ hiện ở đây."))
    private var rows: [TermRowButton] = []
    private static let filterFrom = 9

    init(_ look: FormLook, hosts: [String]) {
        self.look = look
        filterBox = FormBox(filter, look)
        weak var me: TermSide?
        local = TermRowButton(L("This Mac", "Máy này"), icon: "laptopcomputer", look) { _ in me?.onLocal() }
        super.init(frame: .zero)
        me = self
        wantsLayer = true
        layer?.backgroundColor = look.shade(look.dark ? 0.035 : 0.03).cgColor
        local.toolTip = L("New tab on this Mac", "Mở tab mới trên máy này")
        head.font = look.font(13.5, .semibold); head.textColor = look.ink
        head.setAccessibilityRole(.staticText)
        headIcon.image = look.icon("server.rack", 12.5, look.ink)
        rule.wantsLayer = true; rule.layer?.backgroundColor = look.shade(0.12).cgColor
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink
        filter.placeholderAttributedString = NSAttributedString(string: L("e.g. web", "VD: web"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(L("Find a server", "Tìm server"))
        filter.delegate = self
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        empty.font = look.font(12); empty.textColor = look.quiet; empty.isSelectable = false
        for v in [local, rule, headIcon, head, filterBox, scroll, empty] { addSubview(v) }
        show(hosts)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func show(_ names: [String]) { guard names != hosts || rows.isEmpty else { return }; hosts = names; fill() }
    func mark(open: Set<String>) { opened = open; for r in rows { r.on = open.contains(r.title); r.setAccessibilityValue(r.on ? L("tab open", "đang mở tab") : nil) } }
    func controlTextDidChange(_ n: Notification) { fill() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)), let first = rows.first { onHost(first.title, false); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { filter.stringValue = ""; fill(); return true }
        return false
    }

    private func fill() {
        let words = filter.stringValue.trimmingCharacters(in: .whitespaces)
        rows.forEach { $0.removeFromSuperview() }
        rows = hosts.filter { words.isEmpty || $0.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil }.map { h in
            let b = TermRowButton(h, icon: nil, look) { [weak self] m in self?.onHost(h, m.contains(.option)) }
            b.toolTip = h + "\n" + L("Option-click: another tab", "Giữ Option và bấm: mở thêm tab")
            list.addSubview(b)
            return b
        }
        filterBox.isHidden = hosts.count < Self.filterFrom
        empty.isHidden = !rows.isEmpty
        if !hosts.isEmpty { empty.stringValue = L("No server by that name.", "Không có server nào tên như vậy.") }
        mark(open: opened)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        local.frame = NSRect(x: 8, y: TermRoot.top + 4, width: w - 16, height: 32)
        var y = local.frame.maxY + 12
        rule.frame = NSRect(x: 18, y: y, width: w - 36, height: 1)
        y += 14
        let s = headIcon.image?.size ?? .zero
        headIcon.frame = NSRect(x: 18 + (18 - s.width) / 2, y: y + (18 - s.height) / 2, width: s.width, height: s.height)
        head.frame = NSRect(x: 42, y: y, width: w - 56, height: 18)
        y += 26
        if !filterBox.isHidden { filterBox.frame = NSRect(x: 14, y: y, width: w - 28, height: 34); y += 42 }
        empty.frame = NSRect(x: 18, y: y + 2, width: w - 36, height: 64)
        scroll.frame = NSRect(x: 0, y: y, width: w, height: max(0, bounds.height - y - 8))
        list.frame = NSRect(x: 0, y: 0, width: w, height: CGFloat(rows.count) * 30)
        for (i, r) in rows.enumerated() { r.frame = NSRect(x: 8, y: CGFloat(i) * 30, width: w - 16, height: 30) }
    }
}
final class TermList: NSView { override var isFlipped: Bool { true } }

/// The tabs. They share the width there is; the names shorten before anything is cut off.
final class TermStrip: NSView {
    var onPick: (Int) -> Void = { _ in }, onClose: (Int) -> Void = { _ in }
    var onNew: () -> Void = {}, onSide: () -> Void = {}, onLog: () -> Void = {}, onFind: () -> Void = {}
    var sideHidden = false { didSet { needsLayout = true } }
    private let look: FormLook
    private var tabs: [TermTab] = []
    private var side: FormButton!, new: FormButton!, log: FormButton!, find: FormButton!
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
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.1).cgColor
        for v in [line, side, new, log, find] as [NSView] { addSubview(v) }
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
        find.frame = NSRect(x: bounds.width - 40, y: 5, width: 30, height: 26)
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
        if case .server(let h) = kind {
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

/// "View log": what to follow, and the command it makes. Nothing runs until Run is pressed.
final class TermLogSheet: NSWindow, PopupWindow, NSTextFieldDelegate {
    private static let width: CGFloat = 480
    private static var last = LogCommand(source: .docker, name: "")
    private let look: FormLook
    private var command = TermLogSheet.last { didSet { Self.last = command; draw() } }
    private let field = NSTextField(), preview = NSTextField(wrappingLabelWithString: ""), hint = NSTextField(wrappingLabelWithString: ""), label = NSTextField(labelWithString: "")
    private var picks: [TermChoice] = [], lines: TermChoice!, errors: TermChoice!, run: FormButton!, cancel: FormButton!, box: FormBox!
    private var touched = false
    /// Why it cannot run in this tab just now.
    var blocked: () -> String? = { nil } { didSet { draw() } }
    var onRun: (String) -> Void = { _ in }
    override var canBecomeKey: Bool { true }

    init(_ look: FormLook, place: String) {
        self.look = look
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 420), styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true
        preventsApplicationTerminationWhenModal = false   // an open form must not keep Dev Buddy from quitting or updating
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        title = L("View log", "Xem log")
        let ground = NSView()
        ground.wantsLayer = true
        ground.layer?.backgroundColor = look.shade(look.dark ? 0.04 : 0).cgColor
        ground.layer?.cornerRadius = min(look.corner, 16); ground.layer?.borderWidth = 1; ground.layer?.borderColor = look.shade(0.2).cgColor
        contentView = ground

        func text(_ t: NSTextField, _ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ colour: NSColor) { t.stringValue = s; t.font = look.font(size, weight); t.textColor = colour; t.preferredMaxLayoutWidth = Self.width - 44 }
        let head = NSTextField(labelWithString: ""), lead = NSTextField(wrappingLabelWithString: "")
        text(head, L("View log", "Xem log"), 17, .semibold, look.ink)
        text(lead, L("In tab: \(place)", "Trong tab: \(place)"), 12, .regular, look.quiet)
        let from = NSTextField(labelWithString: ""); text(from, L("From", "Nguồn"), 12, .medium, look.ink)
        text(label, "", 12, .medium, look.ink)
        let names: [(LogCommand.Source, String, String)] = [(.docker, "Docker", "shippingbox"), (.pm2, "pm2", "square.stack.3d.up"), (.journal, "journalctl", "gearshape"), (.file, L("File", "File"), "doc.text")]
        picks = names.map { s, n, i in TermChoice(n, icon: i, look, radio: true) { [weak self] in self?.command.source = s; self?.focusFirst() } }
        let chips = NSStackView(views: picks); chips.spacing = 6
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular); field.textColor = look.ink
        field.cell?.isScrollable = true; field.cell?.wraps = false; field.cell?.usesSingleLineMode = true
        field.isAutomaticTextCompletionEnabled = false
        field.delegate = self
        field.stringValue = command.name
        box = FormBox(field, look)
        lines = TermChoice(L("Last \(LogCommand.lines) lines", "\(LogCommand.lines) dòng gần nhất"), icon: nil, look, radio: false) { [weak self] in self?.command.lastLines.toggle() }
        errors = TermChoice(L("Errors only", "Chỉ dòng lỗi"), icon: nil, look, radio: false) { [weak self] in self?.command.errorsOnly.toggle() }
        errors.toolTip = L("Filtered on the server, so only those lines are sent", "Lọc ngay trên server, chỉ dòng lỗi được gửi về")
        let options = NSStackView(views: [lines, errors]); options.spacing = 6
        let what = NSTextField(labelWithString: ""); text(what, L("Command", "Lệnh sẽ chạy"), 12, .medium, look.ink)
        text(preview, "", 12, .regular, look.ink)
        preview.font = .monospacedSystemFont(ofSize: 12, weight: .regular); preview.isSelectable = true
        preview.preferredMaxLayoutWidth = Self.width - 68; preview.maximumNumberOfLines = 6
        preview.lineBreakMode = .byCharWrapping
        let well = NSView(); well.wantsLayer = true
        well.layer?.backgroundColor = look.field.cgColor; well.layer?.cornerRadius = min(look.small, 8)
        preview.translatesAutoresizingMaskIntoConstraints = false
        well.addSubview(preview)
        text(hint, "", 12, .regular, look.warn)
        run = FormButton(L("Run", "Chạy"), .primary, look) { [weak self] in self?.go() }
        run.keyEquivalent = "\r"
        cancel = FormButton(L("Cancel", "Huỷ"), .plain, look) { [weak self] in self?.finish() }
        cancel.keyEquivalent = "\u{1b}"
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [gap, cancel, run]); foot.spacing = 8

        let rows: [NSView] = [head, lead, from, chips, label, box, options, what, well, hint, foot]
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        for (v, s) in [(head, 2), (lead, 16), (chips, 14), (box, 10), (options, 16), (well, 8), (hint, 8)] as [(NSView, CGFloat)] { stack.setCustomSpacing(s, after: v) }
        stack.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 22), stack.widthAnchor.constraint(equalToConstant: Self.width - 44),
            stack.topAnchor.constraint(equalTo: ground.topAnchor, constant: 20), stack.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -20),
            box.widthAnchor.constraint(equalTo: stack.widthAnchor), well.widthAnchor.constraint(equalTo: stack.widthAnchor), foot.widthAnchor.constraint(equalTo: stack.widthAnchor),
            preview.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: 12), preview.trailingAnchor.constraint(equalTo: well.trailingAnchor, constant: -12),
            preview.topAnchor.constraint(equalTo: well.topAnchor, constant: 10), preview.bottomAnchor.constraint(equalTo: well.bottomAnchor, constant: -10),
            hint.heightAnchor.constraint(greaterThanOrEqualToConstant: 16),
        ])
        draw()
    }

    func focusFirst() { _ = makeFirstResponder(field) }
    override func makeFirstResponder(_ r: NSResponder?) -> Bool {
        let done = super.makeFirstResponder(r)
        box?.focused = field.currentEditor() != nil
        return done
    }
    func controlTextDidChange(_ n: Notification) { touched = true; command.name = field.stringValue }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { go(); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { finish(); return true }
        return false
    }

    private func draw() {
        guard run != nil else { return }
        for (p, s) in zip(picks, LogCommand.Source.allCases) { p.on = command.source == s }
        lines.on = command.lastLines; errors.on = command.errorsOnly
        let (name, example) = switch command.source {
        case .docker: (L("Container", "Tên container"), L("e.g. api", "VD: api"))
        case .pm2: (L("pm2 app", "Tên app pm2"), L("e.g. web", "VD: web"))
        case .journal: (L("Service", "Tên service"), L("e.g. nginx", "VD: nginx"))
        case .file: (L("File path", "Đường dẫn file"), L("e.g. /var/log/app.log", "VD: /var/log/app.log"))
        }
        label.stringValue = name
        field.setAccessibilityLabel(name)
        field.placeholderAttributedString = NSAttributedString(string: example, attributes: [.font: field.font!, .foregroundColor: look.quiet])
        let words = command.text, wall = blocked()
        preview.stringValue = words ?? L("Fill in the name to see the command.", "Điền tên để xem lệnh.")
        preview.textColor = words == nil ? look.quiet : look.ink
        let wrong: String? = switch command.problem {
        case .control: L("The name has characters that cannot be typed.", "Tên có ký tự không dùng được.")
        case .dash: L("A name cannot start with a dash.", "Tên không được bắt đầu bằng dấu gạch ngang.")
        case .long: L("The name is too long.", "Tên quá dài.")
        case .empty: touched ? L("The name is missing.", "Còn thiếu tên.") : nil
        case nil: nil
        }
        hint.stringValue = wall ?? wrong ?? ""
        run.dimmed = words == nil || wall != nil
        contentView?.layoutSubtreeIfNeeded()
        if let h = contentView?.fittingSize.height, abs(h - frame.height) > 0.5 {
            var f = frame; f.origin.y += f.height - h; f.size = NSSize(width: Self.width, height: h); setFrame(f, display: true)
        }
    }
    private func go() {
        touched = true; draw()
        guard blocked() == nil, let words = command.text else { focusFirst(); return }
        finish()
        onRun(words)
    }
    private func finish() { sheetParent?.endSheet(self); orderOut(nil) }
}

/// One of several (radio) or a switch of its own, with a mark that is not only a colour.
final class TermChoice: NSButton {
    private let look: FormLook, icon: String?, radio: Bool, run: () -> Void
    var on = false { didSet { setAccessibilityValue(on ? 1 : 0); invalidateIntrinsicContentSize(); needsDisplay = true } }
    init(_ title: String, icon: String?, _ look: FormLook, radio: Bool, run: @escaping () -> Void) {
        self.look = look; self.icon = icon; self.radio = radio; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(radio ? .radioButton : .checkBox)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    private var words: NSAttributedString { NSAttributedString(string: title, attributes: [.font: look.font(12.5, .medium), .foregroundColor: look.ink]) }
    override var intrinsicContentSize: NSSize { NSSize(width: (words.size().width + 40).rounded(.up), height: 30) }
    override func draw(_ dirtyRect: NSRect) {
        let r = look.small == 0 ? 0 : bounds.height / 2, p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on, radio { look.shade(0.14).setFill(); p.fill() }
        let focused = window?.firstResponder === self
        (focused ? look.accent : on ? look.ink : look.edge).setStroke()
        p.lineWidth = focused ? 2 : 1; p.stroke()
        let name = icon ?? (on ? "checkmark.square" : "square")
        if let i = look.icon(name, 11.5, on ? look.ink : look.quiet) {
            i.draw(in: NSRect(x: 11 + (14 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let t = words
        t.draw(at: NSPoint(x: 29, y: ((bounds.height - t.size().height) / 2).rounded()))
    }
}
