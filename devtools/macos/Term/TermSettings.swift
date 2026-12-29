import AppKit

/// The terminal's settings, a page of the panel. What is picked holds at once: there is nothing to save.
final class TermSettings: NSView {
    var onTheme: (TermTheme) -> Void = { _ in }, onKeep: (TermKeep) -> Void = { _ in }, onKeys: () -> Void = {}
    private let look: FormLook, scroll = NSScrollView(), list = TermList(), note: NSTextField
    private var heads: [NSStackView] = [], cards: [TermThemeCard] = [], lines: TermSwitch!, sizes: TermSwitch!, names: TermSwitch!, told: NSTextField, keys: FormButton!
    private var keep = TermKeep()
    /// Asked here, right under what was picked: lines that are kept now would go.
    private var words: NSTextField!, drop: FormButton!, stay: FormButton!, yes: () -> Void = {}
    private(set) var isAsking = false

    /// `app`: Dev Buddy's own look, which one of the themes is.
    init(_ look: FormLook, app: FormLook) {
        self.look = look
        note = NSTextField(wrappingLabelWithString: L("The log is in memory only. When either limit is reached, the oldest lines go.", "Log chỉ nằm trong RAM. Chạm một trong hai mức thì dòng cũ nhất bị bỏ."))
        told = NSTextField(wrappingLabelWithString: "")
        super.init(frame: .zero)
        wantsLayer = true
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        addSubview(scroll)
        func head(_ s: String, _ icon: String) {
            let t = NSTextField(labelWithString: s), i = NSImageView(image: look.icon(icon, 13, look.ink) ?? NSImage())
            t.font = look.font(13.5, .semibold); t.textColor = look.ink; i.setAccessibilityElement(false)
            let h = NSStackView(views: [i, t]); h.spacing = 8
            heads.append(h); list.addSubview(h)
        }
        head(L("Colours", "Màu"), "paintpalette")
        cards = TermTheme.allCases.map { t in TermThemeCard(t, app: app, look) { [weak self] in self?.onTheme(t) } }
        cards.forEach(list.addSubview)
        head(L("Lines kept, at most", "Số dòng tối đa"), "text.alignleft")
        let f = NumberFormatter(); f.numberStyle = .decimal; f.usesGroupingSeparator = true; f.groupingSeparator = L(",", ".")
        lines = TermSwitch(TermKeep.lineSteps.map { f.string(from: $0 as NSNumber)! }, look) { [weak self] i in self?.pick { $0.lines = TermKeep.lineSteps[i] } }
        list.addSubview(lines)
        head(L("Memory, at most", "RAM tối đa"), "memorychip")
        sizes = TermSwitch(TermKeep.megabyteSteps.map { "\($0) MB" }, look) { [weak self] i in self?.pick { $0.megabytes = TermKeep.megabyteSteps[i] } }
        list.addSubview(sizes)
        head(L("Suggested names", "Gợi ý tên"), "character.cursor.ibeam")
        names = TermSwitch([L("Offline", "Offline"), "Haiku", L("On this Mac", "Model trên máy"), L("Off", "Tắt")], look) { [weak self] i in TermNamingMode.allCases[i].save(); self?.showNaming(); self?.lookUp() }
        list.addSubview(names)
        told.font = look.font(12); told.textColor = look.quiet; told.isSelectable = false; list.addSubview(told)
        note.font = look.font(12); note.textColor = look.quiet; note.isSelectable = false
        keys = FormButton(TermKeys.name(.keys) + "  " + TermKeys.label(.keys), .plain, look, icon: "keyboard") { [weak self] in self?.onKeys() }
        keys.setAccessibilityLabel(TermKeys.name(.keys))
        list.addSubview(note); list.addSubview(keys)
        for (v, s) in [(lines!, heads[1]), (sizes!, heads[2]), (names!, heads[3])] { v.setAccessibilityElement(true); v.setAccessibilityRole(.radioGroup); v.setAccessibilityLabel((s.views[1] as? NSTextField)?.stringValue) }
        words = NSTextField(wrappingLabelWithString: ""); words.font = look.font(12.5, .medium); words.textColor = look.ink; words.isSelectable = false
        drop = FormButton(L("Drop them", "Bỏ dòng cũ"), .plain, look) { [weak self] in self?.answer(true) }
        stay = FormButton(L("Keep them", "Giữ nguyên"), .primary, look) { [weak self] in self?.answer(false) }
        for v in [words, drop, stay] as [NSView] { v.isHidden = true; list.addSubview(v) }
        show(.saved(), .saved)
    }
    /// `k`: what was picked. It holds only after a yes.
    func ask(_ says: String, for k: TermKeep, yes: @escaping () -> Void) {
        show(k, .saved)
        isAsking = true; self.yes = yes; words.stringValue = says
        dress()
        for v in [drop!, stay!] { v.scrollToVisible(v.bounds) }
        window?.makeFirstResponder(stay)
        NSAccessibility.post(element: window ?? self, notification: .announcementRequested, userInfo: [.announcement: says, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    func answer(_ drops: Bool) {
        guard isAsking else { return }
        let had = window?.firstResponder === drop || window?.firstResponder === stay, then = yes
        isAsking = false; yes = {}
        dress()
        if drops { then() } else { show(.saved(), .saved) }
        if had { focusFirst() }
    }
    private func dress() {
        for v in [words, drop, stay] as [NSView] { v.isHidden = !isAsking }
        note.isHidden = isAsking
        needsLayout = true; layoutSubtreeIfNeeded()
    }
    override func viewDidHide() { super.viewDidHide(); answer(false) }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53, isAsking { answer(false) } else { super.keyDown(with: e) } }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    private func pick(_ change: (inout TermKeep) -> Void) { answer(false); var k = keep; change(&k); if k != keep { onKeep(k) } }
    /// As it is now.
    func show(_ k: TermKeep, _ theme: TermTheme) {
        keep = k
        for c in cards { c.on = c.theme == theme }
        if let i = TermKeep.lineSteps.firstIndex(of: k.lines), i != lines.at { lines.pick(i) }
        if let i = TermKeep.megabyteSteps.firstIndex(of: k.megabytes), i != sizes.at { sizes.pick(i) }
        showNaming()
    }
    /// What is sent, and where to, in a line.
    static func words(_ m: TermNamingMode, _ model: TermNamingModel) -> String {
        switch m {
        case .off: L("New commands and servers get no suggested name.", "Không gợi ý tên khi lưu lệnh hoặc server.")
        case .offline: L("Rules on this Mac pick the names. Nothing is sent.", "Tên do quy tắc trên máy này đặt, không gửi gì đi.")
        case .haiku:
            model.usable ? L("When the rules are not sure, the command and commands named like it are sent to \(model.name ?? "Claude Haiku"). Never servers or passwords.",
                             "Khi quy tắc chưa chắc, câu lệnh và vài lệnh đã có tên được gửi tới \(model.name ?? "Claude Haiku"). Không gửi server hay mật khẩu.")
                : L("Claude Haiku needs a Claude key: add it in the buddy's chat. Until then the rules on this Mac pick the names.",
                    "Claude Haiku cần khoá Claude: thêm trong khung chat của buddy. Chưa có thì tên do quy tắc trên máy này đặt.")
        case .local:
            if let name = model.name, model.usable {
                L("When the rules are not sure, \(name) on this Mac reads the command and commands named like it. Nothing leaves this Mac.",
                  "Khi quy tắc chưa chắc, \(name) trên máy này đọc câu lệnh và vài lệnh đã có tên. Không gửi gì ra ngoài.")
            } else if model.usable {
                L("No small model is loaded now, so the rules on this Mac pick the names. Dev Buddy never loads one itself.",
                  "Chưa có model nhẹ nào đang bật sẵn, nên tên do quy tắc trên máy này đặt. Dev Buddy không tự bật model.")
            } else {
                L("Neither oMLX nor Ollama is running, so the rules on this Mac pick the names.", "oMLX và Ollama đều chưa chạy, nên tên do quy tắc trên máy này đặt.")
            }
        }
    }
    static func hint(_ m: TermNamingMode, _ usable: Bool) -> String {
        if m == .haiku { return usable ? "Claude Haiku" : L("Needs a Claude key, added in the buddy's chat", "Cần khoá Claude, thêm trong khung chat của buddy") }
        return usable ? L("A small model already loaded", "Model nhẹ đang bật sẵn") : L("oMLX and Ollama are not running", "oMLX và Ollama chưa chạy")
    }
    private var models: [TermNamingMode: TermNamingModel] = [:], asking: Task<Void, Never>?
    private func showNaming() {
        let m = TermNamingMode.saved()
        for (i, one) in TermNamingMode.allCases.enumerated() {
            if one == m, i != names.at { names.pick(i) }
            // The one that is on can always be seen to be on.
            guard one.asks else { continue }
            let can = models[one]?.usable == true
            names.allow(i, can || one == m, says: Self.hint(one, can), look)
        }
        // Until it is known: the rules, which is what stands in the form in any case.
        told.stringValue = m.asks && models[m] == nil ? Self.words(.offline, TermNamingModel()) : Self.words(m, models[m] ?? TermNamingModel())
        needsLayout = true
    }
    /// Looked up each time the page comes up, not while it stands there.
    private func lookUp() {
        guard asking == nil, window != nil, !isHiddenOrHasHiddenAncestor else { return }
        asking = Task { [weak self] in
            for m in TermNamingMode.allCases where m.asks { let now = await TermNamer.look(m); self?.models[m] = now; self?.showNaming() }
            self?.asking = nil
        }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); lookUp() }
    override func viewDidUnhide() { super.viewDidUnhide(); lookUp() }
    /// The theme that is on has the keyboard first.
    func focusFirst() { if let c = cards.first(where: \.on) ?? cards.first { window?.makeFirstResponder(c) } }
    /// Where it was scrolled to, for the same page drawn in other colours.
    var place: NSPoint {
        get { scroll.contentView.bounds.origin }
        set { layoutSubtreeIfNeeded(); scroll.contentView.scroll(to: newValue); scroll.reflectScrolledClipView(scroll.contentView) }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        let m: CGFloat = 8, w = max(0, bounds.width - m * 2), gap: CGFloat = 8
        var y: CGFloat = 16
        func head(_ i: Int) { heads[i].frame = NSRect(origin: NSPoint(x: m, y: y), size: heads[i].fittingSize); y += 30 }
        head(0)
        let each = ((w - gap * CGFloat(cards.count - 1)) / CGFloat(cards.count)).rounded(.down)
        for (i, c) in cards.enumerated() { c.frame = NSRect(x: m + CGFloat(i) * (each + gap), y: y, width: each, height: TermThemeCard.height) }
        y += TermThemeCard.height + 26
        head(1); lines.frame = NSRect(x: m, y: y, width: w, height: 34); y += 34 + 26
        head(2); sizes.frame = NSRect(x: m, y: y, width: w, height: 34); y += 34 + 12
        let h = note.sizeThatFits(NSSize(width: w, height: 400)).height
        note.frame = NSRect(x: m, y: y, width: w, height: h)
        if isAsking {
            let t = words.sizeThatFits(NSSize(width: w + 4, height: 400)).height, half = (w - 8) / 2
            words.frame = NSRect(x: m - 2, y: y, width: w + 4, height: t)
            drop.frame = NSRect(x: m, y: y + t + 10, width: half, height: 34); stay.frame = drop.frame.offsetBy(dx: half + 8, dy: 0)
            y += t + 44 + 26
        } else { y += h + 26 }
        head(3); names.frame = NSRect(x: m, y: y, width: w, height: 34); y += 34 + 12
        // Room for the longest of them all, so that the page does not jump when another is picked.
        let could = [told.stringValue] + TermNamingMode.allCases.flatMap { m in [TermNamingModel(), .init(usable: true), .init(usable: true, name: models[m]?.name ?? "Claude Haiku 5.5")].map { Self.words(m, $0) } }
        let most = Set(could).map { words in
            let t = NSTextField(wrappingLabelWithString: words); t.font = told.font
            return t.sizeThatFits(NSSize(width: w, height: 400)).height
        }.max() ?? 0
        told.frame = NSRect(x: m, y: y, width: w, height: most); y += most + 26
        keys.frame = NSRect(x: m, y: y, width: w, height: 34); y += 34 + 16
        list.frame = NSRect(x: 0, y: 0, width: bounds.width, height: y)
    }
}

/// A theme, shown as a few lines of a terminal in its colours, with its name under it.
final class TermThemeCard: NSButton {
    static let height: CGFloat = 94
    let theme: TermTheme
    private let look: FormLook, colours: TermColours, run: () -> Void
    var on = false { didSet { setAccessibilityValue(on ? 1 : 0); needsDisplay = true } }
    init(_ theme: TermTheme, app: FormLook, _ look: FormLook, run: @escaping () -> Void) {
        self.theme = theme; self.look = look; self.run = run
        colours = theme.terminal(theme.look(app))
        super.init(frame: .zero)
        title = theme.title
        isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        setAccessibilityRole(.radioButton); setAccessibilityLabel(theme.title)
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
    override func draw(_ dirtyRect: NSRect) {
        let well = NSRect(x: 1, y: 1, width: bounds.width - 2, height: 66), p = NSBezierPath(roundedRect: well, xRadius: min(look.small, 8), yRadius: min(look.small, 8))
        colours.ground.setFill(); p.fill()
        let focused = window?.firstResponder === self
        (focused ? look.accent : on ? look.ink : look.edge).setStroke(); p.lineWidth = on || focused ? 2 : 1; p.stroke()
        func named(_ i: Int) -> NSColor { let v = colours.named[i]; return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        let rows: [[(String, NSColor)]] = [[("$ ", named(2)), ("ls", colours.ink)], [("api ", named(4)), ("web", named(6))], [("WARN", named(3))]]
        for (i, row) in rows.enumerated() {
            let t = NSMutableAttributedString()
            for (s, c) in row { t.append(NSAttributedString(string: s, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular), .foregroundColor: c])) }
            t.draw(at: NSPoint(x: 10, y: 10 + CGFloat(i) * 16))
        }
        if on {   // the tick, so that it is not told by the edge alone
            let r = NSRect(x: well.maxX - 23, y: well.maxY - 23, width: 17, height: 17)
            look.ink.setFill(); NSBezierPath(ovalIn: r).fill()
            look.put("checkmark", 8.5, look.ground, in: r)
        }
        let t = look.words(title, 12.5, on ? .semibold : .regular, look.ink), w = min(t.size().width + 1, bounds.width)
        t.draw(in: NSRect(x: ((bounds.width - w) / 2).rounded(), y: 73, width: w, height: 18))
    }
}
