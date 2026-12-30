import AppKit

/// A group of servers: its name, and which of them open together. The same form makes one and changes one.
final class TermGroupForm: TermForm {
    private var group: TermGroup
    private let all: [TermSession.Kind], others: [TermGroup], put: (TermGroup) -> String?
    private var called: TermNameRow!, list: TermTickList!, over = false

    /// `keep` saves it, and answers with what went wrong.
    init(_ look: FormLook, _ old: TermGroup, new: Bool, all: [TermSession.Kind], others: [TermGroup], keep: @escaping (TermGroup) -> String?) {
        group = old; self.all = all; self.others = others; put = keep
        super.init(look, new ? L("New server group", "Nhóm server mới") : L("Edit server group", "Sửa nhóm server"))
        called = TermNameRow(look, field(L("Group name", "Tên nhóm"), old.name, example: L("e.g. Shop servers", "VD: Cụm bán hàng"), needed: true))
        called.onPick = { [weak self] in self?.draw() }
        // Those that are in it first, as they were when the form opened: nothing moves while one ticks.
        let gone = old.missing(from: all)
        let inside = gone + all.map(\.id).filter(old.places.contains), order = inside + all.map(\.id).filter { !inside.contains($0) }
        list = TermTickList(look, order.map { id in
            let k = all.first { $0.id == id }, n = old.places.count { $0 == id }
            var about = ""
            if case .saved(let s)? = k { about = s.place } else if case .server? = k { about = "~/.ssh/config" }
            let r = TermTickRow(id, k.map { $0.server ?? L("This Mac", "Máy này") } ?? old.name(ofMissing: id), detail: k == nil ? L("Not there any more", "Không còn nữa") : about,
                                short: k == nil ? L("Gone", "Không còn") : n > 1 ? L("\(n) screens", "\(n) màn") : "", warns: k == nil, look) { [weak self] in self?.turn(id) }
            r.onReturn = { [weak self] in self?.go() }
            return r
        })
        list.onLeave = { [weak self] in self?.called.field.focus() }
        list.words.delegate = self
        lay([called, list], stops: [called.field.input] + called.lines + [list.words] + list.rows)
    }
    required init?(coder: NSCoder) { nil }
    override var stamp: [String] { super.stamp + group.places }
    override func follow(_ old: TermForm) {
        if let o = old as? TermGroupForm { group.places = o.group.places; list.words.stringValue = o.list.words.stringValue; list.find() }
        super.follow(old)
    }
    override func stop() { called.namer.stop() }

    private func turn(_ id: String) {
        over = !group.turn(id)
        list.reach(id)
        draw()
    }
    override func controlTextDidChange(_ n: Notification) { if n.object as? NSTextField === list.words { list.find() } else { super.controlTextDidChange(n) } }
    func controlTextDidEndEditing(_ n: Notification) { if n.object as? NSTextField === list.words { list.box.focused = false } }
    func controlTextDidBeginEditing(_ n: Notification) { if n.object as? NSTextField === list.words { list.box.focused = true } }
    override func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        guard c === list.words else { return super.control(c, textView: textView, doCommandBy: s) }
        let blank = list.words.stringValue.isEmpty
        switch s {
        case #selector(NSResponder.moveDown(_:)): list.enter()
        // Return ticks the one that was looked for, and the next can be typed.
        case #selector(NSResponder.insertNewline(_:)) where !blank: if let r = list.found.first { turn(r.id); textView.selectAll(nil) } else { NSSound.beep() }
        case #selector(NSResponder.cancelOperation(_:)) where !blank: list.words.stringValue = ""; list.find()
        default: return super.control(c, textView: textView, doCommandBy: s)
        }
        return true
    }

    private func read() -> TermGroup { var g = group; g.name = called.value; return g.tidied }
    override func draw() {
        for r in list.rows { r.on = group.places.contains(r.id) }
        called.namer.set(TermNaming.group(group.places.compactMap { id in all.first { $0.id == id }.map { $0.server ?? L("This Mac", "Máy này") } }, taken: others.filter { $0.id != group.id }.map(\.name)))
        called.draw()
        let n = group.places.count, p = read().problem(among: others)
        save.dimmed = p != nil
        // What is still missing is said once Save was pressed; what was typed wrong, at once.
        let few = p == .few || p == .many, mine = !few && (pressed || p == .taken || p == .name) ? p.map(Self.words) : nil
        called.field.wrong = mine != nil; called.field.input.setAccessibilityHelp(mine)
        called.say(mine); called.draw()
        if over { list.say(Self.words(.many), warns: true) }
        else if n < TermGroup.fewest { list.say(L("Pick two or more", "Chọn từ \(TermGroup.fewest) server trở lên"), warns: pressed) }
        else { list.say(L("\(n) picked", "Đã chọn \(n)"), warns: false) }
    }
    static func words(_ p: TermGroup.Problem) -> String {
        switch p {
        case .noName: L("The name is missing.", "Còn thiếu tên nhóm.")
        case .name: L("The name is too long.", "Tên nhóm quá dài.")
        case .taken: L("There is a group with this name already.", "Đã có nhóm tên này.")
        case .few: L("Pick at least \(TermGroup.fewest) servers.", "Hãy chọn ít nhất \(TermGroup.fewest) server.")
        case .many: L("A tab holds \(TermTiling.most) screens at most.", "Một tab chứa tối đa \(TermTiling.most) màn.")
        }
    }
    override func go() { over = false; super.go() }
    override func wrong() -> NSView? {
        guard let p = read().problem(among: others) else { return nil }
        return p == .few || p == .many ? list.found.first ?? list.words : called.field
    }
    override func keep() -> String? { put(read()) }
}

/// The servers to tick: how many are picked, a field to find one where there are many, and the lines, which scroll by themselves.
final class TermTickList: NSView, TermPart {
    let rows: [TermTickRow], words = NSTextField(), box: FormBox
    /// Up from the first line, where there is no field to find one.
    var onLeave: () -> Void = {}
    /// What it may take, when that is less than all of it.
    var room: CGFloat?
    /// With less than this it does not scroll by itself.
    static let least: CGFloat = 170
    private let count = NSTextField(labelWithString: ""), none = NSTextField(labelWithString: L("No server by that name.", "Không có server nào tên như vậy.")), look: FormLook
    private let scroll = NSScrollView(), list = TermList()
    /// More servers than this and there is a field to find one.
    private static let few = 8, high: CGFloat = 34
    private var seeks: Bool { rows.count > Self.few }

    init(_ look: FormLook, _ rows: [TermTickRow]) {
        self.look = look; self.rows = rows
        var soft = look; soft.edge = look.rim
        box = FormBox(words, soft)
        super.init(frame: .zero)
        words.isBordered = false; words.drawsBackground = false; words.focusRingType = .none
        words.font = look.font(13); words.textColor = look.ink
        words.cell?.isScrollable = true; words.cell?.wraps = false; words.cell?.usesSingleLineMode = true
        let find = L("Find a server, e.g. web", "Tìm server, VD: web")
        words.placeholderAttributedString = NSAttributedString(string: find, attributes: [.font: look.font(13), .foregroundColor: look.quiet]); words.setAccessibilityLabel(find)
        for t in [count, none] { t.font = look.font(12); t.textColor = look.quiet }
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        list.setAccessibilityElement(true); list.setAccessibilityRole(.group); list.setAccessibilityLabel(L("Servers in the group", "Server trong nhóm"))
        for r in rows { r.onStep = { [weak self, weak r] n in if let r { self?.step(from: r, by: n) } }; list.addSubview(r) }
        box.isHidden = !seeks
        for v in [count, box, scroll, none] as [NSView] { addSubview(v) }
        find_()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    var found: [TermTickRow] { rows.filter { !$0.isHidden } }
    func find() { find_(); list.scroll(.zero); superview?.superview?.needsLayout = true }
    private func find_() {
        let w = words.stringValue.trimmingCharacters(in: .whitespaces)
        for r in rows { r.isHidden = !TermRecipe.found(w, in: r.title) }
        none.isHidden = !found.isEmpty
        stop(at: found.first)
        place(bounds.width)
    }
    func say(_ s: String, warns: Bool) { count.stringValue = s; count.textColor = warns ? look.warn : look.quiet }
    /// Tab comes to one line of the list; the arrows go on from there.
    private func stop(at r: TermTickRow?) { for x in rows { x.isStop = x === r } }
    func reach(_ id: String) { if let r = rows.first(where: { $0.id == id }) { stop(at: r) } }
    func enter() { if let r = found.first { stop(at: r); window?.makeFirstResponder(r) } }
    private func step(from r: TermTickRow, by n: Int) {
        let f = found
        guard let i = f.firstIndex(where: { $0 === r }) else { return }
        if i + n < 0 { if seeks { window?.makeFirstResponder(words) } else { onLeave() }; return }
        guard f.indices.contains(i + n) else { return }
        stop(at: f[i + n]); window?.makeFirstResponder(f[i + n])
    }

    private func place(_ w: CGFloat) {
        var y: CGFloat = 0
        for r in rows where !r.isHidden { r.frame = NSRect(x: 0, y: y, width: w, height: Self.high); y += Self.high }
        list.frame = NSRect(x: 0, y: 0, width: w, height: y)
    }
    func lay(_ w: CGFloat) -> CGFloat {
        count.frame = NSRect(x: TermField.inset - 2, y: 0, width: w - TermField.inset, height: 18)
        box.frame = NSRect(x: 0, y: 24, width: w, height: 34)
        let top: CGFloat = seeks ? 64 : 24
        place(w)
        none.frame = NSRect(x: TermField.inset - 2, y: top + 8, width: w - TermField.inset, height: 18)
        // All the lines count, also while only some are found: Save stays where it is.
        let whole = top + CGFloat(rows.count) * Self.high + 14, h = min(whole, room ?? whole)
        scroll.frame = NSRect(x: 0, y: top, width: w, height: max(0, h - top - (h < whole ? 0 : 14)))
        return h
    }
}

/// A line to tick: the whole of it is the button.
final class TermTickRow: NSButton {
    let id: String
    var onStep: (Int) -> Void = { _ in }, onReturn: () -> Void = {}
    var on = false { didSet { if on != oldValue { needsDisplay = true }; setAccessibilityValue(on ? 1 : 0) } }
    /// Tab stops here.
    var isStop = false
    private let look: FormLook, short: String, warns: Bool, run: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }

    init(_ id: String, _ title: String, detail: String, short: String, warns: Bool, _ look: FormLook, run: @escaping () -> Void) {
        self.id = id; self.look = look; self.short = short; self.warns = warns; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        toolTip = detail.isEmpty ? title : title + "\n" + detail
        setAccessibilityRole(.checkBox); setAccessibilityLabel([title, detail].filter { !$0.isEmpty }.joined(separator: ", ")); setAccessibilityValue(0)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { isStop && !isHiddenOrHasHiddenAncestor }
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 125: onStep(1)
        case 126: onStep(-1)
        case 36, 76: onReturn()
        default: super.keyDown(with: e)
        }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 7), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.ink.withAlphaComponent(isHighlighted ? 0.1 : 0.05).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 1.5; box.stroke() }
        let tick = NSRect(x: TermField.inset, y: ((bounds.height - 15) / 2).rounded(), width: 15, height: 15), frame = NSBezierPath(roundedRect: tick.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        if on { look.accent.setFill(); frame.fill(); look.put("checkmark", 9, look.onAccent, in: tick) } else { look.edge.setStroke(); frame.lineWidth = 1; frame.stroke() }
        let x = tick.maxX + 10
        var right = bounds.width - 12
        if !short.isEmpty {
            let d = look.words(short, 12, .regular, warns ? look.warn : look.quiet), s = d.size()
            d.draw(in: NSRect(x: right - s.width - 1, y: ((bounds.height - s.height) / 2).rounded(), width: s.width + 1, height: s.height))
            right -= s.width + 12
        }
        let t = look.words(title, 13, .regular, look.ink), h = t.size().height
        t.draw(in: NSRect(x: x, y: ((bounds.height - h) / 2).rounded(), width: max(0, right - x), height: h))
    }
}
