import AppKit

// The small questions over the terminal's window: view log, and one name. What is added or changed at length is on the panel (TermForm).

/// What they share: the ground, the title, the rows, one line that says what is wrong, and the two buttons.
class TermSheet: NSWindow, PopupWindow, NSTextFieldDelegate {
    static let width: CGFloat = 480, inner = width - 44
    let look: FormLook
    private var boxes: [(NSTextField, FormBox)] = []
    private(set) var run: FormButton!
    private let hint = NSTextField(wrappingLabelWithString: "")
    override var canBecomeKey: Bool { true }

    init(_ look: FormLook, _ name: String) {
        self.look = look
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 420), styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true
        preventsApplicationTerminationWhenModal = false   // an open form must not keep Dev Buddy from quitting or updating
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        title = name
    }

    // MARK: Parts

    func label(_ s: String, _ size: CGFloat = 12, _ weight: NSFont.Weight = .medium, quiet: Bool = false) -> NSTextField {
        let t = quiet ? NSTextField(wrappingLabelWithString: s) : NSTextField(labelWithString: s)
        t.font = look.font(size, weight); t.textColor = quiet ? look.quiet : look.ink
        t.isSelectable = false; t.preferredMaxLayoutWidth = Self.inner
        return t
    }
    func dress(_ f: NSTextField, _ text: String, example: String, code: Bool, says: String) -> FormBox {
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = code ? .monospacedSystemFont(ofSize: 13, weight: .regular) : look.font(13); f.textColor = look.ink
        f.cell?.isScrollable = true; f.cell?.wraps = false; f.cell?.usesSingleLineMode = true
        f.isAutomaticTextCompletionEnabled = false
        f.delegate = self
        f.stringValue = text
        f.setAccessibilityLabel(says)
        self.example(f, example)
        let b = FormBox(f, look)
        boxes.append((f, b))
        return b
    }
    func example(_ f: NSTextField, _ s: String) {
        f.placeholderAttributedString = NSAttributedString(string: s, attributes: [.font: f.font!, .foregroundColor: look.quiet])
    }
    /// A label over its field, as wide as told or as there is room.
    func field(_ name: String, _ box: NSView, width: CGFloat? = nil) -> NSStackView {
        let s = NSStackView(views: [label(name), box])
        s.orientation = .vertical; s.alignment = .leading; s.spacing = 6
        box.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true
        if let width { s.widthAnchor.constraint(equalToConstant: width).isActive = true }
        return s
    }

    /// Puts the form together. `rows`: each with the room under it, and whether it takes the whole width.
    func lay(lead: String, _ rows: [(view: NSView, after: CGFloat, wide: Bool)], action: String) {
        let ground = NSView()
        ground.wantsLayer = true
        ground.layer?.backgroundColor = look.shade(look.dark ? 0.04 : 0).cgColor
        ground.layer?.cornerRadius = min(look.corner, 16); ground.layer?.borderWidth = 1; ground.layer?.borderColor = look.shade(0.2).cgColor
        contentView = ground
        hint.font = look.font(12); hint.textColor = look.warn; hint.isSelectable = false; hint.preferredMaxLayoutWidth = Self.inner
        run = FormButton(action, .primary, look) { [weak self] in self?.go() }
        run.keyEquivalent = "\r"
        let cancel = FormButton(L("Cancel", "Huỷ"), .plain, look) { [weak self] in self?.finish() }
        cancel.keyEquivalent = "\u{1b}"
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [gap, cancel, run]); foot.spacing = 8
        let head = label(title, 17, .semibold), under = label(lead, 12, .regular, quiet: true)
        let all = [(head, 2, false), (under, 16, false)] + rows.map { ($0.view, $0.after, $0.wide) } + [(hint, 8, false), (foot, 0, true)] as [(NSView, CGFloat, Bool)]
        let stack = NSStackView(views: all.map(\.0))
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        for (v, room, wide) in all {
            stack.setCustomSpacing(room, after: v)
            if wide { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 22), stack.widthAnchor.constraint(equalToConstant: Self.inner),
            stack.topAnchor.constraint(equalTo: ground.topAnchor, constant: 20), stack.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -20),
            hint.heightAnchor.constraint(greaterThanOrEqualToConstant: 16),
        ])
    }

    /// What is wrong, and at which field; nil: nothing.
    func say(_ words: String?, at f: NSTextField? = nil) {
        hint.stringValue = words ?? ""
        for (g, b) in boxes { b.tone = words != nil && g === f ? .warn : .quiet }
        f?.setAccessibilityHelp(words)
        fit()
    }
    /// As tall as what is in it; the top edge stays where it is.
    func fit() {
        contentView?.layoutSubtreeIfNeeded()
        if let h = contentView?.fittingSize.height, abs(h - frame.height) > 0.5 {
            var f = frame; f.origin.y += f.height - h; f.size = NSSize(width: Self.width, height: h); setFrame(f, display: true)
        }
    }

    // MARK: Keys

    override func makeFirstResponder(_ r: NSResponder?) -> Bool {
        let done = super.makeFirstResponder(r)
        for (f, b) in boxes { b.focused = f.currentEditor() != nil }
        return done
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { go(); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { finish(); return true }
        return false
    }
    override func cancelOperation(_ sender: Any?) { finish() }
    /// The main button.
    func go() {}
    func focusFirst() {}
    func finish() { sheetParent?.endSheet(self); orderOut(nil) }
}

/// "View log": what to follow, and the command it makes. Nothing runs until Run is pressed.
final class TermLogSheet: TermSheet {
    private static var last = LogCommand(source: .docker, name: "")
    private var command = TermLogSheet.last { didSet { Self.last = command; draw() } }
    private let name = NSTextField(), preview = NSTextField(wrappingLabelWithString: "")
    private var above: NSTextField!, picks: [TermChoice] = [], lines: TermChoice!, errors: TermChoice!
    private var touched = false
    /// Why it cannot run in this tab just now.
    var blocked: () -> String? = { nil } { didSet { draw() } }
    var onRun: (String) -> Void = { _ in }

    init(_ look: FormLook, place: String) {
        super.init(look, L("View log", "Xem log"))
        let names: [(LogCommand.Source, String, String)] = [(.docker, "Docker", "shippingbox"), (.pm2, "pm2", "square.stack.3d.up"), (.journal, "journalctl", "gearshape"), (.file, L("File", "File"), "doc.text")]
        picks = names.map { s, n, i in TermChoice(n, icon: i, look, radio: true) { [weak self] in self?.command.source = s; self?.focusFirst() } }
        let chips = NSStackView(views: picks); chips.spacing = 6
        let box = dress(name, command.name, example: "", code: true, says: "")
        lines = TermChoice(L("Last \(LogCommand.lines) lines", "\(LogCommand.lines) dòng gần nhất"), icon: nil, look, radio: false) { [weak self] in self?.command.lastLines.toggle() }
        errors = TermChoice(L("Errors only", "Chỉ dòng lỗi"), icon: nil, look, radio: false) { [weak self] in self?.command.errorsOnly.toggle() }
        errors.toolTip = L("Filtered on the server, so only those lines are sent", "Lọc ngay trên server, chỉ dòng lỗi được gửi về")
        let options = NSStackView(views: [lines, errors]); options.spacing = 6
        preview.font = .monospacedSystemFont(ofSize: 12, weight: .regular); preview.isSelectable = true
        preview.preferredMaxLayoutWidth = Self.width - 68; preview.maximumNumberOfLines = 6
        preview.lineBreakMode = .byCharWrapping
        let well = NSView(); well.wantsLayer = true
        well.layer?.backgroundColor = look.field.cgColor; well.layer?.cornerRadius = min(look.small, 8)
        preview.translatesAutoresizingMaskIntoConstraints = false
        well.addSubview(preview)
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: 12), preview.trailingAnchor.constraint(equalTo: well.trailingAnchor, constant: -12),
            preview.topAnchor.constraint(equalTo: well.topAnchor, constant: 10), preview.bottomAnchor.constraint(equalTo: well.bottomAnchor, constant: -10),
        ])
        above = label("")
        lay(lead: L("In tab: \(place)", "Trong tab: \(place)"),
            [(label(L("From", "Nguồn")), 6, false), (chips, 14, false), (above, 6, false), (box, 10, true), (options, 16, false),
             (label(L("Command", "Lệnh sẽ chạy")), 6, false), (well, 8, true)], action: L("Run", "Chạy"))
        draw()
    }

    override func focusFirst() { _ = makeFirstResponder(name) }
    func controlTextDidChange(_ n: Notification) { touched = true; command.name = name.stringValue }

    private func draw() {
        guard run != nil else { return }
        for (p, s) in zip(picks, LogCommand.Source.allCases) { p.on = command.source == s }
        lines.on = command.lastLines; errors.on = command.errorsOnly
        let (what, eg) = switch command.source {
        case .docker: (L("Container", "Tên container"), L("e.g. api", "VD: api"))
        case .pm2: (L("pm2 app", "Tên app pm2"), L("e.g. web", "VD: web"))
        case .journal: (L("Service", "Tên service"), L("e.g. nginx", "VD: nginx"))
        case .file: (L("File path", "Đường dẫn file"), L("e.g. /var/log/app.log", "VD: /var/log/app.log"))
        }
        above.stringValue = what
        name.setAccessibilityLabel(what)
        example(name, eg)
        let words = command.text, wall = blocked()
        preview.stringValue = words ?? L("Fill in the name to see the command.", "Điền tên để xem lệnh.")
        preview.textColor = words == nil ? look.quiet : look.ink
        let wrong: String? = switch command.problem {
        case .control: L("The name has characters that cannot be typed.", "Tên có ký tự không dùng được.")
        case .dash: L("A name cannot start with a dash.", "Tên không được bắt đầu bằng dấu gạch ngang.")
        case .long: L("The name is too long.", "Tên quá dài.")
        case .empty: touched ? L("The name is missing.", "Còn thiếu tên.") : nil
        case nil: nil
        }
        run.dimmed = words == nil || wall != nil
        say(wall ?? wrong, at: wall == nil ? name : nil)
    }
    override func go() {
        touched = true; draw()
        guard blocked() == nil, let words = command.text else { focusFirst(); return }
        finish()
        onRun(words)
    }
}

/// One name: of a tab, of a folder, or a place to go to.
final class TermNameSheet: TermSheet {
    private let name = NSTextField(), needed: Bool, most: Int, keep: (String) -> String?
    private var pressed = false
    init(_ look: FormLook, _ title: String, _ lead: String, _ old: String, needed: Bool, example: String = L("e.g. Shop", "VD: Bán hàng"), most: Int = 60, keep: @escaping (String) -> String?) {
        self.needed = needed; self.most = most; self.keep = keep
        super.init(look, title)
        let box = dress(name, old, example: example, code: false, says: L("Name", "Tên"))
        lay(lead: lead, [(field(needed ? L("Name *", "Tên *") : L("Name", "Tên"), box), 8, true)], action: L("Save", "Lưu"))
        check()
    }
    override func focusFirst() { _ = makeFirstResponder(name) }
    func controlTextDidChange(_ n: Notification) { check() }
    private var words: String { name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    @discardableResult
    private func check() -> Bool {
        let wrong = needed && words.isEmpty ? L("The name is missing.", "Còn thiếu tên.") : words.count > most || !TermCommand.isLine(words) ? L("The name is too long.", "Tên quá dài.") : nil
        run.dimmed = wrong != nil
        say(pressed || !words.isEmpty ? wrong : nil, at: name)
        return wrong == nil
    }
    override func go() {
        pressed = true
        guard check() else { return focusFirst() }
        if let wrong = keep(words) { return say(wrong) }
        finish()
    }
}

/// One of several (radio) or a switch of its own, with a mark that is not only a colour.
final class TermChoice: NSButton {
    private let look: FormLook, icon: String?, radio: Bool, run: () -> Void
    var on = false { didSet { setAccessibilityValue(on ? 1 : 0); invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// Only its sign, where there is no room for the words.
    var brief = false { didSet { if brief != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } } }
    /// Said beside its sign where there is no room for the words.
    private var short = ""
    func say(_ s: String, short: String, on: Bool) {
        guard s != title || on != self.on || short != self.short else { return }
        title = s; self.short = short; self.on = on
        setAccessibilityLabel(s)
    }
    /// It changes what every key does: on, it has the accent.
    private var strong: Bool { icon == TermKeys.broadcast }
    init(_ title: String, icon: String?, _ look: FormLook, radio: Bool, run: @escaping () -> Void) {
        self.look = look; self.icon = icon; self.radio = radio; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(radio ? .radioButton : .checkBox)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { wantsLayer = true; TermMotion.tap(self); run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    private var words: NSAttributedString { NSAttributedString(string: brief ? short : title, attributes: [.font: look.font(12.5, .medium), .foregroundColor: look.ink]) }
    override var intrinsicContentSize: NSSize { NSSize(width: brief && short.isEmpty ? 38 : (words.size().width + (strong ? 46 : 40)).rounded(.up), height: 30) }
    override func draw(_ dirtyRect: NSRect) {
        let r = look.small == 0 ? 0 : bounds.height / 2, p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on, strong { look.accent.withAlphaComponent(look.dark ? 0.24 : 0.14).setFill(); p.fill() } else if on, radio || brief { look.shade(0.14).setFill(); p.fill() }
        let focused = window?.firstResponder === self
        (focused || on && strong ? look.accent : on ? look.ink : look.edge).setStroke()
        p.lineWidth = focused ? 2 : 1; p.stroke()
        let name = icon ?? (on ? "checkmark.square" : "square")
        if let i = look.icon(name, 11.5, on && strong ? look.accent : on ? look.ink : look.quiet) {
            i.draw(in: NSRect(x: (brief ? 12 : 11) + (14 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if brief, short.isEmpty { return }
        let t = words
        t.draw(at: NSPoint(x: strong ? 34 : 29, y: ((bounds.height - t.size().height) / 2).rounded()))
    }
}

/// Another name for a group of commands.
final class TermFolderSheet: TermSheet {
    private let name = NSTextField(), old: String, groups: [String], keep: (String) -> String?
    private var pressed = false

    init(_ look: FormLook, _ old: String, groups: [String], keep: @escaping (String) -> String?) {
        self.old = old; self.groups = groups; self.keep = keep
        super.init(look, L("Rename group", "Đổi tên nhóm"))
        let box = dress(name, old, example: L("e.g. Docker", "VD: Docker"), code: false, says: L("Group name", "Tên nhóm"))
        lay(lead: L("Its commands stay in it.", "Các lệnh trong nhóm vẫn giữ nguyên."),
            [(field(L("Name *", "Tên nhóm *"), box), 8, true)], action: L("Save", "Lưu"))
        draw()
    }
    override func focusFirst() { _ = makeFirstResponder(name) }
    func controlTextDidChange(_ n: Notification) { draw() }
    private func draw() {
        guard run != nil else { return }
        let p = TermFolder.problem(name.stringValue, among: groups, old: old)
        run.dimmed = p != nil
        let words: String? = switch p {
        case nil: nil
        case .empty: pressed ? L("The name is missing.", "Còn thiếu tên nhóm.") : nil
        case .long: L("The name is too long.", "Tên nhóm quá dài.")
        case .control: L("The name has characters that cannot be used.", "Tên có ký tự không dùng được.")
        case .taken: L("There is a group with this name already.", "Đã có nhóm tên này.")
        }
        say(words, at: name)
    }
    override func go() {
        pressed = true; draw()
        guard TermFolder.problem(name.stringValue, among: groups, old: old) == nil else { return focusFirst() }
        if let wrong = keep(TermFolder.tidied(name.stringValue)) { return say(wrong) }
        finish()
    }
}
