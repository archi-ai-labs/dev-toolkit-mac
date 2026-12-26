import AppKit

/// What a new tab shows: one field to find a place, the saved groups, and every server with the latest first.
/// Return opens the line that is lit; Cmd-click picks several to open side by side.
final class TermStart: NSView, NSTextFieldDelegate {
    enum Goal: Equatable { case place(TermSession.Kind), group(TermGroup, Int) }
    var onOpen: ([TermSession.Kind]) -> Void = { _ in }, onGroup: (TermGroup) -> Void = { _ in }, onFiles: ((TermSession.Kind) -> Void)?
    var onRemoveGroup: (TermGroup) -> Void = { _ in }, onDrag: (TermSession.Kind, NSEvent) -> Void = { _, _ in }
    private let look: FormLook, field = NSTextField(), box: FormBox, scroll = NSScrollView(), list = TermList(), none = NSTextField(labelWithString: "")
    private let foot = NSView(), count = NSTextField(labelWithString: ""), hint: NSTextField
    private var go: FormButton!, clear: FormButton!
    private var places: [TermSession.Kind] = [], recent: [String] = [], groups: [TermGroup] = []
    private var lines: [(head: NSView?, row: TermStartRow?)] = [], picked: [TermSession.Kind] = [], at = 0
    private var rows: [TermStartRow] { lines.compactMap(\.row) }

    init(_ look: FormLook) {
        self.look = look
        box = FormBox(field, look)
        hint = NSTextField(labelWithString: L("⌘-click to pick several and open them side by side", "Giữ ⌘ và bấm để chọn nhiều, mở cạnh nhau"))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = look.font(13); field.textColor = look.ink
        field.cell?.isScrollable = true; field.cell?.wraps = false; field.cell?.usesSingleLineMode = true
        field.placeholderAttributedString = NSAttributedString(string: L("Find a server or a group", "Tìm server hoặc nhóm"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        field.setAccessibilityLabel(L("Find a server or a group", "Tìm server hoặc nhóm"))
        field.delegate = self
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        for t in [none, hint, count] { t.font = look.font(12); t.textColor = look.quiet }
        none.stringValue = L("Nothing by that name.", "Không có gì tên như vậy.")
        count.textColor = look.ink; count.font = look.font(13, .medium)
        go = FormButton("", .primary, look) { [weak self] in self?.openPicked() }
        clear = FormButton(L("Clear", "Bỏ chọn"), .plain, look) { [weak self] in self?.picked = []; self?.mark() }
        for v in [count, clear, go] as [NSView] { foot.addSubview(v) }
        for v in [box, scroll, none, hint, foot] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    func focus() { window?.makeFirstResponder(field); box.focused = true }

    func show(_ places: [TermSession.Kind], recent: [String], groups: [TermGroup]) {
        self.places = places; self.recent = recent; self.groups = groups
        picked = picked.filter { p in p == .local || places.contains(p) }
        fill()
    }

    private func fill() {
        let words = field.stringValue.trimmingCharacters(in: .whitespaces)
        func fits(_ s: String) -> Bool { words.isEmpty || s.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        for l in lines { l.head?.removeFromSuperview(); l.row?.removeFromSuperview() }
        lines = []
        func head(_ s: String, _ icon: String) {
            let h = NSStackView(views: [NSImageView(image: look.icon(icon, 12, look.ink) ?? NSImage()), { let t = NSTextField(labelWithString: s); t.font = look.font(13.5, .semibold); t.textColor = look.ink; return t }()])
            h.spacing = 8
            lines.append((h, nil)); list.addSubview(h)
        }
        func row(_ goal: Goal, _ title: String, _ detail: String, _ icon: String, tools: [(String, String, () -> Void)] = []) {
            let r = TermStartRow(title, detail: detail, icon: icon, tools: tools, look)
            r.goal = goal
            r.onPress = { [weak self, weak r] flags in
                guard let self, let r else { return }
                if flags.contains(.command), case .place(let k) = goal { self.pick(k) } else { self.at = self.rows.firstIndex { $0 === r } ?? 0; self.open(goal) }
            }
            if case .place(let k) = goal { r.onDrag = { [weak self] e in self?.onDrag(k, e) } }
            lines.append((nil, r)); list.addSubview(r)
        }
        func place(_ k: TermSession.Kind) {
            var about = ""
            if case .saved(let s) = k { about = s.place }
            row(.place(k), k.server ?? L("This Mac", "Máy này"), about, k == .local ? "laptopcomputer" : "server.rack",
                tools: k == .local ? [] : onFiles.map { f in [("folder", L("Files", "Xem file"), { f(k) })] } ?? [])
        }
        if fits(L("This Mac", "Máy này")) || fits("local") { place(.local) }
        let known = Set(places.map(\.id) + ["local"])
        let some = groups.filter { fits($0.name) }
        if !some.isEmpty {
            head(L("Groups", "Nhóm đã lưu"), "square.grid.2x2")
            for g in some {
                let n = g.places.filter(known.contains).count
                row(.group(g, n), g.name, L(n == 1 ? "1 screen" : "\(n) screens", "\(n) màn"), "square.grid.2x2", tools: [("trash", L("Remove this group", "Xoá nhóm này"), { [weak self] in self?.onRemoveGroup(g) })])
            }
        }
        let found = places.filter { fits($0.server ?? "") }, latest = recent.compactMap { id in found.first { $0.id == id } }.prefix(5)
        if !latest.isEmpty { head(L("Recent", "Gần đây"), "clock"); latest.forEach(place) }
        let rest = found.filter { k in !latest.contains(k) }
        if !rest.isEmpty { head(latest.isEmpty ? L("Servers", "Server") : L("Other servers", "Server khác"), "server.rack"); rest.forEach(place) }
        at = 0
        none.isHidden = !rows.isEmpty
        mark(); needsLayout = true
    }
    private func mark() {
        for (i, r) in rows.enumerated() {
            r.lit = i == at
            if case .place(let k) = r.goal { r.on = picked.contains(k) }
        }
        let n = picked.count
        foot.isHidden = n == 0; hint.isHidden = n > 0 || places.isEmpty
        count.stringValue = L("\(n) picked", "Đã chọn \(n)")
        go.title = n == 1 ? L("Open", "Mở") : L("Open \(n) side by side", "Mở \(n) màn cạnh nhau")
        go.setAccessibilityLabel(go.title); go.invalidateIntrinsicContentSize()
        needsLayout = true
    }
    private func pick(_ k: TermSession.Kind) {
        if let i = picked.firstIndex(of: k) { picked.remove(at: i) } else if picked.count < TermTiling.most { picked.append(k) } else { NSSound.beep() }
        mark()
    }
    private func openPicked() { let p = picked; picked = []; if !p.isEmpty { onOpen(p) } }
    private func open(_ g: Goal) {
        switch g {
        case .place(let k): onOpen([k])
        case .group(let g, let n): if n > 0 { onGroup(g) } else { NSSound.beep() }
        }
    }

    func controlTextDidChange(_ n: Notification) { fill() }
    func controlTextDidEndEditing(_ n: Notification) { box.focused = false }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        let all = rows
        func to(_ i: Int) { guard !all.isEmpty else { return }; at = (i + all.count) % all.count; mark(); layoutSubtreeIfNeeded(); all[at].scrollToVisible(all[at].bounds.insetBy(dx: 0, dy: -8)) }
        switch s {
        case #selector(NSResponder.moveDown(_:)): to(at + 1)
        case #selector(NSResponder.moveUp(_:)): to(at - 1)
        case #selector(NSResponder.cancelOperation(_:)): if picked.isEmpty { field.stringValue = ""; fill() } else { picked = []; mark() }
        case #selector(NSResponder.insertNewline(_:)):
            if !picked.isEmpty { openPicked() } else if all.indices.contains(at), let g = all[at].goal { open(g) }
        default: return false
        }
        return true
    }
    /// Cmd-Return picks the lit line, for those who keep to the keyboard.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.keyCode == 36, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, field.currentEditor() != nil, rows.indices.contains(at), case .place(let k) = rows[at].goal { pick(k); return true }
        return super.performKeyEquivalent(with: e)
    }

    override func layout() {
        super.layout()
        let w = min(560, bounds.width - 40), x = ((bounds.width - w) / 2).rounded(), top = max(18, min(56, bounds.height * 0.08)).rounded()
        box.frame = NSRect(x: x, y: top, width: w, height: 34)
        let low: CGFloat = 52
        scroll.frame = NSRect(x: x - 8, y: top + 46, width: w + 16, height: max(0, bounds.height - top - 46 - low))
        var y: CGFloat = 0
        for l in lines {
            if let h = l.head { h.frame = NSRect(origin: NSPoint(x: 14, y: y + 16), size: h.fittingSize); y += 40 }
            if let r = l.row { r.frame = NSRect(x: 8, y: y, width: w, height: 38); y += 40 }
        }
        list.frame = NSRect(x: 0, y: 0, width: w + 16, height: y + 4)
        none.frame = NSRect(x: x + 8, y: top + 56, width: w, height: 18)
        hint.frame = NSRect(x: x + 8, y: bounds.height - 34, width: w, height: 18)
        foot.frame = NSRect(x: x, y: bounds.height - 44, width: w, height: 34)
        let g = go.intrinsicContentSize.width, c = clear.intrinsicContentSize.width
        go.frame = NSRect(x: w - g, y: 1, width: g, height: 32); clear.frame = NSRect(x: w - g - c - 8, y: 1, width: c, height: 32)
        count.frame = NSRect(x: 8, y: 8, width: max(0, w - g - c - 24), height: 18)
    }
}

/// A wide line of that page. What else can be done with it is on buttons that come with the pointer.
final class TermStartRow: NSView {
    var goal: TermStart.Goal?
    var onPress: (NSEvent.ModifierFlags) -> Void = { _ in }, onDrag: ((NSEvent) -> Void)?
    var lit = false { didSet { if lit != oldValue { needsDisplay = true; showTools() } } }
    var on = false { didSet { if on != oldValue { needsDisplay = true }; setAccessibilitySelected(on) } }
    private let look: FormLook, title: String, detail: String, icon: String
    private var tools: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showTools() } }

    init(_ title: String, detail: String, icon: String, tools: [(String, String, () -> Void)], _ look: FormLook) {
        self.title = title; self.detail = detail; self.icon = icon; self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        self.tools = tools.map { name, help, run in
            let b = FormButton("", .link, look, icon: name, run: run)
            b.toolTip = help; b.setAccessibilityLabel(help + ", " + title); b.isHidden = true
            addSubview(b)
            return b
        }
        toolTip = title
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel([title, detail].filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityCustomActions(tools.map { t in NSAccessibilityCustomAction(name: t.1) { t.2(); return true } })
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func accessibilityPerformPress() -> Bool { onPress([]); return true }
    override func mouseDown(with e: NSEvent) { if window?.isDrag(e) == true { onDrag?(e) } else { TermMotion.tap(self); onPress(e.modifierFlags) } }
    private func showTools() { for b in tools { b.isHidden = !(hovering || lit) } }
    override func layout() { super.layout(); for (i, b) in tools.enumerated() { b.frame = NSRect(x: bounds.width - 36 - CGFloat(i) * 30, y: 6, width: 28, height: 26) } }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 9), p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on || lit || hovering { look.shade(on ? 0.14 : lit ? 0.1 : 0.06).setFill(); p.fill() }
        if on { look.ink.setStroke(); p.lineWidth = 1; p.stroke() }
        let tile = NSRect(x: 8, y: 6, width: 26, height: 26)
        look.shade(on ? 0.24 : 0.12).setFill(); NSBezierPath(roundedRect: tile, xRadius: min(look.small, 7), yRadius: min(look.small, 7)).fill()
        if let i = look.icon(on ? "checkmark" : icon, 12, look.ink, on ? .bold : .medium) { i.draw(in: NSRect(x: tile.midX - i.size.width / 2, y: tile.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
        func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor) -> NSAttributedString {
            let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingMiddle
            return NSAttributedString(string: s, attributes: [.font: look.font(size, weight), .foregroundColor: c, .paragraphStyle: st])
        }
        var right = bounds.width - (hovering || lit ? 12 + CGFloat(tools.count) * 30 : 12)
        if !detail.isEmpty {
            let d = text(detail, 12, .regular, look.quiet), s = d.size(), w = min(s.width + 1, bounds.width * 0.42)
            d.draw(in: NSRect(x: right - w, y: ((bounds.height - s.height) / 2).rounded(), width: w, height: s.height)); right -= w + 12
        }
        let t = text(title, 13.5, .medium, look.ink), h = t.size().height
        t.draw(in: NSRect(x: 44, y: ((bounds.height - h) / 2).rounded(), width: max(0, right - 44), height: h))
    }
}
