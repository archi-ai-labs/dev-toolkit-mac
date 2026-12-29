import AppKit

// How commands are shown: the person's own in their folders, at the Station and on the panel; the library by subject, on the panel only (TermPanel).

/// A subject of the library: a line of a list, all of it the button.
final class TermTile: NSButton {
    private let look: FormLook, icon: String, count: Int, run: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    static let height: CGFloat = 44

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
        let r = min(look.small, 8), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.shade(isHighlighted ? 0.13 : 0.08).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        let plate = NSRect(x: 8, y: 7, width: 30, height: 30)
        FormLook.mix(look.accent, into: look.ground, 0.2).setFill()
        NSBezierPath(roundedRect: plate, xRadius: r, yRadius: r).fill()
        look.put(icon, 15, look.dark ? FormLook.mix(look.ink, into: look.accent, 0.25) : look.accent, in: plate)
        let n = look.words("\(count)", 12, .regular, look.quiet)
        look.put("chevron.right", 10, look.quiet, in: NSRect(x: bounds.width - 24, y: 0, width: 16, height: bounds.height))
        let x = bounds.width - 30 - n.size().width, t = look.words(title, 13.5, .medium, look.ink), h = t.size().height
        n.draw(at: NSPoint(x: x, y: ((bounds.height - n.size().height) / 2).rounded()))
        t.draw(in: NSRect(x: 48, y: ((bounds.height - h) / 2).rounded(), width: max(0, x - 56), height: h))
    }
}

/// One command: what it is for, and under it the command as it is typed, with a mark where a name is still to come.
final class TermCard: NSButton {
    private let look: FormLook, code: String, asks: String, mark: String?, under: String?, run: () -> Void
    private let offers: [(icon: String, name: String, run: () -> Void)]
    /// Made when they are first wanted: a long list has many lines, and only one is pointed at.
    private var tools: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showTools() } }
    /// Without a name the command is all there is to show.
    private var isBare: Bool { title == code && under == nil }
    static let height: CGFloat = 42, bareHeight: CGFloat = 30

    /// `mark`: a small sign after the name. `under`: the command comes first, and this below it.
    init(_ name: String, code: String, asks: String, mark: String?, says: String, under: String? = nil, tools: [(icon: String, name: String, run: () -> Void)], _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.code = code; self.asks = asks; self.mark = mark; self.under = under; self.run = run; offers = tools
        super.init(frame: .zero)
        title = name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        toolTip = code + (asks.isEmpty ? "" : "‹\(asks)›") + "\n" + says
        setAccessibilityLabel([name, under ?? code + asks, says].joined(separator: ", "))
        setAccessibilityCustomActions(tools.map { t in NSAccessibilityCustomAction(name: t.name) { t.run(); return true } })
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
        if on, tools.isEmpty, !offers.isEmpty {
            tools = offers.map { t in
                let b = FormButton("", .link, look, icon: t.icon, run: t.run)
                b.toolTip = t.name; b.setAccessibilityLabel(t.name + ", " + title)
                addSubview(b)
                return b
            }
            needsLayout = true
        }
        for b in tools { b.isHidden = !on }
        needsDisplay = true
    }
    /// After the keyboard has moved on.
    private func showToolsSoon() { DispatchQueue.main.async { [weak self] in self?.showTools() } }
    override func layout() { super.layout(); for (i, b) in tools.enumerated() { b.frame = NSRect(x: bounds.width - 36 - CGFloat(i) * 28, y: ((bounds.height - 24) / 2).rounded(), width: 28, height: 24) } }

    /// The name with the command under it, on no ground of its own until it is pointed at: a list, not a wall of boxes.
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 7), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r), focused = window?.firstResponder === self
        if hovering || isHighlighted { look.shade(isHighlighted ? 0.13 : 0.08).setFill(); box.fill() }
        if focused { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        let side = tools.first.map { !$0.isHidden } ?? false ? CGFloat(tools.count) * 28 : 0, room = bounds.width - 22 - side
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
        if !isBare {
            let name = under == nil ? look.words(title, 13, .medium, look.ink) : NSAttributedString(string: code, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: look.ink, .paragraphStyle: st]), wide = min(name.size().width + 1, max(0, room - (mark == nil ? 0 : 20)))
            name.draw(in: NSRect(x: 11, y: 4, width: wide, height: 18))
            if let mark { look.put(mark, 10, look.quiet, in: NSRect(x: 11 + wide + 5, y: 4, width: 14, height: 17)) }
        }
        if let under { return look.words(under, 11.5, .regular, look.quiet).draw(in: NSRect(x: 11, y: 22, width: room, height: 16)) }
        let mid: CGFloat = isBare ? bounds.midY : 30
        let c = NSAttributedString(string: code.trimmingCharacters(in: .whitespaces), attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), .foregroundColor: isBare ? look.ink : look.quiet, .paragraphStyle: st]), s = c.size()
        let ask = look.words(asks, 10.5, .medium, look.quiet), pill = asks.isEmpty ? 0 : min(ask.size().width + 12, room * 0.5), long = min(s.width + 1, room - (pill > 0 ? pill + 6 : 0))
        c.draw(in: NSRect(x: 11, y: (mid - s.height / 2).rounded(), width: long, height: s.height))
        guard pill > 0 else { return }
        let p = NSRect(x: 11 + long + 6, y: mid - 7.5, width: pill, height: 15), edge = NSBezierPath(roundedRect: p.insetBy(dx: 0.5, dy: 0.5), xRadius: min(look.small, 4), yRadius: min(look.small, 4))
        edge.setLineDash([3, 2], count: 2, phase: 0); look.edge.setStroke(); edge.stroke()
        ask.draw(in: NSRect(x: p.minX + 6, y: (p.midY - ask.size().height / 2).rounded(), width: p.width - 10, height: ask.size().height))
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
}

/// The heading of a group that folds: the whole line is the button, its name on the left, how many are in it and an arrow on the right.
final class TermFoldHead: NSButton {
    private let look: FormLook, says: String, run: () -> Void
    let key: String, open: Bool
    private var hovering = false { didSet { needsDisplay = true } }
    static let height: CGFloat = 34

    /// `says`: how many, e.g. "3 commands".
    init(_ name: String, key: String, says: String, open: Bool, _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.key = key; self.says = says; self.open = open; self.run = run
        super.init(frame: .zero)
        title = name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        toolTip = open ? L("Fold", "Gập lại") : L("Unfold", "Mở ra")
        setAccessibilityRole(.disclosureTriangle)
        setAccessibilityLabel(name + ", " + says)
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
        look.put(open ? "chevron.down" : "chevron.right", 10, look.quiet, in: NSRect(x: bounds.width - 24, y: 0, width: 16, height: bounds.height))
        let n = look.words(says, 12, .regular, look.quiet), t = look.words(title, 13, .semibold, look.ink), h = t.size().height
        let x = bounds.width - 30 - n.size().width
        n.draw(at: NSPoint(x: x, y: ((bounds.height - n.size().height) / 2).rounded()))
        t.draw(in: NSRect(x: 9, y: ((bounds.height - h) / 2).rounded(), width: max(0, x - 18), height: h))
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

/// The person's commands, or the library; one or the other for good.
final class TermDeck: NSView {
    var onCommand: (TermCommand) -> Void = { _ in }, onRecipe: (TermRecipe) -> Void = { _ in }
    var onKeep: (TermRecipe) -> Void = { _ in }, onEdit: (TermCommand) -> Void = { _ in }, onRemove: (TermCommand) -> Void = { _ in }
    /// The library has some of what was searched for among the person's own: to it, with the same words.
    var onLibrary: (String) -> Void = { _ in }
    /// What a click does.
    var says: String { didSet { if says != oldValue { fill() } } }
    private enum Block { case head(NSView), tiles([NSView]), cards([NSView], CGFloat, CGFloat) }
    private let look: FormLook, library: Bool, aside: Bool, scroll = NSScrollView(), list = TermList(), none = NSTextField(wrappingLabelWithString: "")
    private var blocks: [Block] = [], cards: [TermCard] = []
    private(set) var group: String?, words = ""
    private var saved: [TermCommand] = [], folds = TermFolds()

    /// `aside`: on the panel.
    init(_ look: FormLook, says: String, library: Bool = false, aside: Bool = false) {
        self.look = look; self.says = says; self.library = library; self.aside = aside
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

    func show(_ commands: [TermCommand]) { let list = TermCommand.inOrder(commands), now = TermFolds.saved(); if list != saved || now != folds { folds = now; saved = list; fill() } }
    func sorted() { fill(); TermMotion.turn(scroll) }
    func find(_ s: String) { let w = s.trimmingCharacters(in: .whitespaces); if w != words { words = w; fill(); scroll.contentView.scroll(to: .zero) } }
    /// At the subjects again, whatever it was left at.
    func start() { if group != nil { group = nil; fill(); scroll.contentView.scroll(to: .zero) } }
    /// As another one was: the same page, drawn anew.
    func follow(_ other: TermDeck) { group = other.group; words = other.words; fill() }
    /// Out of a subject. False when there is nowhere to go back to.
    func back() -> Bool {
        guard group != nil, words.isEmpty else { return false }
        go(nil, forward: false)
        return true
    }
    private func go(_ g: String?, forward: Bool) {
        let held = window?.firstResponder is TermTile || (window?.firstResponder as? NSView)?.isDescendant(of: list) == true
        group = g
        fill(); layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: .zero)
        if held { focusFirst() }
        TermMotion.push(scroll, forward: forward)
    }
    func pressFirst() { if let c = cards.first { c.performClick(nil) } else { link?.performClick(nil) } }
    func focusFirst() { if let v = list.subviews.first(where: { $0 is TermCard || $0 is TermTile || $0 is TermFoldHead }) ?? link { window?.makeFirstResponder(v) } }

    /// On the panel nothing is drawn up until the panel is opened.
    var isLive = false { didSet { if isLive, stale { fill() } } }
    private var stale = false, link: FormButton?
    private func fill() {
        guard !aside || isLive else { stale = true; return }
        stale = false
        list.subviews.forEach { $0.removeFromSuperview() }
        blocks = []; cards = []; link = nil
        let mine = saved.filter { c in [c.name, c.text, c.group].contains { TermRecipe.found(words, in: $0) } }, searching = !words.isEmpty
        if !library {
            let newest = aside && TermAside.newestFirst
            func order(_ l: [TermCommand]) -> [TermCommand] { newest ? l.reversed() : l.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
            for g in Set(mine.map(\.group)).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                if !searching, !g.isEmpty {
                    let key = "commands/" + g, open = TermFolds.saved().isOpen(key)
                    let h = TermFoldHead(g, key: key, says: Self.count(mine.count { $0.group == g }), open: open, look) { [weak self] in self?.fold(key) }
                    h.identifier = .init("head " + key)
                    blocks.append(.head(h)); list.addSubview(h)
                    if !open { continue }
                }
                put(order(mine.filter { $0.group == g && $0.name.isEmpty }).map(card), TermCard.bareHeight, inset: g.isEmpty || searching ? 0 : 12)
                put(order(mine.filter { $0.group == g && !$0.name.isEmpty }).map(card), inset: g.isEmpty || searching ? 0 : 12)
            }
        }
        let nothing = library ? searching && TermRecipe.groups(words).isEmpty : mine.isEmpty
        if searching, !library {
            let n = TermRecipe.groups(words).reduce(0) { $0 + $1.list.count }
            if n > 0 {
                let b = FormButton(L("\(n) in the library", "\(n) lệnh trong Thư viện"), .link, look, icon: "books.vertical") { [weak self] in if let self { self.onLibrary(self.words) } }
                b.frame.size = b.intrinsicContentSize
                blocks.append(.head(b)); list.addSubview(b); link = b
            }
        } else if searching {
            for g in TermRecipe.groups(words) { head(g.name, TermRecipe.icon(g.name)); put(g.list.map(card)) }
        } else if library {
            let all = TermRecipe.groups()
            if let g = all.first(where: { $0.name == group }) {
                let b = FormButton(L("All subjects", "Mọi chủ đề"), .link, look, icon: "chevron.left") { [weak self] in _ = self?.back() }
                b.frame.size = b.intrinsicContentSize
                blocks.append(.head(b)); list.addSubview(b)
                head(g.name, TermRecipe.icon(g.name)); put(g.list.map(card))
            } else {
                let tiles = all.map { g in TermTile(g.name, icon: TermRecipe.icon(g.name), count: g.list.count, look) { [weak self] in self?.go(g.name, forward: true) } }
                blocks.append(.tiles(tiles)); tiles.forEach(list.addSubview)
            }
        }
        none.isHidden = !nothing
        none.stringValue = searching ? L("No command like that.", "Không có lệnh nào như vậy.") :
            L("Nothing saved yet. Add a command, or save one from the history or the library.", "Chưa lưu lệnh nào. Thêm lệnh mới, hoặc lưu từ lịch sử hay thư viện.")
        needsLayout = true
    }
    private static func count(_ n: Int) -> String { L(n == 1 ? "1 command" : "\(n) commands", "\(n) lệnh") }
    /// The Station and the panel show the same folders; the other one follows when it is next filled.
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
    private func put(_ some: [TermCard], _ height: CGFloat = TermCard.height, inset: CGFloat = 0) { guard !some.isEmpty else { return }; blocks.append(.cards(some, height, inset)); cards += some; some.forEach(list.addSubview) }
    private func card(_ c: TermCommand) -> TermCard {
        let card = TermCard(c.title, code: c.text, asks: c.text.hasSuffix(" ") ? "…" : "", mark: c.runs ? "play.fill" : nil, says: c.runs ? L("Runs at once", "Chạy ngay") : says,
                 tools: [("trash", L("Remove…", "Xoá…"), { [weak self] in self?.onRemove(c) }), ("pencil", L("Edit…", "Sửa…"), { [weak self] in self?.onEdit(c) })], look) { [weak self] in self?.onCommand(c) }
        card.identifier = .init("card " + c.id)
        return card
    }
    private func card(_ r: TermRecipe) -> TermCard {
        let kept = saved.contains { $0.text == r.text }
        return TermCard(r.name, code: r.text, asks: r.asks, mark: r.changes ? "exclamationmark.triangle" : kept ? "star.fill" : nil,
                        says: (r.changes ? L("Changes something on that machine", "Lệnh này có thay đổi trên máy đó") + ". " : "") + says,
                        tools: kept ? [] : [("star", L("Save to my commands…", "Lưu vào lệnh của tôi…"), { [weak self] in self?.onKeep(r) })], look) { [weak self] in self?.onRecipe(r) }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        none.frame = NSRect(x: 10, y: 8, width: max(0, bounds.width - 20), height: none.isHidden ? 0 : none.sizeThatFits(NSSize(width: max(0, bounds.width - 20), height: 400)).height)
        let w = bounds.width, gap: CGFloat = 8
        var y: CGFloat = none.isHidden ? 0 : none.frame.maxY
        /// `inset`: what is in a folder stands a little in from its heading. `down`: between two lines.
        func grid(_ v: [NSView], least: CGFloat, height: CGFloat, inset: CGFloat = 0, down: CGFloat) {
            let w = w - inset, n = max(1, Int((w + gap) / (least + gap))), each = ((w - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
            for (i, x) in v.enumerated() { x.frame = NSRect(x: inset + CGFloat(i % n) * (each + gap), y: y + CGFloat(i / n) * (height + down), width: each, height: height) }
            y += CGFloat((v.count + n - 1) / n) * (height + down)
        }
        for b in blocks {
            switch b {
            case .head(let v as TermFoldHead): v.frame = NSRect(x: 0, y: y, width: w, height: TermFoldHead.height); y += TermFoldHead.height + 2
            case .head(let v): y += y == 0 ? 0 : 14; v.setFrameOrigin(NSPoint(x: v is FormButton ? 0 : 9, y: y)); y += max(24, v.frame.height) + 4
            case .tiles(let v): grid(v, least: 240, height: TermTile.height, down: 2)
            case .cards(let v, let h, let x): grid(v, least: 270, height: h, inset: x, down: 2)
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
    func name(_ i: Int, _ s: String) { if parts[i].title != s { parts[i].title = s; parts[i].setAccessibilityLabel(s); parts[i].needsDisplay = true } }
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
