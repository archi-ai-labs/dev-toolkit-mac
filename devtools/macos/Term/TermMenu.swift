import AppKit

/// One line of a list that opens under a button.
struct TermChoiceItem {
    var title: String, detail = "", keys = "", icon: String, on = false
    /// `keys`: the shortcut that does the same. `apart`: a thin line above it.
    var apart = false
    var run: () -> Void
}

/// The list itself, drawn in the panel's theme. The window it belongs to keeps the keyboard: arrows, Home and End move,
/// typing goes to a line by its first letters, Return picks, Esc or a click elsewhere shuts it.
@MainActor
final class TermMenu: NSWindow {
    private static var now: TermMenu?
    static var isOpen: Bool { now != nil }
    private let rows: [Row], done: () -> Void
    private var at = -1 { didSet { for (i, r) in rows.enumerated() { r.lit = i == at }; if rows.indices.contains(at) { NSAccessibility.post(element: rows[at], notification: .focusedUIElementChanged) } } }
    private var monitor: Any?, watches: [NSObjectProtocol] = [], typed = "", typedAt = Date.distantPast
    private static let row: CGFloat = 34, pad: CGFloat = 5, line: CGFloat = 9

    /// Opens it under `view`, or above where there is no room below. As wide as `width`, or as its longest line.
    /// `at`: a point in the view, for a right click.
    static func open(_ items: [TermChoiceItem], under view: NSView, at point: NSPoint? = nil, width: CGFloat? = nil, _ look: FormLook, done: @escaping () -> Void = {}) {
        now?.shut()
        guard let parent = view.window, !items.isEmpty else { return }
        let m = TermMenu(items, width: width, look, done: done)
        let box = parent.convertToScreen(view.convert(point.map { NSRect(origin: $0, size: .zero) } ?? view.bounds, to: nil)), area = parent.screen?.visibleFrame ?? box
        var x = width == nil && point == nil ? box.maxX - m.frame.width : box.minX, y = box.minY - 4 - m.frame.height
        if y < area.minY + 4 { y = min(box.maxY + 4, area.maxY - m.frame.height - 4) }
        x = max(area.minX + 4, min(x, area.maxX - m.frame.width - 4))
        m.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        if !TermMotion.isOff { m.alphaValue = 0 }
        parent.addChildWindow(m, ordered: .above)
        if !TermMotion.isOff { NSAnimationContext.runAnimationGroup { $0.duration = 0.12; m.animator().alphaValue = 1 } }
        now = m
        m.at = items.firstIndex(where: \.on) ?? 0
        m.listen(parent)
    }

    private init(_ items: [TermChoiceItem], width: CGFloat?, _ look: FormLook, done: @escaping () -> Void) {
        let look = look.front
        rows = items.map { Row($0, look) }; self.done = done
        let w = width ?? max(180, rows.map(\.wanted).max() ?? 0) + Self.pad * 2
        let h = CGFloat(items.count) * Self.row + CGFloat(items.filter(\.apart).count) * Self.line + Self.pad * 2
        super.init(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; animationBehavior = .none
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        let ground = TermList()
        ground.wantsLayer = true
        ground.layer?.backgroundColor = look.shade(look.dark ? 0.09 : 0).cgColor
        ground.layer?.cornerRadius = min(look.small + 3, 11); ground.layer?.borderWidth = 1; ground.layer?.borderColor = look.shade(0.24).cgColor
        ground.setAccessibilityElement(true); ground.setAccessibilityRole(.menu); ground.setAccessibilityChildren(rows)
        contentView = ground
        var y = Self.pad
        for (i, r) in rows.enumerated() {
            if items[i].apart {
                let l = NSView(frame: NSRect(x: 12, y: y + 4, width: w - 24, height: 1))
                l.wantsLayer = true; l.layer?.backgroundColor = look.shade(0.18).cgColor
                ground.addSubview(l); y += Self.line
            }
            r.frame = NSRect(x: Self.pad, y: y, width: w - Self.pad * 2, height: Self.row); y += Self.row
            r.onEnter = { [weak self] in self?.at = i }
            r.onPick = { [weak self] in self?.pick(i) }
            ground.addSubview(r)
        }
    }
    override var canBecomeKey: Bool { false }

    private func listen(_ parent: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] e in
            guard let self else { return e }
            if e.type == .keyDown { self.key(e); return nil }
            if e.window === self { return e }
            self.shut()
            return [.scrollWheel, .rightMouseDown].contains(e.type) ? e : nil   // the click only shuts the list; a right click asks for another
        }
        let c = NotificationCenter.default
        for (n, o) in [(NSApplication.didResignActiveNotification, nil), (NSWindow.didResignKeyNotification, parent), (NSWindow.willCloseNotification, parent), (NSWindow.didResizeNotification, parent)] as [(Notification.Name, Any?)] {
            watches.append(c.addObserver(forName: n, object: o, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.shut() } })
        }
    }
    private func key(_ e: NSEvent) {
        switch e.keyCode {
        case 125: at = (at + 1) % rows.count
        case 126: at = (at + rows.count - 1) % rows.count
        case 115: at = 0
        case 119: at = rows.count - 1
        case 36, 76, 49: pick(at)
        case 53, 48: shut()
        default:
            guard e.modifierFlags.intersection([.command, .control]).isEmpty, let s = e.characters, !s.isEmpty else { return shut() }
            typed = Date().timeIntervalSince(typedAt) > 1 ? s : typed + s
            typedAt = Date()
            if let i = rows.firstIndex(where: { $0.item.title.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }) { at = i }
        }
    }
    private func pick(_ i: Int) {
        guard rows.indices.contains(i) else { return }
        shut()
        rows[i].item.run()
    }
    private func shut() {
        guard Self.now === self else { return }
        Self.now = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        parent?.removeChildWindow(self)
        orderOut(nil)
        done()
    }

    fileprivate final class Row: NSView {
        let item: TermChoiceItem, look: FormLook
        var onEnter: () -> Void = {}, onPick: () -> Void = {}
        var lit = false { didSet { if lit != oldValue { needsDisplay = true } } }
        init(_ item: TermChoiceItem, _ look: FormLook) {
            self.item = item; self.look = look
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
            setAccessibilityElement(true); setAccessibilityRole(.menuItem)
            setAccessibilityLabel([item.title, item.detail, item.keys].filter { !$0.isEmpty }.joined(separator: ", "))
            setAccessibilitySelected(item.on)
            toolTip = item.detail.isEmpty ? nil : item.detail + "/" + item.title
        }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseMoved(with event: NSEvent) { if !lit { onEnter() } }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onPick() } }
        override func accessibilityPerformPress() -> Bool { onPick(); return true }

        private func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ colour: NSColor) -> NSAttributedString {
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingMiddle
            return NSAttributedString(string: s, attributes: [.font: look.font(size, weight), .foregroundColor: colour, .paragraphStyle: p])
        }
        /// What stands on the right: the shortcut, or more about it.
        private var side: String { item.keys.isEmpty ? item.detail : item.keys }
        var wanted: CGFloat { (text(item.title, 13, .semibold, look.ink).size().width + (side.isEmpty ? 0 : text(side, 12, .regular, look.quiet).size().width + 16) + 36 + 34).rounded(.up) }
        override func draw(_ dirtyRect: NSRect) {
            let r = min(look.small, 8)
            if lit { look.ink.withAlphaComponent(look.dark ? 0.12 : 0.08).setFill(); NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill() }
            func put(_ name: String, _ x: CGFloat, _ colour: NSColor, _ weight: NSFont.Weight = .medium) {
                guard let i = look.icon(name, 12, colour, weight) else { return }
                i.draw(in: NSRect(x: x + (18 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            put(item.icon, 8, item.on || lit ? look.ink : look.quiet)
            if item.on { put("checkmark", bounds.width - 27, look.ink, .semibold) }
            var right = bounds.width - 34
            if !side.isEmpty {
                let d = text(side, 12, .regular, look.quiet), s = d.size(), w = min(s.width + 1, bounds.width * 0.45)
                d.draw(in: NSRect(x: right - w, y: ((bounds.height - s.height) / 2).rounded(), width: w, height: s.height))
                right -= w + 10
            }
            let t = text(item.title, 13, item.on ? .semibold : .regular, look.ink), h = t.size().height
            t.draw(in: NSRect(x: 34, y: ((bounds.height - h) / 2).rounded(), width: max(0, right - 34), height: h))
        }
    }
}

/// The list under a field that is typed in: what is there to choose from, less with every letter. The field keeps the keyboard and hands
/// on the arrows and Return.
@MainActor
final class TermSuggest: NSWindow {
    private let look: FormLook, scroll = NSScrollView(), list = TermList(), ground = NSView()
    private var rows: [TermMenu.Row] = []
    private var monitor: Any?, watches: [NSObjectProtocol] = []
    private weak var under: NSView?
    private var at: Int? { didSet { for (i, r) in rows.enumerated() { r.lit = i == at }; if let at, rows.indices.contains(at) { rows[at].scrollToVisible(rows[at].bounds); NSAccessibility.post(element: rows[at], notification: .focusedUIElementChanged) } } }
    private static let row: CGFloat = 34, pad: CGFloat = 5, most = 6
    var isOpen: Bool { parent != nil }
    /// A line is lit, so Return is for the list.
    var isPicking: Bool { isOpen && at != nil }
    var titles: [String] { rows.map(\.item.title) }

    init(_ look: FormLook) {
        self.look = look.front
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; animationBehavior = .none
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        ground.wantsLayer = true
        ground.layer?.backgroundColor = self.look.shade(look.dark ? 0.09 : 0).cgColor
        ground.layer?.cornerRadius = min(look.small + 3, 11); ground.layer?.borderWidth = 1; ground.layer?.borderColor = self.look.shade(0.24).cgColor
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        list.setAccessibilityElement(true); list.setAccessibilityRole(.list); list.setAccessibilityLabel(L("Suggestions", "Gợi ý"))
        ground.addSubview(scroll); contentView = ground
    }
    override var canBecomeKey: Bool { false }

    /// `lit`: the first line is lit at once. Nothing to show: it goes.
    func show(_ items: [TermChoiceItem], under view: NSView, lit: Bool) {
        guard let home = view.window, !items.isEmpty else { return shut() }
        rows.forEach { $0.removeFromSuperview() }
        rows = items.map { TermMenu.Row($0, look) }
        let w = view.bounds.width, inner = w - Self.pad * 2, apart = items.contains(where: \.apart) && items.count > 1
        var y: CGFloat = 0
        list.subviews.forEach { $0.removeFromSuperview() }
        for (i, r) in rows.enumerated() {
            if items[i].apart, i > 0 {
                let l = NSView(frame: NSRect(x: 7, y: y + 4, width: inner - 14, height: 1))
                l.wantsLayer = true; l.layer?.backgroundColor = look.shade(0.18).cgColor
                list.addSubview(l); y += 9
            }
            r.frame = NSRect(x: 0, y: y, width: inner, height: Self.row); y += Self.row
            r.onEnter = { [weak self] in self?.at = i }
            r.onPick = { [weak self] in self?.at = i; self?.pick() }
            list.addSubview(r)
        }
        list.frame = NSRect(x: 0, y: 0, width: inner, height: y)
        let h = min(y, CGFloat(Self.most) * Self.row + (apart ? 9 : 0)) + Self.pad * 2
        let box = home.convertToScreen(view.convert(view.bounds, to: nil)), floor = home.screen?.visibleFrame.minY ?? -.greatestFiniteMagnitude
        var low = box.minY - 4 - h
        if low < floor + 4 { low = box.maxY + 4 }
        setFrame(NSRect(x: box.minX, y: low, width: w, height: h), display: true)
        scroll.frame = NSRect(x: Self.pad, y: Self.pad, width: inner, height: h - Self.pad * 2)
        list.scroll(.zero)
        at = lit ? 0 : nil
        under = view
        if parent !== home { home.addChildWindow(self, ordered: .above); watch(home) }
    }
    func step(_ n: Int) { guard !rows.isEmpty else { return }; at = at.map { ($0 + n + rows.count) % rows.count } ?? (n > 0 ? 0 : rows.count - 1) }
    func pick() { guard let at, rows.indices.contains(at) else { return }; let run = rows[at].item.run; shut(); run() }
    func shut() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        watches.forEach(NotificationCenter.default.removeObserver); watches = []
        at = nil
        guard let parent else { return }
        parent.removeChildWindow(self); orderOut(nil)
    }
    private func watch(_ home: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            guard let self, e.window !== self else { return e }
            // A press on the field itself leaves it open.
            if let v = self.under, e.window === v.window, v.bounds.contains(v.convert(e.locationInWindow, from: nil)) { return e }
            self.shut()
            return e
        }
        let c = NotificationCenter.default
        for (n, o) in [(NSApplication.didResignActiveNotification, nil), (NSWindow.willCloseNotification, home)] as [(Notification.Name, Any?)] {
            watches.append(c.addObserver(forName: n, object: o, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.shut() } })
        }
    }
}
