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
    /// Taken hold of and moved.
    var onDrag: ((NSEvent) -> Void)?
    /// How many are in it: a line that opens a group.
    var count: Int?
    /// A page to go to; `on` is the one that shows.
    var isPage = false
    /// The icon warns.
    var warns = false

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
        if isPage, on { look.shade(0.14).setFill(); box.fill() }
        if isHighlighted || hovering { look.ink.withAlphaComponent(isHighlighted ? 0.14 : 0.07).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        if let icon, let i = look.icon(icon, 12.5, warns ? look.warn : look.quiet) {
            i.draw(in: NSRect(x: 10 + (18 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if on, !isPage {   // a tab is open: a dot, and the letters a little stronger
            look.ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.width - 17, y: bounds.midY - 3, width: 6, height: 6)).fill()
        }
        if let count {
            let n = NSAttributedString(string: "\(count)", attributes: [.font: look.font(12), .foregroundColor: look.quiet]), s = n.size()
            n.draw(at: NSPoint(x: bounds.width - 12 - s.width, y: ((bounds.height - s.height) / 2).rounded()))
        }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let t = NSAttributedString(string: title, attributes: [.font: look.font(13, on || (count != nil && !isPage) ? .semibold : .regular), .foregroundColor: look.ink, .paragraphStyle: style])
        let h = t.size().height, wide = bounds.width - 58
        t.draw(in: NSRect(x: 36, y: ((bounds.height - h) / 2).rounded(), width: wide, height: h))
    }
}

/// A title with its icon and a plus, over a list of its own.
final class TermSection: NSView {
    private let look: FormLook, icon = NSImageView(), head: NSTextField
    let add: FormButton, scroll = NSScrollView(), list = TermList()
    var rows: [TermRowButton] = [] { didSet { oldValue.forEach { $0.removeFromSuperview() }; rows.forEach(list.addSubview); needsLayout = true } }
    init(_ title: String, icon name: String, add help: String, _ look: FormLook, onAdd: @escaping () -> Void) {
        self.look = look
        head = NSTextField(labelWithString: title)
        add = FormButton("", .link, look, icon: "plus", run: onAdd)
        super.init(frame: .zero)
        head.font = look.font(13, .semibold); head.textColor = look.ink
        icon.image = look.icon(name, 12.5, look.ink)
        icon.setAccessibilityElement(false)
        add.hint(help, .splitChoose, look); add.setAccessibilityLabel(help)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        for v in [icon, head, add, scroll] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let w = bounds.width, s = icon.image?.size ?? .zero, y: CGFloat = 28
        icon.frame = NSRect(x: 18 + (18 - s.width) / 2, y: 3 + (18 - s.height) / 2, width: s.width, height: s.height)
        head.frame = NSRect(x: 42, y: 3, width: w - 80, height: 18)
        add.frame = NSRect(x: w - 38, y: 0, width: 26, height: 24)
        scroll.frame = NSRect(x: 0, y: y, width: w, height: max(0, bounds.height - y))
var down: CGFloat = 0
        for r in rows { r.frame = NSRect(x: 8, y: down, width: w - 16, height: 30); down += 30 }
        list.frame = NSRect(x: 0, y: 0, width: w, height: down)
    }
}

/// The left column. In the Station it goes from page to page; beside screens it has the ones of this tab.
final class TermSide: NSView {
    var onShelf: (TermShelf) -> Void = { _ in }, onScreen: (Int) -> Void = { _ in }, onDragScreen: (Int, NSEvent) -> Void = { _, _ in }, onSplit: (NSView) -> Void = { _ in }
    private let look: FormLook
    private var screens: TermSection!, pages: [(TermShelf, TermRowButton)] = [], names: [String] = []

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        screens = TermSection(L("In this tab", "Đang xem"), icon: "square.grid.2x2", add: L("Another screen in this tab", "Thêm một màn vào tab này"), look) { [weak self] in if let self { self.onSplit(self.screens.add) } }
        pages = TermShelf.allCases.map { p in
            let b = TermRowButton(p.name, icon: p.icon, look) { [weak self] _ in self?.onShelf(p) }
            b.isPage = true
            return (p, b)
        }
        for v in [screens] + pages.map(\.1) as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    /// `shelf`: in the Station, at that page; nil beside screens.
    func show(shelf: TermShelf?, counts: [TermShelf: Int], screens list: [(name: String, state: TermStand)], front: Int) {
        for (p, b) in pages {
            b.isHidden = shelf == nil; b.on = p == shelf; b.count = counts[p]; b.needsDisplay = true
            b.setAccessibilitySelected(p == shelf); b.setAccessibilityLabel("\(p.name), \(counts[p] ?? 0)")
        }
        screens.isHidden = shelf != nil || list.count < 2
        // A server that does not answer, or is lost, has a sign before its name, which stays whole.
        let now = list.map { $0.state == .up ? $0.name : "\($0.name) (\($0.state.words))" }, signs = list.map { $0.state == .lost ? "exclamationmark.triangle" : $0.state == .waiting ? "hourglass" : nil }
        if now != names {
            names = now
            screens.rows = now.enumerated().map { i, n in
                let b = TermRowButton(signs[i] == nil ? n : list[i].name, icon: signs[i], look) { [weak self] _ in self?.onScreen(i) }
                b.isPage = true; b.warns = list[i].state == .lost; b.hint(n, look); b.setAccessibilityLabel(n)
                b.onDrag = { [weak self] e in self?.onDragScreen(i, e) }
                return b
            }
        }
        for (i, r) in screens.rows.enumerated() { r.on = i == front; r.setAccessibilitySelected(i == front) }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let w = bounds.width, y: CGFloat = 2
        for (i, p) in pages.enumerated() { p.1.frame = NSRect(x: 8, y: y + CGFloat(i) * 38, width: w - 16, height: 36) }
        screens.frame = NSRect(x: 0, y: y + 2, width: w, height: max(0, bounds.height - y - 10))
    }
}

final class TermList: NSView {
    override var isFlipped: Bool { true }
    /// As they are seen, from the top down.
    var inOrder: [NSView] { subviews.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) } }
    /// The one that lies over the others where it is larger than its place. Only the order changes: none of them is taken out.
    weak var top: NSView? { didSet {
        if top !== oldValue { clear(nil) }
        guard let top, subviews.last !== top else { return }
        sortSubviews({ a, b, top in
            let top = top.map { Unmanaged<NSView>.fromOpaque($0).takeUnretainedValue() }
            return a === top ? .orderedDescending : b === top ? .orderedAscending : .orderedSame
        }, context: Unmanaged.passUnretained(top).toOpaque())
    } }
    /// What the top one covers in part goes until it is left, so that no half word sticks to its edge. The bare rim of a line does not count.
    func clear(_ r: NSRect?) { for v in subviews { v.alphaValue = v !== top && r.map { v.frame.insetBy(dx: 0, dy: 3).intersects($0) } == true ? 0 : 1 } }
}

/// The tabs. They share the width there is; the names shorten before anything is cut off.
final class TermStrip: NSView {
    struct Tab { var id: ObjectIdentifier, name: String, icon: String, state = TermStand.up, alone = true }
    var onPick: (Int) -> Void = { _ in }, onClose: (Int) -> Void = { _ in }, onDrag: (Int, NSEvent) -> Void = { _, _ in }, onMenu: (Int, NSView) -> Void = { _, _ in }, onName: (Int) -> Void = { _ in }
    var onNew: () -> Void = {}, onSide: () -> Void = {}, onLog: () -> Void = {}, onFind: () -> Void = {}, onAside: () -> Void = {}
    var onSplit: (NSView) -> Void = { _ in }, onTogether: () -> Void = {}
    var sideHidden = false { didSet { needsLayout = true } }
    /// The window has the whole display, and its three buttons are away.
    var full = false { didSet { needsLayout = true } }
    /// The panel is open: its button stays lit.
    var aside = false { didSet { if aside != oldValue { panel.layer?.backgroundColor = aside ? look.shade(look.dark ? 0.16 : 0.12).cgColor : nil; panel.setAccessibilityValue(aside ? L("open", "đang mở") : "") } } }
    /// The places to put beside the screen in front, from the keyboard.
    func askSplit() { if !split.isHidden { onSplit(split) } }
    private let look: FormLook
    private var tabs: [(id: ObjectIdentifier, view: TermTab)] = []
    private var side: FormButton!, new: FormButton!, split: FormButton!, log: FormButton!, find: FormButton!, panel: FormButton!, together: TermChoice!

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        side = tool("", "sidebar.left", L("Show or hide the list for this tab", "Hiện hoặc ẩn danh sách ở tab này"), .side) { [weak self] in self?.onSide() }
        new = tool("", "plus", L("New tab: servers, keys, commands", "Tab mới: server, key, lệnh"), .newTab) { [weak self] in self?.onNew() }
        split = tool("", "rectangle.split.2x1", L("Another screen beside this one", "Thêm một màn bên cạnh"), .splitChoose) { [weak self] in guard let self else { return }; self.onSplit(self.split) }
        log = tool("", "text.alignleft", L("View log", "Xem log"), .log) { [weak self] in self?.onLog() }
        find = tool("", "magnifyingglass", L("Find", "Tìm"), .find) { [weak self] in self?.onFind() }
        panel = tool("", "sidebar.right", L("Commands, history, library and settings", "Lệnh, lịch sử, thư viện và cài đặt"), .commands) { [weak self] in self?.onAside() }
        panel.layer?.cornerRadius = min(look.small, 7)
        together = TermChoice(L("Type in all", "Gõ vào mọi màn"), icon: TermKeys.broadcast, look, radio: false) { [weak self] in self?.onTogether() }
        for v in [side, new, split, log, find, panel, together] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityLabel(L("Tabs", "Các tab"))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    private func tool(_ title: String, _ icon: String, _ help: String, _ act: TermAct, _ run: @escaping () -> Void) -> FormButton {
        weak var me: NSView?
        let b = FormButton(title, .link, look, icon: icon) { if let me { TermMotion.tap(me) }; run() }
        me = b
        b.wantsLayer = true
        b.hint(help, act, look)
        b.setAccessibilityLabel(help)
        return b
    }

    /// `screens`: a tab with a terminal is in front. `all`: so many screens get what is typed, 0 while each has its own; nil where there is only one.
    func show(_ list: [Tab], at: Int, screens: Bool, all: Int?, side showsSide: Bool = true) {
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
            v.onName = { [weak self] in if let k = i() { self?.onName(k) } }
            if let f = naming?.field, f.superview === self { addSubview(v, positioned: .below, relativeTo: f) } else { addSubview(v) }
            return (l.id, v)
        }
        for (k, t) in tabs.enumerated() { t.view.show(list[k].name, icon: list[k].icon, state: list[k].state, on: k == at, keys: TermKeys.tab(k, of: list.count), alone: list[k].alone) }
        for b in [split, log, find] as [FormButton] { b.isHidden = !screens }
        side.isHidden = !showsSide
        together.isHidden = all == nil
        let n = all ?? 0
        together.say(n > 0 ? L("Typing in \(n) screens", "Đang gõ vào \(n) màn") : L("Type in all", "Gõ vào mọi màn"), short: n > 0 ? "\(n)" : "", on: n > 0)
        together.hint(n > 0 ? L("Broadcast is on: \(n) screens get what you type. Press to stop", "Broadcast đang bật: \(n) màn cùng nhận chữ bạn gõ. Bấm để tắt")
            : L("Broadcast: type once, every screen of this tab gets it", "Broadcast: gõ một lần, mọi màn trong tab này cùng nhận"), .together, look)
        needsLayout = true
        guard !same, !first else { return }
        layoutSubtreeIfNeeded()
        for t in tabs { TermMotion.glide(t.view, from: was[t.id], scales: false) }
    }

    /// Which tabs show that they are connecting.
    var busyTabs: [Bool] { tabs.map(\.view.isBusy) }

    /// The name of a tab is typed in the tab itself, which gets the room for it.
    private var naming: (id: ObjectIdentifier, field: TermInPlace)?
    func name(_ i: Int, _ field: TermInPlace) {
        guard tabs.indices.contains(i) else { return }
        naming?.field.end()
        naming = (tabs[i].id, field)
        addSubview(field); needsLayout = true; layoutSubtreeIfNeeded()
        field.begin()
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
        mark.isHidden = false; mark.frame = NSRect(x: x, y: 6, width: 3, height: 28)
    }
    private let mark = NSView()

    override func layout() {
        super.layout()
        let y: CGFloat = 6, h: CGFloat = 28
        var x: CGFloat = full ? 8 : 80   // room for the window's three buttons
        if !side.isHidden { side.frame = NSRect(x: x, y: y, width: 30, height: h); x += 36 }
        var right = bounds.width - 6
        for b in [panel, find, log, split] as [FormButton] where !b.isHidden { right -= 32; b.frame = NSRect(x: right, y: y, width: 30, height: h) }
        if !together.isHidden {
            // Its words go before the names of the tabs do.
            let free = right - x - 46 - 8
            together.brief = false
            together.brief = free - together.intrinsicContentSize.width < CGFloat(tabs.count) * 84
            let w = together.intrinsicContentSize.width
            right -= w + 8; together.frame = NSRect(x: right, y: y - 1, width: w, height: 30)
        }
        // Tabs and the plus never go under what is on the right: where there are too many the ones round the front stay.
        let room = max(0, right - 12 - 34 - x), least: CGFloat = 32, fit = max(1, Int(room / least)), n = tabs.count
        let w = n == 0 ? 0 : min(190, max(least, (room / CGFloat(min(n, fit))).rounded(.down)))
        let front = tabs.firstIndex { $0.view.isFront } ?? 0, first = n > fit ? min(max(0, front - fit / 2), n - fit) : 0
        for (i, t) in tabs.enumerated() {
            t.view.isHidden = i < first || i >= first + fit
            t.view.frame = NSRect(x: x + CGFloat(max(0, i - first)) * w, y: y, width: max(0, w - 4), height: h)
        }
        new.frame = NSRect(x: x + CGFloat(min(n, fit)) * w + 2, y: y, width: 30, height: h)
        guard let one = naming, one.field.superview === self else { naming = nil; return }
        guard let t = tabs.first(where: { $0.id == one.id })?.view, !t.isHidden else { naming = nil; return DispatchQueue.main.async { one.field.end() } }
        // Over the plus too, which is not needed meanwhile, but never over what is on the right.
        let end = right - 8, wide = min(max(t.frame.width, 170), end - x)
        one.field.frame = NSRect(x: max(x, min(t.frame.minX, end - wide)), y: y, width: wide, height: h)
    }
}

/// How a screen stands, or a tab: then it is the one that most needs to be known.
enum TermStand: Int {
    case up, ended, connecting, waiting, lost
    init(_ s: TermSession) { self = s.isLost ? .lost : s.isWaiting ? .waiting : s.isConnecting ? .connecting : s.ended != nil ? .ended : .up }
    /// One that has ended counts only when all have.
    init(_ all: [TermSession]) {
        let l = all.map(TermStand.init), top = l.max { $0.rawValue < $1.rawValue } ?? .up
        self = top == .ended && l.contains(.up) ? .up : top
    }
    var words: String {
        switch self {
        case .up: ""
        case .ended: L("ended", "đã dừng")
        case .connecting: L("connecting", "đang kết nối")
        case .waiting: L("does not answer", "chưa trả lời")
        case .lost: L("connection lost", "mất kết nối")
        }
    }
}

final class TermTab: NSButton {
    var onPick: () -> Void = {}, onClose: () -> Void = {}, onDrag: (NSEvent) -> Void = { _ in }, onMenu: () -> Void = {}, onName: () -> Void = {}
    /// Something dragged would go into this tab.
    var lit = false { didSet { if lit != oldValue { needsDisplay = true } } }
    private let look: FormLook
    private var icon = "", on = false, lost = false
    var isFront: Bool { on }
    var isBusy: Bool { spin.turns }
    private var hovering = false { didSet { needsDisplay = true; showClose() } }
    private var x: FormButton!
    private let spin = TermSpin()

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        x = FormButton("", .link, look, icon: "xmark") { [weak self] in self?.onClose() }
        x.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        addSubview(x); addSubview(spin)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { onPick() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { onName() } else if window?.isDrag(e) == true { onDrag(e) } else { TermMotion.tap(self); onPick() } }
    override func rightMouseDown(with event: NSEvent) { onMenu() }
    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { onClose() } }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else if e.keyCode == 125 { onMenu() } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    /// `keys`: the ones that lead here. `alone`: there is no other screen in it, so the key that closes the screen in front closes the tab.
    func show(_ name: String, icon: String, state: TermStand, on: Bool, keys: String, alone: Bool) {
        title = name; spin.turns = state == .connecting || state == .waiting; lost = state == .lost; self.icon = lost ? "exclamationmark.triangle" : state == .ended ? "stop.circle" : icon; self.on = on
        hint(name, keys: keys, look)
        x.hint(L("Close tab", "Đóng tab"), on && alone ? .close : nil, look)
        x.setAccessibilityLabel(L("Close \(name)", "Đóng \(name)"))
        setAccessibilityLabel(name + (state == .up ? "" : ", " + state.words))
        setAccessibilityValue(on ? 1 : 0)
        showClose(); needsDisplay = true
    }
    private func showClose() { x.isHidden = !(hovering || (on && bounds.width > 100)) || bounds.width < 64 }
    override func layout() { super.layout(); x.frame = NSRect(x: bounds.width - 26, y: 2, width: 24, height: 24); spin.frame = NSRect(x: 9, y: (bounds.height - 16) / 2, width: 16, height: 16); showClose() }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on { look.shade(look.dark ? 0.14 : 0.1).setFill(); box.fill() } else if hovering { look.ink.withAlphaComponent(0.06).setFill(); box.fill() }
        if lit { look.accent.withAlphaComponent(0.2).setFill(); box.fill() }
        if lit || window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        let colour = on ? look.ink : look.quiet
        if !spin.turns, let i = look.icon(icon, 11, lost ? look.warn : colour) {
            i.draw(in: NSRect(x: 9 + (16 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let room = bounds.width - 30 - (x.isHidden ? 8 : 28)
        guard room > 26 else { return }
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingMiddle
        let t = NSAttributedString(string: title, attributes: [.font: look.font(12.5, on ? .semibold : .regular), .foregroundColor: colour, .paragraphStyle: style])
        let h = t.size().height
        t.draw(in: NSRect(x: 30, y: ((bounds.height - h) / 2).rounded(), width: room, height: h))
    }
}
private extension NSAccessibility.Subrole { static let tabButtonSubrole = NSAccessibility.Subrole(rawValue: "AXTabButton") }

/// Shown when a tab's program is gone, or its server does not answer: what happened, and what to do about it.
final class TermEndBar: NSView {
    var onAgain: () -> Void = {}, onClose: () -> Void = {}, onEdit: () -> Void = {}, onAll: () -> Void = {}
    private let look: FormLook, words = NSTextField(labelWithString: ""), icon = NSImageView()
    private let more = NSTextField(wrappingLabelWithString: ""), spin = TermSpin()
    private var again: FormButton!, shut: FormButton!, edit: FormButton!, all: FormButton!, edits = false, connect = false
    /// The connection, when it is that which is told about, and since when it does not answer.
    private var link: TermLink?, lost = 0, timer: Timer?
    /// The clock; a picture sets its own.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var says: String { words.stringValue }

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.shade(0.06).cgColor
        words.font = look.font(13); words.textColor = look.ink; words.lineBreakMode = .byTruncatingTail
        again = FormButton(L("Start again", "Chạy lại"), .primary, look) { [weak self] in self?.onAgain() }
        shut = FormButton(L("Close", "Đóng"), .plain, look) { [weak self] in self?.onClose() }
        edit = FormButton(L("Edit server", "Sửa server"), .plain, look) { [weak self] in self?.onEdit() }
        all = FormButton("", .plain, look) { [weak self] in self?.onAll() }
        more.font = look.font(12); more.textColor = look.quiet; more.isSelectable = false
        for v in [icon, spin, words, more, again, all, shut, edit] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func say(_ kind: TermSession.Kind, _ code: Int32, _ connect: TermConnect? = nil) {
        var server = false
        link = nil; more.stringValue = ""; spin.turns = false; icon.isHidden = false; again.isHidden = false; all.isHidden = true; dress(); beat()
        edits = false; self.connect = connect?.end != nil
        if case .failed(let f)? = connect?.end {
            server = true; words.stringValue = f.words
            if case .saved = kind { edits = true }
        } else if connect?.end == .stopped {
            server = true; words.stringValue = L("Connecting was cancelled.", "Đã huỷ kết nối.")
        } else if let h = kind.server {
            server = true
            words.stringValue = L("Signed out of \(h)", "Đã thoát khỏi \(h)")   // with whatever number the last command there left
        } else { words.stringValue = L("The shell ended, code \(code)", "Shell đã dừng, mã \(code)") }
        let fine = code == 0 || kind.server != nil && connect?.end == nil
        words.toolTip = [words.stringValue, connect?.line ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        icon.image = look.icon(fine ? "checkmark.circle" : "exclamationmark.triangle", 13, fine ? look.quiet : look.warn)
        again.title = connect?.end != nil ? L("Try again", "Thử lại") : server ? L("Connect again", "Kết nối lại") : L("Start again", "Chạy lại")
        again.setAccessibilityLabel(again.title)
        again.invalidateIntrinsicContentSize()
        needsLayout = true
    }

    // MARK: A server that does not answer

    /// `all`: so many connections are lost, in every tab.
    func say(_ s: TermSession, _ l: TermLink, all n: Int) {
        let name = s.kind.server ?? "", over = l.state == .lost
        link = l; lost = n; edits = false; connect = false
        more.stringValue = if !over { s.isHolding ? L("What you type is sent when the server answers.", "Chữ bạn gõ sẽ được gửi khi server trả lời.") : "" }
            else if s.dropped { L("What you typed just now was not sent.", "Chữ vừa gõ không được gửi đi.") }
            else if l.unsure { L("The last command may not have reached the server.", "Lệnh vừa gõ có thể chưa tới server.") }
            else if l.cut { L("This Mac's network is off or has changed.", "Mạng của máy này đã tắt hoặc đã đổi.") }
            else if s.ended == nil { L("If the server answers again, this screen goes on.", "Nếu server trả lời lại, màn này sẽ chạy tiếp.") } else { "" }
        spin.turns = !over; icon.isHidden = !over; icon.image = look.icon("exclamationmark.triangle", 13, look.warn)
        again.isHidden = !over; all.isHidden = !over || n < 2; shut.isHidden = !over; edit.isHidden = true
        if over { words.stringValue = L("Lost the connection to \(name)", "Mất kết nối với \(name)") }
        again.title = L("Connect again", "Kết nối lại"); all.title = L("Connect all \(n) again", "Kết nối lại cả \(n)")
        for b in [again, all] as [FormButton] { b.setAccessibilityLabel(b.title); b.invalidateIntrinsicContentSize() }
        all.hint(L("Every server whose connection is lost, in all tabs", "Mọi server đang mất kết nối, ở tất cả các tab"), look)
        icon.toolTip = nil
        dress(); tick(); beat()
        needsLayout = true
    }
    /// Words that are needed are not cut off: they take a second line in a narrow screen.
    private func dress() {
        let wraps = link != nil
        words.maximumNumberOfLines = wraps ? 3 : 1; words.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail; words.cell?.wraps = wraps
    }
    private func tick() {
        guard let l = link, l.state == .waiting else { return }
        let t = TermWaitView.time(max(1, Int(clock() - l.since)))
        words.stringValue = l.cut ? L("This Mac's network is off or has changed, waiting… \(t)", "Mạng của máy đã tắt hoặc đã đổi, đang chờ… \(t)") : L("The server does not answer yet, waiting… \(t)", "Server chưa trả lời, đang chờ… \(t)")
        words.toolTip = words.stringValue
        needsLayout = true
    }
    /// Seconds are counted only while somebody can see them.
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); beat() }
    private func beat() {
        let on = window != nil && link?.state == .waiting
        guard on != (timer != nil) else { return }
        timer?.invalidate(); timer = nil
        guard on else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    private var shown: [FormButton] { link?.state == .lost ? [again] + (lost > 1 ? [all] : []) : [] }
    /// The buttons beside the words where there is room, under them where there is not.
    private func plan(_ w: CGFloat) -> (beside: Bool, text: CGFloat, words: CGFloat, more: CGFloat) {
        func tall(_ t: NSTextField, _ w: CGFloat) -> CGFloat { t.stringValue.isEmpty ? 0 : t.sizeThatFits(NSSize(width: w, height: 400)).height.rounded(.up) }
        let b = shown.reduce(0) { $0 + $1.intrinsicContentSize.width + 8 }, need = max(wide(words), wide(more)), beside = b == 0 || w - 38 - 12 - b >= need
        let text = max(40, w - 38 - (beside ? b : 0) - 10)
        return (beside, text, tall(words, text), tall(more, text))
    }
    private func wide(_ t: NSTextField) -> CGFloat { t.stringValue.isEmpty ? 0 : (t.attributedStringValue.size().width + 6).rounded(.up) }
    /// So tall in this width.
    func height(in w: CGFloat) -> CGFloat {
        guard link != nil else { return TermRoot.endHeight }
        let p = plan(w)
        return max(TermRoot.endHeight, p.words + p.more + (p.beside ? 18 : 18 + 40))
    }
    private func layoutLink() {
        let w = bounds.width, h = bounds.height, p = plan(w), text = p.words + p.more, y = p.beside ? ((h - text) / 2).rounded() : 9
        words.isHidden = false; words.frame = NSRect(x: 38, y: y, width: p.text, height: p.words)
        more.frame = NSRect(x: 38, y: y + p.words, width: p.text, height: p.more)
        icon.frame = NSRect(x: 12, y: y, width: 18, height: 18); spin.frame = NSRect(x: 13, y: y + 1, width: 16, height: 16)
        shut.isHidden = true; edit.isHidden = true
        guard !shown.isEmpty else { return }
        let by = p.beside ? ((h - 32) / 2).rounded() : y + text + 8
        if p.beside {
            var x = w - 10
            for b in shown { let s = b.intrinsicContentSize.width; x -= s; b.frame = NSRect(x: x, y: by, width: s, height: 32); x -= 8 }
            let s = shut.intrinsicContentSize.width
            if x - s - 50 > max(wide(words), wide(more)) {
                shut.isHidden = false; shut.frame = NSRect(x: x - s, y: by, width: s, height: 32)
                for t in [words, more] { t.frame.size.width = x - s - 8 - 38 }
            }
        } else {
            var x: CGFloat = 12
            for b in shown {
                let s = b.intrinsicContentSize.width
                b.isHidden = x + s > w - 6 && b !== again
                b.frame = NSRect(x: x, y: by, width: min(s, max(0, w - x - 6)), height: 32); x += s + 8
            }
        }
    }

    override func layout() {
        super.layout()
        if link != nil { return layoutLink() }
        more.frame = .zero
        let h = bounds.height, a = again.intrinsicContentSize, s = shut.intrinsicContentSize
        guard h > 0 else { return }
        again.frame = NSRect(x: bounds.width - a.width - 10, y: (h - 32) / 2, width: a.width, height: 32)
        shut.frame = NSRect(x: again.frame.minX - s.width - 8, y: (h - 32) / 2, width: s.width, height: 32)
        let e = edit.intrinsicContentSize.width
        icon.frame = NSRect(x: 12, y: (h - 18) / 2, width: 18, height: 18)
        let tight = connect && shut.frame.minX - 50 < words.intrinsicContentSize.width   // why it did not work comes before closing
        shut.isHidden = tight || again.frame.minX - s.width < 90   // a narrow screen: starting again comes first, closing is in its bar
        var left = (shut.isHidden ? again : shut).frame.minX
        edit.isHidden = !edits || left - e - 58 < words.intrinsicContentSize.width
        if !edit.isHidden { left -= e + 8; edit.frame = NSRect(x: left, y: (h - 32) / 2, width: e, height: 32) }
        words.frame = NSRect(x: 38, y: (h - 18) / 2, width: max(0, left - 50), height: 18)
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
        isBordered = false; title = ""; focusRingType = .none; hint(help, look)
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

/// The line at the bottom: the log of the tab in front on the left, what the terminal costs on the right, and the way to the shortcuts.
final class TermStatus: NSView {
    struct Now: Equatable {
        var lines = 0, most = 0, bytes = 0, mostBytes = 0, speed = 0
        var cpu = 0.0, programs = 0, logs = 0, tabs = 0
        /// So many screens get what is typed; 0 or 1: only the one in front.
        var typing = 0
        /// No screen in front: only what everything costs.
        var plain = false
    }
    static let height: CGFloat = 28
    private let look: FormLook
    private let kept: Item, log: Item, speed: Item, cpu: Item, ram: Item, all: Item, keys: FormButton

    init(_ look: FormLook, onKeys: @escaping () -> Void) {
        self.look = look
        func item(_ icon: String, _ widest: String) -> Item { Item(icon, widest: widest, look) }
        kept = item("text.alignleft", L("200,000 / 200,000 lines", "200.000 / 200.000 dòng"))
        log = item("tray.full", L("Log 256 / 256 MB", "Log 256 / 256 MB"))
        speed = item("arrow.down.to.line", L("000,000 lines/s", "000.000 dòng/s"))
        cpu = item("cpu", "CPU 000%"); ram = item("memorychip", "RAM 0,00 GB")
        all = Item(TermKeys.broadcast, widest: L("Typing in 16 screens", "Đang gõ vào 16 màn"), look, colour: look.accent)
        keys = FormButton(TermKeys.name(.keys) + "  " + TermKeys.label(.keys), .link, look, icon: "command", run: onKeys)
        keys.hint(L("Every shortcut of the terminal, on one page", "Mọi phím tắt của terminal, trên một trang"), .keys, look)
        keys.setAccessibilityLabel(TermKeys.name(.keys))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        for v in [all, kept, log, speed, cpu, ram, keys] as [NSView] { addSubview(v) }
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
        let gap: CGFloat = 18, k = keys.intrinsicContentSize.width, room = bounds.width - 24 - k - gap
        var shown = (typing ? [all] : []) + (plain ? [] : [kept, log, speed]) + [cpu, ram]
        for v in [log, speed, kept] where shown.reduce(-gap, { $0 + $1.widest + gap }) > room { shown.removeAll { $0 === v } }
        for v in [all, kept, log, speed, cpu, ram] { v.isHidden = !shown.contains { $0 === v } }
        var x: CGFloat = 12
        for v in [all, kept, log, speed] where !v.isHidden { v.frame = NSRect(x: x, y: 1, width: v.widest, height: bounds.height - 1); x += v.widest + gap }
        keys.frame = NSRect(x: bounds.width - 8 - k, y: 1, width: k, height: bounds.height - 2)
        x = keys.frame.minX - gap + 6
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
        up = button("chevron.up", L("Previous", "Kết quả trước"), .previous) { [weak self] in self?.onStep(-1) }
        down = button("chevron.down", L("Next", "Kết quả sau"), .next) { [weak self] in self?.onStep(1) }
        shut = button("xmark", L("Close find", "Đóng tìm"), nil) { [weak self] in self?.onClose() }
        for v in [icon, field, words, up, down, shut] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    private func button(_ icon: String, _ help: String, _ act: TermAct?, _ run: @escaping () -> Void) -> FormButton {
        let b = FormButton("", .link, look, icon: icon, run: run)
        b.hint(help, act, keys: act == nil ? "esc" : "", look); b.setAccessibilityLabel(help)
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
