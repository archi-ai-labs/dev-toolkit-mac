import AppKit

// The middle of the window: the screens of the tab in front, one to sixteen of them.

/// One screen: its name on top when there are several, the terminal, and what to do when its program is gone.
final class TermPane: NSView {
    let session: TermSession, term: TermView, wait: TermWaitView
    var onAgain: () -> Void = {}, onClose: () -> Void = {}, onBig: () -> Void = {}, onApart: () -> Void = {}, onFocus: () -> Void = {}
    /// Gives up a connection on its way; changes the server it goes to.
    var onStop: () -> Void = {}, onEdit: () -> Void = {}
    /// Connects every lost one again; and how many those are.
    var onAll: () -> Void = {}, lost: () -> Int = { 0 }
    var onDrag: (NSEvent) -> Void = { _ in }
    private let look: FormLook, icon = NSImageView(), name = NSTextField(labelWithString: ""), tile = NSView(), bar = NSView(), roof = NSView(), line = TermPlan(), edge = TermPlan(), spin = TermSpin()
    private var big: FormButton!, more: FormButton!, shut: FormButton!, end: TermEndBar!, down: TermRound!
    private var hovering = false { didSet { showTools() } }
    private var state = State()
    struct State: Equatable { var title = "", server = false, many = false, front = false, together = false, big = false }
    static let head: CGFloat = 34

    init(_ session: TermSession, _ look: FormLook, _ colours: TermColours, fontSize: CGFloat) {
        self.session = session; self.look = look
        term = TermView(colours: colours, fontSize: fontSize)
        wait = TermWaitView(look)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        layer?.masksToBounds = true
        name.lineBreakMode = .byTruncatingMiddle
        icon.setAccessibilityElement(false)
        big = tool("arrow.up.left.and.arrow.down.right", L("Over the whole tab, and back", "Phóng to cả tab, bấm lại để thu nhỏ"), .big) { [weak self] in self?.onBig() }
        more = tool("ellipsis", L("More", "Thêm lựa chọn"), nil) { [weak self] in self?.openMore() }
        shut = tool("xmark", L("Close this screen", "Đóng màn này"), .close) { [weak self] in self?.onClose() }
        end = TermEndBar(look)
        end.onAgain = { [weak self] in self?.onAgain() }
        end.onClose = { [weak self] in self?.onClose() }
        end.onEdit = { [weak self] in self?.onEdit() }
        end.onAll = { [weak self] in self?.onAll() }
        wait.onAgain = { [weak self] in self?.onAgain() }
        wait.onStop = { [weak self] in self?.onStop() }
        wait.onEdit = { [weak self] in self?.onEdit() }
        wait.onFocus = { [weak self] in if let self { self.window?.makeFirstResponder(self.term) } }
        wait.isHidden = true
        down = TermRound(look, L("Go to the newest line", "Xuống dòng mới nhất")) { [weak self] in self?.term.scrollToEnd() }
        down.isHidden = true
        term.onScrolled = { [weak self] back in guard let self else { return }; self.down.isHidden = !back; if self.stays { self.needsLayout = true } }
        term.onFocus = { [weak self] in self?.onFocus() }
        edge.wantsLayer = true; line.wantsLayer = true; tile.wantsLayer = true; bar.wantsLayer = true
        roof.wantsLayer = true; roof.layer?.backgroundColor = look.ground.cgColor
        for v in [term, end, down, wait, roof, bar, edge] as [NSView] { addSubview(v) }
        for v in [line, tile, icon, spin, name, big, more, shut] as [NSView] { bar.addSubview(v) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    /// The edge lies on top and takes no clicks; the bar is taken hold of as a whole.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let v = super.hitTest(point)
        return v === bar || v === tile || v === icon || v === name ? self : v
    }
    private func tool(_ icon: String, _ help: String, _ act: TermAct?, _ run: @escaping () -> Void) -> FormButton {
        weak var me: NSView?
        let b = FormButton("", .link, look, icon: icon) { if let me { TermMotion.tap(me) }; run() }
        me = b
        b.hint(help, act, look)
        b.setAccessibilityLabel(help)
        return b
    }
    private func openMore() {
        TermMenu.open([TermChoiceItem(title: state.big ? L("Back to all screens", "Thu nhỏ lại") : L("Over the whole tab", "Phóng to"), keys: TermKeys.label(.big), icon: "arrow.up.left.and.arrow.down.right") { [weak self] in self?.onBig() },
                       TermChoiceItem(title: L("Into a tab of its own", "Tách thành tab riêng"), icon: "rectangle.portrait.and.arrow.right") { [weak self] in self?.onApart() },
                       TermChoiceItem(title: L("Close", "Đóng"), keys: TermKeys.label(.close), icon: "xmark", apart: true) { [weak self] in self?.onClose() }], under: more, look)
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { return onBig() }
        window?.makeFirstResponder(term)
        if window?.isDrag(e) == true { onDrag(e) }
    }
    override func rightMouseDown(with event: NSEvent) { if state.many { openMore() } }

    func show(_ s: State) {
        // Over the screen only while there is nothing on it to read: then what went wrong stands in the line at its foot.
        let c = session.connect, covers = c.map { $0.end == nil ? !$0.spoke : !session.hasSpoken } ?? false
        if let c, covers { wait.show(session.kind, c, many: s.many) } else if !wait.isHidden { wait.hide() }
        wait.isHidden = !covers
        if let l = session.link, !covers { end.say(session, l, all: lost()) } else if let code = session.ended, !covers { end.say(session.kind, code, c) }
        end.isHidden = session.ended == nil && session.link == nil || covers
        spin.turns = session.isConnecting || session.isWaiting; icon.isHidden = spin.turns
        down.isHidden = session.anchor == nil || covers
        needsLayout = true
        guard s != state else { return }
        state = s
        name.stringValue = s.title; name.toolTip = s.title
        name.font = look.font(12, s.front ? .semibold : .regular)
        name.textColor = s.front || s.together ? look.ink : look.quiet
        icon.image = look.icon(s.together ? TermKeys.broadcast : s.server ? "server.rack" : "laptopcomputer", 11, s.together ? look.accent : look.hue(s.server ? .server : .plain))
        tile.layer?.backgroundColor = look.tile(s.server ? .server : .plain).cgColor; tile.layer?.cornerRadius = min(look.small, 6)
        bar.isHidden = !s.many; roof.isHidden = !s.many
        edge.isHidden = !s.many
        // The screens are one surface. Each has a bar for its name; the one in front has a stronger bar with a line of the accent over
        // it, and all that get the typing have the edge and the bar in the accent.
        edge.layer?.borderWidth = s.many && s.together ? 1 : 0; edge.layer?.borderColor = look.accent.cgColor
        bar.layer?.backgroundColor = (s.together ? FormLook.mix(look.accent, into: look.ground, look.dark ? 0.2 : 0.12) : s.front ? look.panel.shade(0.05) : look.panel.ground).cgColor
        let r = s.many ? min(look.small, 8) : 0
        line.layer?.backgroundColor = look.accent.cgColor; line.isHidden = !s.front || s.together
        bar.layer?.cornerRadius = r; bar.layer?.masksToBounds = true; edge.layer?.cornerRadius = r; layer?.cornerRadius = s.together ? r : 0
        setAccessibilityLabel(s.title + (s.together ? ", " + L("gets what you type", "đang nhận chữ bạn gõ") : ""))
        showTools()
    }
    private func showTools() {
        let on = state.many && (hovering || state.front)
        for b in [big, more, shut] as [FormButton] { b.isHidden = !on }
        needsLayout = true
    }

    /// The program still runs, and the line at the foot may go again: the rows and columns stay as they are. What is on the screen moves up
    /// only as far as the line would lie over something, and the server is not told of a size that is gone a moment later.
    private var stays: Bool { !end.isHidden && session.ended == nil }
    private func lift(_ t: NSRect, _ foot: CGFloat) -> CGFloat {
        guard stays else { return 0 }
        let used = session.anchor != nil ? t.height : min(t.height, term.foot)
        return max(0, used - (t.height - foot))
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height, top = state.many ? Self.head : 0, foot = end.isHidden ? 0 : min(end.height(in: w), h - top)
        roof.frame = NSRect(x: 0, y: 0, width: w, height: Self.head)
        edge.frame = bounds
        bar.frame = NSRect(x: 0, y: 0, width: w, height: Self.head); line.frame = NSRect(x: 0, y: Self.head - 2, width: w, height: 2)
        let t = NSRect(x: state.many ? 2 : 0, y: top, width: w - (state.many ? 4 : 0), height: max(0, h - top - (stays ? 0 : foot) - (state.many ? 2 : 0)))
        let at = t.offsetBy(dx: 0, dy: -lift(t, foot))
        if term.frame != at { term.frame = at }
        wait.frame = t
        end.frame = NSRect(x: 0, y: h - foot, width: w, height: foot)
        down.frame = NSRect(x: w - 46, y: min(t.maxY, h - foot) - 44, width: 32, height: 32)
        tile.frame = NSRect(x: 8, y: 6, width: 22, height: 22); icon.frame = tile.frame; spin.frame = tile.frame.insetBy(dx: 3, dy: 3)
        var x = w - 6
        // In a narrow one the name comes before the buttons; they are in the menu of the right click too.
        for b in [shut, more, big] as [FormButton] {
            guard x - 26 > 90 || b === shut else { b.frame = .zero; continue }
            x -= 26
            b.frame = NSRect(x: x, y: 5, width: 26, height: 24)
        }
        name.frame = NSRect(x: 38, y: 8, width: max(0, (shut.isHidden ? w - 8 : x - 4) - 38), height: 17)
    }
}

/// Only a picture: clicks and drops go through it.
private final class TermPlan: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class TermStage: NSView {
    private let look: FormLook
    private(set) var panes: [TermPane] = []
    private var front = 0, big = false, moves = false
    private let plan = TermPlan()
    static let gap: CGFloat = 8

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        layer?.masksToBounds = true
        plan.isHidden = true
        addSubview(plan)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    var focused: TermPane? { panes.indices.contains(front) ? panes[front] : nil }

    /// `moves`: the screens glide to their places, rather than being there at once.
    func show(_ list: [TermPane], front: Int, big: Bool, moves: Bool) {
        for p in panes where !list.contains(where: { $0 === p }) { p.term.show(nil); p.removeFromSuperview() }
        let new = list.filter { p in !panes.contains { $0 === p } }
        self.front = front; self.big = big && list.count > 1
        panes = list
        for p in new { addSubview(p, positioned: .below, relativeTo: plan) }
        let was = moves ? Dictionary(uniqueKeysWithValues: list.filter { p in !new.contains { $0 === p } && !p.isHidden }.map { (ObjectIdentifier($0), TermMotion.seen($0)) }) : [:]
        place()
        for p in new { p.layoutSubtreeIfNeeded(); p.term.show(p.session) }
        guard moves else { return }
        for p in panes where !p.isHidden { p.layoutSubtreeIfNeeded(); TermMotion.glide(p, from: was[ObjectIdentifier(p)]) }
    }
    private(set) var spots: [NSRect] = []
    /// Several keep a little off the bar over them, as each has a bar of its own.
    private var area: NSRect { let top = panes.count > 1 ? Self.gap : 0; return NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top)) }
    private func place() {
        let b = area
        guard b.width > 0, b.height > 0 else { return }
        spots = TermTiling.frames(panes.count, in: b.size, gap: Self.gap).map { $0.offsetBy(dx: b.minX, dy: b.minY) }
        for (i, p) in panes.enumerated() {
            let hide = big && i != front
            if p.isHidden != hide { p.isHidden = hide; p.term.sight() }
            let f = big && i == front ? b : spots[i]
            if p.frame != f { p.frame = f }
        }
    }
    override func layout() { super.layout(); place() }

    // MARK: Dropping

    /// The place among the screens where one let go of here would go in.
    func opening(at p: NSPoint) -> Int? {
        guard bounds.contains(p) else { return nil }
        if panes.isEmpty { return 0 }
        let list = big ? [bounds] : spots
        guard let i = list.indices.min(by: { far(p, list[$0]) < far(p, list[$1]) }) else { return nil }
        return (big ? front : i) + (p.x > list[i].midX ? 1 : 0)
    }
    private func far(_ p: NSPoint, _ r: NSRect) -> CGFloat { max(r.minX - p.x, 0, p.x - r.maxX) + max(r.minY - p.y, 0, p.y - r.maxY) }

    /// How the screens will be divided when it is let go of here: `mine` are the ones held. nil takes the picture away.
    func foresee(_ list: [(id: String, name: String, mine: Bool)]?) {
        guard let list else {
            guard !plan.isHidden else { return }
            plan.isHidden = true; slots.values.forEach { $0.removeFromSuperview() }; slots = [:]
            return
        }
        guard plan.isHidden || list.map(\.id) != planned else { return }
        planned = list.map(\.id)
        plan.isHidden = false; plan.frame = bounds
        let b = area
        let places = TermTiling.frames(list.count, in: b.size, gap: Self.gap).map { $0.offsetBy(dx: b.minX, dy: b.minY) }
        for (id, v) in slots where !planned.contains(id) { v.removeFromSuperview(); slots[id] = nil }
        for (one, f) in zip(list, places) {
            let old = slots[one.id], was = old.map(TermMotion.seen), v = old ?? TermSlot(one.name, mine: one.mine, look)
            if old == nil { slots[one.id] = v; plan.addSubview(v) }
            v.frame = f; v.needsDisplay = true
            TermMotion.glide(v, from: was)
        }
    }
    private var planned: [String] = [], slots: [String: TermSlot] = [:]
}

/// One place in that picture. The one to come has the theme's own accent, the others stand back.
private final class TermSlot: NSView {
    private let name: String, mine: Bool, look: FormLook
    init(_ name: String, mine: Bool, _ look: FormLook) {
        self.name = name; self.mine = mine; self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = min(look.small, 8)
        layer?.backgroundColor = (mine ? look.accent : look.shade(0.06)).withAlphaComponent(mine ? 0.92 : 0.82).cgColor
        layer?.borderWidth = 1; layer?.borderColor = (mine ? look.accent : look.shade(0.3)).cgColor
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingMiddle; st.alignment = .center
        let t = NSAttributedString(string: name, attributes: [.font: look.font(mine ? 15 : 13, mine ? .semibold : .regular), .foregroundColor: mine ? look.onAccent : look.ink, .paragraphStyle: st])
        let h = t.size().height
        t.draw(in: NSRect(x: 10, y: ((bounds.height - h) / 2).rounded(), width: max(0, bounds.width - 20), height: h))
    }
}

/// What follows the pointer while something is dragged: its name, and what letting go would do.
final class TermGhost: NSView {
    private let look: FormLook, icon: String, name: String
    var says = "" { didSet { if says != oldValue { resize() } } }
    init(_ look: FormLook, icon: String, name: String) {
        self.look = look; self.icon = icon; self.name = name
        super.init(frame: .zero)
        wantsLayer = true
        let s = NSShadow(); s.shadowBlurRadius = 10; s.shadowOffset = NSSize(width: 0, height: -3); s.shadowColor = .black.withAlphaComponent(0.35)
        shadow = s
        resize()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private var words: NSAttributedString {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingMiddle
        return NSAttributedString(string: name, attributes: [.font: look.font(12.5, .semibold), .foregroundColor: look.ink, .paragraphStyle: p])
    }
    private var under: NSAttributedString { NSAttributedString(string: says, attributes: [.font: look.font(11.5), .foregroundColor: look.quiet]) }
    private func resize() {
        setFrameSize(NSSize(width: min(300, max(words.size().width + 46, under.size().width + 24, 110)).rounded(.up), height: says.isEmpty ? 30 : 48))
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 9), p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
        look.shade(look.dark ? 0.14 : 0.02).setFill(); p.fill(); look.edge.setStroke(); p.stroke()
        if let i = look.icon(icon, 11.5, look.ink) { i.draw(in: NSRect(x: 10, y: 15 - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
        let h = words.size().height
        words.draw(in: NSRect(x: 34, y: 15 - h / 2, width: bounds.width - 44, height: h))
        if !says.isEmpty { under.draw(at: NSPoint(x: 12, y: 26)) }
    }
}

extension NSWindow {
    /// After a press: true once the pointer has moved away with the button down, false when it was let go of first.
    func isDrag(_ down: NSEvent) -> Bool {
        while let e = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { return false }
            if hypot(e.locationInWindow.x - down.locationInWindow.x, e.locationInWindow.y - down.locationInWindow.y) > 5 { return true }
        }
        return false
    }
}
