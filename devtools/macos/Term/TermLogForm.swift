import AppKit

/// "View log": what to follow, and the command it makes. Nothing runs until the button is pressed.
final class TermLogForm: TermForm {
    private static var last = LogCommand(source: .docker, name: "")
    private var command = TermLogForm.last { didSet { Self.last = command; draw() } }
    private var name: TermField!, row: TermFieldRow!, picks: [TermChoice] = [], lines: TermChoice!, errors: TermChoice!, well: TermWell!
    /// So many screens get it, and why it cannot run there just now.
    private let count: () -> Int, wall: () -> String?, put: (String) -> Void

    init(_ look: FormLook, count: @escaping () -> Int, wall: @escaping () -> String?, run: @escaping (String) -> Void) {
        self.count = count; self.wall = wall; put = run
        super.init(look, L("View log", "Xem log"), action: L("Run", "Chạy"))
        let names: [(LogCommand.Source, String, String)] = [(.docker, "Docker", "shippingbox"), (.pm2, "pm2", "square.stack.3d.up"), (.journal, "journalctl", "gearshape"), (.file, L("File", "File"), "doc.text")]
        picks = names.map { s, n, i in TermChoice(n, icon: i, look, radio: true) { [weak self] in self?.command.source = s; self?.name.focus() } }
        name = field("", command.name, example: "", code: true, needed: true)
        row = TermFieldRow(look, name)
        lines = TermChoice(L("Last \(LogCommand.lines) lines", "\(LogCommand.lines) dòng gần nhất"), icon: nil, look, radio: false) { [weak self] in self?.command.lastLines.toggle() }
        errors = TermChoice(L("Errors only", "Chỉ dòng lỗi"), icon: nil, look, radio: false) { [weak self] in self?.command.errorsOnly.toggle() }
        errors.hint(L("Filtered on the server, so only those lines are sent", "Lọc ngay trên server, chỉ dòng lỗi được gửi về"), look)
        well = TermWell(look)
        lay([TermWrap(picks), row, TermWrap([lines, errors]), well], stops: [name.input] + picks + [lines, errors])
    }
    required init?(coder: NSCoder) { nil }
    /// What was picked is there again the next time: nothing is lost with it.
    override var changed: Bool { false }

    override func draw() {
        guard well != nil else { return }
        if command.name != name.input.stringValue { command.name = name.input.stringValue; return }   // it comes back here
        for (p, s) in zip(picks, LogCommand.Source.allCases) { p.on = command.source == s }
        lines.on = command.lastLines; errors.on = command.errorsOnly
        let (what, eg) = switch command.source {
        case .docker: (L("Container", "Tên container"), L("e.g. api", "VD: api"))
        case .pm2: (L("pm2 app", "Tên app pm2"), L("e.g. web", "VD: web"))
        case .journal: (L("Service", "Tên service"), L("e.g. nginx", "VD: nginx"))
        case .file: (L("File path", "Đường dẫn file"), L("e.g. /var/log/app.log", "VD: /var/log/app.log"))
        }
        name.name(what, needed: true); name.example = eg
        let words = command.text
        well.say(words ?? L("Fill in the name to see the command.", "Điền tên để xem lệnh."), quiet: words == nil)
        let wrong: String? = switch command.problem {
        case .control: L("The name has characters that cannot be typed.", "Tên có ký tự không dùng được.")
        case .dash: L("A name cannot start with a dash.", "Tên không được bắt đầu bằng dấu gạch ngang.")
        case .long: L("The name is too long.", "Tên quá dài.")
        case .empty: pressed ? L("The name is missing.", "Còn thiếu tên.") : nil
        case nil: nil
        }
        name.wrong = wrong != nil; name.input.setAccessibilityHelp(wrong); row.say(wrong)
        let n = count()
        save.title = n > 1 ? L("Run in \(n) screens", "Chạy trên \(n) màn") : L("Run", "Chạy")
        save.setAccessibilityLabel(save.title); save.dimmed = words == nil
        needsLayout = true
    }
    override func wrong() -> NSView? { command.text == nil ? name : nil }
    override func keep() -> String? {
        if let w = wall() { return w }
        put(command.text!)
        return nil
    }
}

/// Buttons one after the other, on as many lines as they take.
final class TermWrap: NSView, TermPart {
    private let list: [NSView]
    init(_ list: [NSView]) { self.list = list; super.init(frame: .zero); list.forEach(addSubview) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    func lay(_ w: CGFloat) -> CGFloat {
        var x: CGFloat = 0, y: CGFloat = 0
        for v in list {
            let s = v.intrinsicContentSize, wide = min(s.width, w)
            if x > 0, x + wide > w { x = 0; y += s.height + 6 }
            v.frame = NSRect(x: x, y: y, width: wide, height: s.height)
            x += wide + 6
        }
        return y + (list.last?.frame.height ?? 0) + 14
    }
}

/// A command as it will be run, to read and to copy.
final class TermWell: NSView, TermPart {
    private let look: FormLook, words = NSTextField(wrappingLabelWithString: "")
    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        words.font = .monospacedSystemFont(ofSize: 12, weight: .regular); words.isSelectable = true; words.lineBreakMode = .byCharWrapping
        words.setAccessibilityLabel(L("Command that will run", "Lệnh sẽ chạy"))
        addSubview(words)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8)
        look.well.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width, height: words.frame.maxY + 9), xRadius: r, yRadius: r).fill()
    }
    func say(_ s: String, quiet: Bool) { words.stringValue = s; words.textColor = quiet ? look.quiet : look.ink }
    func lay(_ w: CGFloat) -> CGFloat {
        let h = words.sizeThatFits(NSSize(width: w - 20, height: 600)).height
        words.frame = NSRect(x: 10, y: 9, width: w - 20, height: h)
        return h + 18 + 16   // its ground is drawn, so that there is room to the button
    }
}

/// Fields that are rarely needed, folded away on one quiet line that says what they hold. A press opens them.
final class TermMoreLine: NSButton, TermPart {
    private let look: FormLook, run: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    init(_ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.run = run
        super.init(frame: .zero)
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(.disclosureTriangle); setAccessibilityExpanded(false)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    func say(_ s: String) { guard s != title else { return }; title = s; toolTip = s; setAccessibilityLabel(s); needsDisplay = true }
    func lay(_ w: CGFloat) -> CGFloat { 44 }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76, 124].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSRect(x: 0, y: 0, width: bounds.width, height: 32), r = min(look.small, 7), p = NSBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.ink.withAlphaComponent(isHighlighted ? 0.1 : 0.05).setFill(); p.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); p.lineWidth = 1.5; p.stroke() }
        look.put("chevron.right", 10, look.quiet, in: NSRect(x: TermField.inset - 3, y: 0, width: 14, height: 32))
        let t = look.words(title, 12.5, .regular, hovering ? look.ink : look.quiet), h = t.size().height
        t.draw(in: NSRect(x: TermField.inset + 18, y: ((32 - h) / 2).rounded(), width: bounds.width - TermField.inset * 2 - 18, height: h + 1))
    }
}
