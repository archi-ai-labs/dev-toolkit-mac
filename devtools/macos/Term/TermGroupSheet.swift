import AppKit

/// A group of servers: its name, and which of them open together. The same form makes one and changes one.
final class TermGroupSheet: TermSheet {
    private var group: TermGroup
    private let all: [TermSession.Kind], others: [TermGroup], keep: (TermGroup) -> String?
    private let name = NSTextField(), words = NSTextField(), count = NSTextField(labelWithString: ""), none = NSTextField(labelWithString: "")
    private let scroll = NSScrollView(), list = TermList(), well = NSView()
    private var called: TermNameField!, rows: [TermTickRow] = [], pressed = false, over = false
    /// More servers than this and there is a field to find one.
    private static let few = 8, high: CGFloat = 34

    /// `keep` saves it, and answers with what went wrong.
    init(_ look: FormLook, _ old: TermGroup, new: Bool, all: [TermSession.Kind], others: [TermGroup], keep: @escaping (TermGroup) -> String?) {
        group = old; self.all = all; self.others = others; self.keep = keep
        super.init(look, new ? L("New group of servers", "Nhóm server mới") : L("Edit group of servers", "Sửa nhóm server"))
        let box = dress(name, old.name, example: L("e.g. Shop servers", "VD: Cụm bán hàng"), code: false, says: L("Group name", "Tên nhóm"))
        called = TermNameField(self, name, box, title: L("Name *", "Tên nhóm *"), example: L("e.g. Shop servers", "VD: Cụm bán hàng"))
        called.onPick = { [weak self] in self?.draw() }
        // Those that are in it first, as they were when the form opened: nothing moves while one ticks.
        let gone = old.missing(from: all)
        let inside = gone + all.map(\.id).filter(old.places.contains), order = inside + all.map(\.id).filter { !inside.contains($0) }
        rows = order.map { id in
            let k = all.first { $0.id == id }, n = old.places.count { $0 == id }
            var about = ""
            if case .saved(let s)? = k { about = s.place } else if case .server? = k { about = "~/.ssh/config" }
            if n > 1 { about = L("\(n) screens", "\(n) màn") }
            let r = TermTickRow(id, k.map { $0.server ?? L("This Mac", "Máy này") } ?? old.name(ofMissing: id), detail: k == nil ? L("Not there any more", "Không còn nữa") : about,
                                icon: k == nil ? "exclamationmark.triangle" : k == .local ? "laptopcomputer" : "server.rack", warns: k == nil, look) { [weak self] in self?.turn(id) }
            r.onStep = { [weak self] in self?.step(from: id, by: $0) }
            return r
        }
        rows.forEach(list.addSubview)
        list.setAccessibilityElement(true); list.setAccessibilityRole(.group); list.setAccessibilityLabel(L("Servers in the group", "Server trong nhóm"))
        for t in [count, none] { t.font = look.font(12); t.textColor = look.quiet }
        none.stringValue = L("No server by that name.", "Không có server nào tên như vậy.")
        well.wantsLayer = true
        well.layer?.backgroundColor = look.field.cgColor; well.layer?.cornerRadius = look.small; well.layer?.borderWidth = 1; well.layer?.borderColor = look.edge.cgColor
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        for v in [scroll, none] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; well.addSubview(v) }
        // A half line at the bottom says that there is more.
        let shown = rows.count > 6 ? 6.5 : CGFloat(max(rows.count, 2))
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: 5), scroll.trailingAnchor.constraint(equalTo: well.trailingAnchor, constant: -5),
            scroll.topAnchor.constraint(equalTo: well.topAnchor, constant: 5), scroll.bottomAnchor.constraint(equalTo: well.bottomAnchor, constant: rows.count > 6 ? -1 : -5),
            well.heightAnchor.constraint(equalToConstant: shown * Self.high + 10),
            none.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: 14), none.topAnchor.constraint(equalTo: well.topAnchor, constant: 14),
        ])
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let head = NSStackView(views: [label(L("Servers *", "Server *")), gap, count])
        var parts: [(view: NSView, after: CGFloat, wide: Bool)] = [(called.view, 14, true), (head, 6, true)]
        if rows.count > Self.few { parts.append((dress(words, "", example: L("Find a server, e.g. web", "Tìm server, VD: web"), code: false, says: L("Find a server", "Tìm server")), 6, true)) }
        parts.append((well, 8, true))
        lay(lead: L("One click opens all of them in one tab. Pick two or more.", "Bấm một lần là mở tất cả trong cùng một tab. Chọn từ 2 server trở lên."), parts, action: L("Save", "Lưu"))
        find(); draw()
    }
    override func focusFirst() { _ = makeFirstResponder(name) }

    private var found: [TermTickRow] { rows.filter { !$0.isHidden } }
    private func find() {
        let w = words.stringValue.trimmingCharacters(in: .whitespaces)
        var y: CGFloat = 0
        for r in rows {
            r.isHidden = !TermRecipe.found(w, in: r.title)
            if r.isHidden { continue }
            r.frame = NSRect(x: 0, y: y, width: Self.inner - 10, height: Self.high); y += Self.high
        }
        list.frame = NSRect(x: 0, y: 0, width: Self.inner - 10, height: y)
        none.isHidden = y > 0
        reach(found.first)
    }
    /// Tab comes to one line of the list; the arrows go on from there.
    private func reach(_ r: TermTickRow?) { for x in rows { x.isStop = x === r } }
    private func step(from id: String, by n: Int) {
        let f = found
        guard let i = f.firstIndex(where: { $0.id == id }) else { return }
        if i + n < 0 { _ = makeFirstResponder(words.superview == nil ? name : words); return }
        guard f.indices.contains(i + n) else { return }
        reach(f[i + n]); _ = makeFirstResponder(f[i + n])
    }
    private func turn(_ id: String) {
        over = !group.turn(id)
        if let r = rows.first(where: { $0.id == id }) { reach(r) }
        draw()
    }

    func controlTextDidChange(_ n: Notification) { if n.object as? NSTextField === words { find(); list.scroll(.zero) } else { draw() } }
    override func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        guard c === words else { return super.control(c, textView: textView, doCommandBy: s) }
        switch s {
        case #selector(NSResponder.moveDown(_:)): if let r = found.first { reach(r); _ = makeFirstResponder(r) }
        // Return ticks the one that was looked for, and the next can be typed.
        case #selector(NSResponder.insertNewline(_:)) where !words.stringValue.isEmpty: if let r = found.first { turn(r.id); textView.selectAll(nil) } else { NSSound.beep() }
        case #selector(NSResponder.cancelOperation(_:)) where !words.stringValue.isEmpty: words.stringValue = ""; find()
        default: return super.control(c, textView: textView, doCommandBy: s)
        }
        return true
    }

    private func read() -> TermGroup { var g = group; g.name = called.value; return g.tidied }
    private func draw() {
        guard run != nil else { return }
        for r in rows { r.on = group.places.contains(r.id) }
        called.namer.set(TermNaming.group(group.places.compactMap { id in all.first { $0.id == id }.map { $0.server ?? L("This Mac", "Máy này") } }, taken: others.filter { $0.id != group.id }.map(\.name)))
        called.draw()
        count.stringValue = L("\(group.places.count) picked", "Đã chọn \(group.places.count)")
        let p = read().problem(among: others)
        run.dimmed = p != nil
        if over { return say(L("A tab holds \(TermTiling.most) screens at most.", "Một tab chứa tối đa \(TermTiling.most) màn.")) }
        // What is still missing is said once Save was pressed; what was typed wrong, at once.
        say(pressed || p == .taken || p == .name ? p.map(Self.words) : nil, at: p == .few || p == .many ? nil : name)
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
    override func go() {
        pressed = true; over = false; draw()
        let g = read(), p = g.problem(among: others)
        guard p == nil else { if p != .few, p != .many { focusFirst() } else if let r = found.first { _ = makeFirstResponder(r) }; return }
        if let wrong = keep(g) { return say(wrong) }
        finish()
    }
}

/// A line to tick: the whole of it is the button.
final class TermTickRow: NSButton {
    let id: String
    var onStep: (Int) -> Void = { _ in }
    var on = false { didSet { if on != oldValue { needsDisplay = true }; setAccessibilityValue(on ? 1 : 0) } }
    /// Tab stops here.
    var isStop = false
    private let look: FormLook, icon: String, detail: String, warns: Bool, run: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }

    init(_ id: String, _ title: String, detail: String, icon: String, warns: Bool, _ look: FormLook, run: @escaping () -> Void) {
        self.id = id; self.look = look; self.icon = icon; self.detail = detail; self.warns = warns; self.run = run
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
        default: super.keyDown(with: e)
        }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 7), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on || hovering || isHighlighted { look.ink.withAlphaComponent(isHighlighted ? 0.14 : on ? 0.08 : 0.05).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        let tick = NSRect(x: 11, y: ((bounds.height - 15) / 2).rounded(), width: 15, height: 15), frame = NSBezierPath(roundedRect: tick.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        if on { look.accent.setFill(); frame.fill(); look.put("checkmark", 9, look.onAccent, in: tick) } else { look.quiet.setStroke(); frame.lineWidth = 1; frame.stroke() }
        look.put(icon, 12, warns ? look.warn : look.quiet, in: NSRect(x: 34, y: 0, width: 20, height: bounds.height))
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingMiddle
        func text(_ s: String, _ size: CGFloat, _ c: NSColor) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: look.font(size, on && size > 12 ? .medium : .regular), .foregroundColor: c, .paragraphStyle: style]) }
        var right = bounds.width - 12
        if !detail.isEmpty {
            let d = text(detail, 12, warns ? look.warn : look.quiet), s = d.size(), w = min(s.width + 1, bounds.width * 0.45)
            d.draw(in: NSRect(x: right - w, y: ((bounds.height - s.height) / 2).rounded(), width: w, height: s.height))
            right -= w + 12
        }
        let t = text(title, 13, look.ink), h = t.size().height
        t.draw(in: NSRect(x: 62, y: ((bounds.height - h) / 2).rounded(), width: max(0, right - 62), height: h))
    }
}
