import AppKit

// How commands are shown: subjects as tiles, and in each its commands as cards. In the Station it is a page; beside a terminal it is on a panel that slides in.

/// A subject of the library.
final class TermTile: NSButton {
    private let look: FormLook, icon: String, count: Int, run: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    static let height: CGFloat = 92

    init(_ name: String, icon: String, count: Int, _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.icon = icon; self.count = count; self.run = run
        super.init(frame: .zero)
        title = name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        setAccessibilityLabel(L("\(name), \(count) commands", "\(name), \(count) lệnh"))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { TermMotion.tap(self); run() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        look.card(bounds, lit: hovering || isHighlighted, focused: window?.firstResponder === self)
        let plate = NSRect(x: 12, y: 12, width: 32, height: 32), r = min(look.small, 8)
        FormLook.mix(look.accent, into: look.ground, 0.2).setFill()
        NSBezierPath(roundedRect: plate, xRadius: r, yRadius: r).fill()
        look.put(icon, 15, look.dark ? FormLook.mix(look.ink, into: look.accent, 0.25) : look.accent, in: plate)
        let n = look.words("\(count)", 12, .regular, look.quiet)
        n.draw(at: NSPoint(x: bounds.width - 14 - n.size().width, y: 20))
        look.words(title, 13.5, .semibold, look.ink).draw(in: NSRect(x: 12, y: 56, width: bounds.width - 24, height: 20))
    }
}

/// One command: what it is for, and under it the command as it is typed, with a mark where a name is still to come.
final class TermCard: NSButton {
    private let look: FormLook, code: String, asks: String, mark: String?, key: String?, run: () -> Void
    private var tools: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showTools() } }
    /// Without a name the command is all there is to show.
    private var isBare: Bool { title == code }
    static let height: CGFloat = 72, bareHeight: CGFloat = 48

    /// `mark`: a small sign after the name. `key`: the shortcut, where the tools come when pointed at.
    init(_ name: String, code: String, asks: String, mark: String?, key: String? = nil, says: String, tools: [(icon: String, name: String, run: () -> Void)], _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.code = code; self.asks = asks; self.mark = mark; self.key = key; self.run = run
        super.init(frame: .zero)
        title = name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        toolTip = code + (asks.isEmpty ? "" : "‹\(asks)›") + "\n" + says + (key.map { "  " + $0 } ?? "")
        setAccessibilityLabel([name, code + asks, says].joined(separator: ", "))
        setAccessibilityCustomActions(tools.map { t in NSAccessibilityCustomAction(name: t.name) { t.run(); return true } })
        self.tools = tools.map { t in
            let b = FormButton("", .link, look, icon: t.icon, run: t.run)
            b.toolTip = t.name; b.setAccessibilityLabel(t.name + ", " + name); b.isHidden = true
            addSubview(b)
            return b
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { TermMotion.tap(self); run() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; showToolsSoon(); scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; showToolsSoon(); return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    private func showTools() {
        let here = window?.firstResponder as? NSView
        let on = hovering || here === self || tools.contains { $0 === here }
        for b in tools { b.isHidden = !on }
        needsDisplay = true
    }
    /// After the keyboard has moved on.
    private func showToolsSoon() { DispatchQueue.main.async { [weak self] in self?.showTools() } }
    override func layout() { super.layout(); for (i, b) in tools.enumerated() { b.frame = NSRect(x: bounds.width - 36 - CGFloat(i) * 28, y: isBare ? 12 : 6, width: 28, height: 24) } }

    override func draw(_ dirtyRect: NSRect) {
        look.card(bounds, lit: hovering || isHighlighted, focused: window?.firstResponder === self)
        let shown = tools.first.map { !$0.isHidden } ?? false
        let short = key.map { look.words($0, 11, .medium, look.quiet) }, side = shown ? CGFloat(tools.count) * 28 : short.map { $0.size().width + 12 } ?? 0
        let strip = NSRect(x: 10, y: isBare ? 10 : 34, width: bounds.width - 20 - (isBare ? side : 0), height: 28), r = min(look.small, 6)
        let name = look.words(isBare ? "" : title, 13, .medium, look.ink), room = bounds.width - 24 - side - (mark == nil ? 0 : 20)
        let wide = min(name.size().width + 1, max(0, room))
        name.draw(in: NSRect(x: 12, y: 10, width: wide, height: 18))
        if let mark, !isBare { look.put(mark, 11, look.quiet, in: NSRect(x: 12 + wide + 5, y: 10, width: 14, height: 17)) }
        if !shown, let short { short.draw(at: NSPoint(x: bounds.width - 13 - short.size().width, y: ((isBare ? 24 : 19) - short.size().height / 2).rounded())) }
        look.well.setFill()
        NSBezierPath(roundedRect: strip, xRadius: r, yRadius: r).fill()
        func mono(_ s: String) -> NSAttributedString {
            let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
            return NSAttributedString(string: s, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), .foregroundColor: look.ink, .paragraphStyle: st])
        }
        let ask = look.words(asks, 11, .medium, look.ink), pill = asks.isEmpty ? 0 : min(ask.size().width + 14, strip.width * 0.5)
        let c = mono(code.trimmingCharacters(in: .whitespaces)), s = c.size(), long = min(s.width + 1, strip.width - 18 - (pill > 0 ? pill + 7 : 0))
        c.draw(in: NSRect(x: strip.minX + 9, y: (strip.midY - s.height / 2).rounded(), width: long, height: s.height))
        guard pill > 0 else { return }
        let p = NSRect(x: strip.minX + 9 + long + 7, y: strip.minY + 5, width: pill, height: 18), edge = NSBezierPath(roundedRect: p.insetBy(dx: 0.5, dy: 0.5), xRadius: min(look.small, 5), yRadius: min(look.small, 5))
        edge.setLineDash([3, 2], count: 2, phase: 0); look.edge.setStroke(); edge.stroke()
        ask.draw(in: NSRect(x: p.minX + 7, y: (p.midY - ask.size().height / 2).rounded(), width: p.width - 12, height: ask.size().height))
    }
}

extension FormLook {
    func words(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor) -> NSAttributedString {
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: s, attributes: [.font: font(size, weight), .foregroundColor: c, .paragraphStyle: st])
    }
    func put(_ name: String, _ size: CGFloat, _ c: NSColor, in r: NSRect) {
        guard let i = icon(name, size, c) else { return }
        i.draw(in: NSRect(x: r.midX - i.size.width / 2, y: r.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    /// Where a command is written: a little deeper than what is round it.
    var well: NSColor { dark ? Self.mix(.black.usingColorSpace(.sRGB)!, into: ground, 0.28) : shade(0.07) }
    func card(_ b: NSRect, lit: Bool, focused: Bool) {
        let r = min(small + 2, 10), p = NSBezierPath(roundedRect: b.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        shade(lit ? 0.11 : 0.05).setFill(); p.fill()
        (focused ? accent : shade(lit ? 0.3 : 0.13)).setStroke(); p.lineWidth = focused ? 2 : 1; p.stroke()
    }
}

/// The heading of a group that folds: the whole line is the button. Folded, it says how many are in it.
final class TermFoldHead: NSButton {
    private let look: FormLook, icon: String, count: Int, run: () -> Void
    let key: String, open: Bool
    private var hovering = false { didSet { needsDisplay = true } }
    static let height: CGFloat = 28

    init(_ name: String, icon: String, key: String, count: Int, open: Bool, _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.icon = icon; self.key = key; self.count = count; self.open = open; self.run = run
        super.init(frame: .zero)
        title = name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        toolTip = open ? L("Fold", "Gập lại") : L("Unfold", "Mở ra")
        setAccessibilityRole(.disclosureTriangle)
        setAccessibilityLabel(L("\(name), \(count) in it", "\(name), \(count) mục"))
        setAccessibilityExpanded(open); setAccessibilityValue(open ? 1 : 0)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    /// Return presses it (Space does by itself); the arrows close and open it as in any outline.
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 36, 76: performClick(nil)
        case 123 where open, 124 where !open: performClick(nil)
        default: super.keyDown(with: e)
        }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 7), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.shade(isHighlighted ? 0.12 : 0.07).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        look.put(open ? "chevron.down" : "chevron.right", 9, look.quiet, in: NSRect(x: 5, y: 0, width: 14, height: bounds.height))
        look.put(icon, 12, look.quiet, in: NSRect(x: 22, y: 0, width: 18, height: bounds.height))
        let n = look.words(open ? "" : "\(count)", 12, .regular, look.quiet), t = look.words(title, 13, .semibold, look.ink), h = t.size().height
        let wide = min(t.size().width + 1, max(0, bounds.width - 46 - n.size().width - 18))
        t.draw(in: NSRect(x: 46, y: ((bounds.height - h) / 2).rounded(), width: wide, height: h))
        if !open { n.draw(at: NSPoint(x: 46 + wide + 8, y: ((bounds.height - n.size().height) / 2).rounded())) }
    }

    /// `change` lays the same views, or new ones for the same things, out anew: they go to their places, and what was folded away comes in.
    static func fold(in list: NSView, _ change: () -> Void) {
        let old = Dictionary(list.subviews.compactMap { v in v.identifier.map { ($0, TermMotion.seen(v)) } }, uniquingKeysWith: { a, _ in a })
        let held = (list.window?.firstResponder as? TermFoldHead)?.key
        change()
        for v in list.subviews where v.layer != nil { if let id = v.identifier { TermMotion.glide(v, from: old[id], scales: false) } }
        if let held, let h = list.subviews.first(where: { ($0 as? TermFoldHead)?.key == held }) { list.window?.makeFirstResponder(h) }
    }
}

/// The person's commands or the library, with what was searched for.
final class TermDeck: NSView {
    var onCommand: (TermCommand) -> Void = { _ in }, onRecipe: (TermRecipe) -> Void = { _ in }
    var onKeep: (TermRecipe) -> Void = { _ in }, onEdit: (TermCommand) -> Void = { _ in }, onRemove: (TermCommand) -> Void = { _ in }
    private enum Block { case head(NSView), tiles([NSView]), cards([NSView], CGFloat) }
    private let look: FormLook, says: (mine: String, ready: String), scroll = NSScrollView(), list = TermList(), none = NSTextField(wrappingLabelWithString: "")
    private var blocks: [Block] = [], cards: [TermCard] = []
    private(set) var library = false, group: String?, words = ""
    private var saved: [TermCommand] = [], folds = TermFolds(), keys: [String: String] = [:]

    /// `says`: what a click does, with a command of the person's own and with a ready one.
    init(_ look: FormLook, says: (mine: String, ready: String)) {
        self.look = look; self.says = says
        super.init(frame: .zero)
        wantsLayer = true
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list; scroll.wantsLayer = true
        none.font = look.font(12.5); none.textColor = look.quiet; none.isSelectable = false
        addSubview(scroll); addSubview(none)
        fill()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func show(_ commands: [TermCommand]) { let list = TermCommand.inOrder(commands), now = TermFolds.saved(); if list != saved || now != folds { folds = now; saved = list; keys = Dictionary(uniqueKeysWithValues: saved.prefix(9).enumerated().map { ($1.id, TermKeys.command($0 + 1)) }); fill() } }
    func find(_ s: String) { let w = s.trimmingCharacters(in: .whitespaces); if w != words { words = w; fill(); scroll.contentView.scroll(to: .zero) } }
    func turn(library on: Bool) { if on != library || group != nil { go(on, nil, forward: on) } }
    /// Out of a subject. False when there is nowhere to go back to.
    func back() -> Bool {
        guard group != nil, words.isEmpty else { return false }
        go(true, nil, forward: false)
        return true
    }
    private func go(_ on: Bool, _ g: String?, forward: Bool) {
        library = on; group = g
        fill(); layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: .zero)
        TermMotion.push(scroll, forward: forward)
    }
    func pressFirst() { cards.first?.performClick(nil) }
    func focusFirst() { if let v = list.subviews.first(where: { $0 is TermCard || $0 is TermTile || $0 is TermFoldHead }) { window?.makeFirstResponder(v) } }

    private func fill() {
        list.subviews.forEach { $0.removeFromSuperview() }
        blocks = []; cards = []
        let mine = saved.filter { c in [c.name, c.text, c.group].contains { TermRecipe.found(words, in: $0) } }, searching = !words.isEmpty
        if searching || !library {
            if searching, !mine.isEmpty { head(TermShelf.commands.name, "star") }
            for g in Set(mine.map(\.group)).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                if !searching, !g.isEmpty {
                    let key = "commands/" + g, open = TermFolds.saved().isOpen(key)
                    let h = TermFoldHead(g, icon: open ? "folder" : "folder.fill", key: key, count: mine.count { $0.group == g }, open: open, look) { [weak self] in self?.fold(key) }
                    h.identifier = .init("head " + key)
                    blocks.append(.head(h)); list.addSubview(h)
                    if !open { continue }
                }
                put(mine.filter { $0.group == g && $0.name.isEmpty }.map(card), TermCard.bareHeight)
                put(mine.filter { $0.group == g && !$0.name.isEmpty }.map(card))
            }
        }
        if searching {
            for g in TermRecipe.groups(words) { head(g.name, TermRecipe.icon(g.name)); put(g.list.map(card)) }
        } else if library {
            let all = TermRecipe.groups()
            if let g = all.first(where: { $0.name == group }) {
                let b = FormButton(L("All subjects", "Mọi chủ đề"), .link, look, icon: "chevron.left") { [weak self] in _ = self?.back() }
                b.frame.size = b.intrinsicContentSize
                blocks.append(.head(b)); list.addSubview(b)
                head(g.name, TermRecipe.icon(g.name)); put(g.list.map(card))
            } else {
                let tiles = all.map { g in TermTile(g.name, icon: TermRecipe.icon(g.name), count: g.list.count, look) { [weak self] in self?.go(true, g.name, forward: true) } }
                blocks.append(.tiles(tiles)); tiles.forEach(list.addSubview)
            }
        }
        none.isHidden = !blocks.isEmpty
        none.stringValue = searching ? L("No command like that.", "Không có lệnh nào như vậy.") : L("Nothing saved yet. Add a command, or take some from the library with ☆.", "Chưa lưu lệnh nào. Thêm mới, hoặc bấm ☆ ở lệnh trong thư viện.")
        needsLayout = true
    }
    /// The Station and the drawer show the same folders; the other one follows when it is next filled.
    private func fold(_ key: String) {
        var f = TermFolds.saved(); f.turn(key); f.save(); folds = f
        TermFoldHead.fold(in: list) { fill(); layoutSubtreeIfNeeded() }
    }
    private func head(_ s: String, _ icon: String) {
        let t = NSTextField(labelWithString: s), i = NSImageView(image: look.icon(icon, 12, look.quiet) ?? NSImage())
        t.font = look.font(13, .semibold); t.textColor = look.ink; i.setAccessibilityElement(false)
        let h = NSStackView(views: [i, t]); h.spacing = 7
        h.frame.size = h.fittingSize
        blocks.append(.head(h)); list.addSubview(h)
    }
    private func put(_ some: [TermCard], _ height: CGFloat = TermCard.height) { guard !some.isEmpty else { return }; blocks.append(.cards(some, height)); cards += some; some.forEach(list.addSubview) }
    private func card(_ c: TermCommand) -> TermCard {
        let card = TermCard(c.title, code: c.text, asks: c.text.hasSuffix(" ") ? "…" : "", mark: c.runs ? "play.fill" : nil, key: keys[c.id], says: c.runs ? L("Runs at once", "Chạy ngay") : says.mine,
                 tools: [("trash", L("Remove…", "Xoá…"), { [weak self] in self?.onRemove(c) }), ("pencil", L("Edit…", "Sửa…"), { [weak self] in self?.onEdit(c) })], look) { [weak self] in self?.onCommand(c) }
        card.identifier = .init("card " + c.id)
        return card
    }
    private func card(_ r: TermRecipe) -> TermCard {
        let kept = saved.contains { $0.text == r.text }
        return TermCard(r.name, code: r.text, asks: r.asks, mark: r.changes ? "exclamationmark.triangle" : kept ? "star.fill" : nil,
                        says: (r.changes ? L("Changes something on that machine", "Lệnh này có thay đổi trên máy đó") + ". " : "") + says.ready,
                        tools: kept ? [] : [("star", L("Save to my commands…", "Lưu vào lệnh của tôi…"), { [weak self] in self?.onKeep(r) })], look) { [weak self] in self?.onRecipe(r) }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        none.frame = NSRect(x: 4, y: 10, width: bounds.width - 8, height: 60)
        let w = bounds.width, gap: CGFloat = 8
        var y: CGFloat = 0
        func grid(_ v: [NSView], least: CGFloat, height: CGFloat) {
            let n = max(1, Int((w + gap) / (least + gap))), each = ((w - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
            for (i, x) in v.enumerated() { x.frame = NSRect(x: CGFloat(i % n) * (each + gap), y: y + CGFloat(i / n) * (height + gap), width: each, height: height) }
            y += CGFloat((v.count + n - 1) / n) * (height + gap)
        }
        for b in blocks {
            switch b {
            case .head(let v as TermFoldHead): y += y == 0 ? 0 : 4; v.frame = NSRect(x: 0, y: y, width: w, height: TermFoldHead.height); y += TermFoldHead.height + 6
            case .head(let v): y += y == 0 ? 0 : 8; v.setFrameOrigin(NSPoint(x: v is FormButton ? 0 : 4, y: y)); y += max(24, v.frame.height) + 4
            case .tiles(let v): grid(v, least: 136, height: TermTile.height)
            case .cards(let v, let h): grid(v, least: 270, height: h)
            }
        }
        list.frame = NSRect(x: 0, y: 0, width: w, height: y + 8)
    }
}

/// Two pages to go between, with a thumb that slides to the one that shows.
final class TermSwitch: NSView {
    private let thumb = NSView(), names: [String]
    private var parts: [FormButton] = []
    private(set) var at = 0
    init(_ names: [String], _ look: FormLook, run: @escaping (Int) -> Void) {
        self.names = names
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.well.cgColor; layer?.cornerRadius = min(look.small, 8)
        thumb.wantsLayer = true
        thumb.layer?.backgroundColor = look.shade(look.dark ? 0.2 : 0.02).cgColor; thumb.layer?.cornerRadius = min(look.small, 6)
        thumb.layer?.borderWidth = 1; thumb.layer?.borderColor = look.shade(0.2).cgColor
        addSubview(thumb)
        parts = names.enumerated().map { i, n in
            let b = FormButton(n, .link, look) { run(i) }
            b.setAccessibilityRole(.radioButton)
            addSubview(b)
            return b
        }
        pick(0)
    }
    required init?(coder: NSCoder) { nil }
    func pick(_ i: Int) {
        at = i
        for (k, p) in parts.enumerated() { p.setAccessibilityValue(k == i ? 1 : 0) }
        let was = TermMotion.seen(thumb)
        needsLayout = true; layoutSubtreeIfNeeded()
        TermMotion.glide(thumb, from: was, scales: false)
    }
    override func layout() {
        super.layout()
        let w = bounds.width / CGFloat(parts.count)
        for (i, p) in parts.enumerated() { p.frame = NSRect(x: CGFloat(i) * w + 2, y: 2, width: w - 4, height: bounds.height - 4) }
        thumb.frame = parts[at].frame
    }
}

/// The commands of a terminal: a drawer out of the page's right edge, as tall as the page, and in again once a command is taken.
final class TermCommands: NSView, NSTextFieldDelegate {
    var onCommand: (TermCommand) -> Void = { _ in }, onAdd: () -> Void = {}, onShut: () -> Void = {}
    let deck: TermDeck
    private let look: FormLook, filter = NSTextField(), box: FormBox
    private var pages: TermSwitch!, add: FormButton!, shut: FormButton!, chosen = false
    static let width: CGFloat = 340
    var corner: CGFloat = 0 { didSet { layer?.cornerRadius = corner } }
    var paneCorner: CGFloat { min(look.small, 8) }

    init(_ look: FormLook) {
        self.look = look
        box = FormBox(filter, look)
        let types = L("Types it; you press Return", "Gõ sẵn, bạn nhấn Return")
        deck = TermDeck(look, says: (types, types))
        super.init(frame: .zero)
        look.frame(self)
        layer?.masksToBounds = false
        // One with the page on three sides; only the side towards the terminal is an edge, with its shadow on it.
        layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = look.dark ? 0.5 : 0.22; layer?.shadowRadius = 22; layer?.shadowOffset = CGSize(width: -4, height: 0)
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink
        filter.cell?.isScrollable = true; filter.cell?.wraps = false; filter.cell?.usesSingleLineMode = true
        filter.placeholderAttributedString = NSAttributedString(string: L("Find a command, e.g. docker", "Tìm lệnh, VD: docker"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(L("Find a command", "Tìm lệnh"))
        filter.delegate = self
        pages = TermSwitch([L("Mine", "Của tôi"), L("Library", "Thư viện")], look) { [weak self] in self?.chosen = true; self?.turn($0 == 1) }
        add = FormButton("", .link, look, icon: "plus") { [weak self] in self?.onAdd() }
        add.toolTip = L("Save a command", "Lưu một lệnh"); add.setAccessibilityLabel(add.toolTip)
        shut = FormButton("", .link, look, icon: "xmark") { [weak self] in self?.onShut() }
        shut.toolTip = L("Close", "Đóng") + "  esc"; shut.setAccessibilityLabel(L("Close", "Đóng"))
        deck.onCommand = { [weak self] in self?.onCommand($0) }
        deck.onRecipe = { [weak self] in self?.onCommand($0.command) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(L("Commands", "Lệnh"))
        for v in [pages, add, shut, box, deck] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}   // not through to the terminal under it

    /// The library first, as long as nothing is saved and the person has not chosen.
    func show(_ kept: [TermCommand]) { deck.show(kept); if !chosen, deck.group == nil { turn(kept.isEmpty) } }
    private func turn(_ library: Bool) {
        filter.stringValue = ""; deck.find("")
        deck.turn(library: library)
        if pages.at != (library ? 1 : 0) { pages.pick(library ? 1 : 0) }
    }
    func focus() { window?.makeFirstResponder(filter); box.focused = true }
    func controlTextDidChange(_ n: Notification) { deck.find(filter.stringValue) }
    func controlTextDidEndEditing(_ n: Notification) { box.focused = false }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)): escape()
        case #selector(NSResponder.insertNewline(_:)): if !deck.words.isEmpty { deck.pressFirst() }
        case #selector(NSResponder.moveDown(_:)): deck.focusFirst()
        default: return false
        }
        return true
    }
    /// One step back: the words, the subject, and then the panel.
    private func escape() {
        if !filter.stringValue.isEmpty { filter.stringValue = ""; deck.find("") } else if !deck.back() { onShut() }
    }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { escape() } else { super.keyDown(with: e) } }

    override func layout() {
        super.layout()
        let w = bounds.width, m: CGFloat = 14
        pages.frame = NSRect(x: m, y: m, width: min(200, w - m * 2 - 68), height: 30)
        shut.frame = NSRect(x: w - m - 26, y: m + 2, width: 26, height: 26)
        add.frame = NSRect(x: w - m - 58, y: m + 2, width: 26, height: 26)
        box.frame = NSRect(x: m, y: m + 42, width: w - m * 2, height: 34)
        deck.frame = NSRect(x: m, y: m + 90, width: w - m * 2, height: max(0, bounds.height - m - 90 - 4))
        layer?.shadowPath = CGPath(rect: bounds, transform: nil)
    }
}
