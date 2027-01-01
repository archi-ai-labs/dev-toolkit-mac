import AppKit

// What the terminal's forms on the panel are made of. A field is an outline with its name in it: at the size of the text while it is empty
// and at rest, small and on the line itself, which opens for it, from the moment the keyboard comes to it. Nothing round it moves.

/// A line of a form. It puts what is in it in place for this width, and says how high that is, with the room under it.
protocol TermPart: NSView { func lay(_ w: CGFloat) -> CGFloat }

/// The text itself. It tells when the keyboard comes and goes.
protocol TermTyping: NSTextField { var onFocus: (Bool) -> Void { get set } }
final class TermInput: NSTextField, TermTyping {
    var onFocus: (Bool) -> Void = { _ in }
    override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { onFocus(true) }; return ok }
    override func textDidEndEditing(_ n: Notification) { super.textDidEndEditing(n); left() }
}
/// Dots in place of the letters, and macOS keeps other programs from reading the keys meanwhile. It takes a field of this class for that:
/// a plain one with the same cell ends the app at the first click.
final class TermSecretInput: NSSecureTextField, TermTyping {
    var onFocus: (Bool) -> Void = { _ in }
    override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { onFocus(true) }; return ok }
    override func textDidEndEditing(_ n: Notification) { super.textDidEndEditing(n); left() }
}
extension TermTyping {
    /// It may come right back to the same field.
    fileprivate func left() { DispatchQueue.main.async { [weak self] in if let self, !self.isActive { self.onFocus(false) } } }
    var isActive: Bool { currentEditor() != nil }
    /// Also what an input method has under way.
    var isBlank: Bool { (currentEditor()?.string ?? stringValue).isEmpty }
    func caretToEnd() { currentEditor()?.selectedRange = NSRange(location: stringValue.utf16.count, length: 0) }
}

/// The outline of a field and its name, on its way between its two places.
final class TermFieldSign: NSView {
    /// 0: at rest, in the middle. 1: up, small.
    @objc dynamic var rise: CGFloat = 0 { didSet { needsDisplay = true } }
    var colour = NSColor.labelColor { didSet { if colour != oldValue { needsDisplay = true } } }
    var name: String { didSet { if name != oldValue { needsDisplay = true } } }
    var line: CGFloat = 1
    var edge = NSColor.gray { didSet { needsDisplay = true } }
    private let look: FormLook
    init(_ name: String, _ look: FormLook) { self.name = name; self.look = look; super.init(frame: .zero); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? { key == "rise" ? CABasicAnimation() : super.defaultAnimation(forKey: key) }
    override func draw(_ dirtyRect: NSRect) {
        look.outline(bounds, name, colour, rise: rise, line: line, edge: edge)
    }
}

/// One field with its name in it.
final class TermField: NSView {
    /// With the room over the line for the upper half of the name.
    static let height: CGFloat = 50, head: CGFloat = 7, inset: CGFloat = 12, time = 0.15
    private(set) var input: any TermTyping
    let sign: TermFieldSign
    private let look: FormLook, ghost = NSTextField(labelWithString: "")
    /// Seen while the field is empty and its name is up. `stand`: a name on offer in its place, which is kept if nothing is typed.
    var example: String { didSet { show() } }
    var stand: String? { didSet { if stand != oldValue { show() } } }
    var wrong = false { didSet { if wrong != oldValue { edge() } } }
    var onFocus: (Bool) -> Void = { _ in }
    /// The form is open. Before that a name is simply where it belongs.
    var moves = false
    private(set) var isUp = false
    /// Of a field for a password: the button that shows what was typed.
    private(set) var eye: FormButton?
    private let code: Bool

    init(_ look: FormLook, _ name: String, _ text: String, example: String, code: Bool = false, needed: Bool = false, secret: Bool = false) {
        self.look = look; self.example = example; self.code = code
        sign = TermFieldSign(needed ? name + " *" : name, look)
        input = secret ? TermSecretInput() : TermInput()
        super.init(frame: .zero)
        dress()
        input.stringValue = text
        input.setAccessibilityLabel(name); input.setAccessibilityRequired(needed)
        ghost.font = input.font; ghost.lineBreakMode = .byTruncatingTail; ghost.setAccessibilityElement(false)
        for v in [ghost, input, sign] as [NSView] { addSubview(v) }
        if secret {
            let b = FormButton("", .link, look, icon: "eye") { [weak self] in self?.turnEye() }
            eye = b; addSubview(b)
        }
        show()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private func dress() {
        input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none
        input.font = code ? .monospacedSystemFont(ofSize: 13, weight: .regular) : look.font(13); input.textColor = look.ink
        input.cell?.isScrollable = true; input.cell?.wraps = false; input.cell?.usesSingleLineMode = true
        input.isAutomaticTextCompletionEnabled = false
        input.onFocus = { [weak self] on in self?.show(); self?.onFocus(on) }
    }
    var isHiddenText: Bool { input is TermSecretInput }
    /// The other kind of field in its place, with what was typed and the keyboard.
    private func turnEye() {
        let old = input
        if old.isActive { window?.makeFirstResponder(nil) }
        old.onFocus = { _ in }
        input = isHiddenText ? TermInput() : TermSecretInput()
        dress()
        input.stringValue = old.stringValue; old.stringValue = ""
        input.delegate = old.delegate; input.setAccessibilityLabel(old.accessibilityLabel()); input.setAccessibilityHelp(old.accessibilityHelp())
        input.nextKeyView = old.nextKeyView; old.previousKeyView?.nextKeyView = input
        replaceSubview(old, with: input)
        needsLayout = true; layoutSubtreeIfNeeded()
        show(); focus()
    }

    /// Another name: what is asked for depends on something else in the form.
    func name(_ s: String, needed: Bool) { sign.name = needed ? s + " *" : s; input.setAccessibilityLabel(s) }
    /// The name where it belongs, and what stands in an empty field.
    func show() {
        let up = input.isActive || !input.isBlank || stand != nil
        edge()
        input.setAccessibilityPlaceholderValue(stand.map { eye == nil ? L("Suggested: \($0)", "Gợi ý: \($0)") : L("Saved", "Đã lưu") } ?? example)
        if let eye {
            let tip = isHiddenText ? L("Show what is typed", "Hiện chữ đã nhập") : L("Hide it", "Ẩn chữ")
            eye.image = look.icon(isHiddenText ? "eye" : "eye.slash", 12, look.quiet); eye.hint(tip, look); eye.setAccessibilityLabel(tip)
            eye.isHidden = input.isBlank
        }
        ghost.stringValue = stand ?? example
        ghost.textColor = stand == nil ? look.quiet : FormLook.mix(look.quiet, into: look.ink, 0.45)
        let bare = { [weak self] in if let self { self.ghost.isHidden = !(self.isUp && self.input.isBlank) } }
        guard up != isUp else { if !up || sign.rise == 1 || !input.isBlank { bare() }; return }
        isUp = up
        guard moves, !TermMotion.isOff, window != nil else { sign.rise = up ? 1 : 0; return bare() }
        ghost.isHidden = true
        NSAnimationContext.runAnimationGroup { c in
            c.duration = Self.time; c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            sign.animator().rise = up ? 1 : 0
        } completionHandler: { MainActor.assumeIsolated(bare) }
    }
    private func edge() {
        let on = input.isActive
        sign.line = on ? 1.5 : 1
        sign.edge = wrong ? look.warn : on ? look.accent : look.rim
        sign.colour = wrong ? look.said(look.warn) : on ? look.said(look.accent) : look.quiet
    }
    override func layout() {
        super.layout()
        let w = max(0, bounds.width - Self.inset * 2 - (eye == nil ? 0 : 26)), h = input.intrinsicContentSize.height
        // A text field keeps 2 pt at each side for itself.
        for v in [input, ghost] { v.frame = NSRect(x: Self.inset - 2, y: ((Self.height + Self.head - h) / 2).rounded(), width: w + 4, height: h) }
        sign.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.height)
        eye?.frame = NSRect(x: bounds.width - 36, y: Self.head + ((Self.height - Self.head - 24) / 2).rounded(), width: 28, height: 24)
    }
    /// Anywhere in the box, the name too.
    override func hitTest(_ point: NSPoint) -> NSView? { let v = super.hitTest(point); return v === ghost ? self : v }
    override func mouseDown(with event: NSEvent) { if !input.isActive { focus() } }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }
    func focus() { window?.makeFirstResponder(input); input.caretToEnd() }
}

extension FormLook {
    /// The edge of a field at rest: all there is of it, so it is plain to see. Stronger for who asked macOS for more contrast.
    var rim: NSColor { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? edge : shade(dark ? 0.34 : 0.28) }
    /// A field: its outline, open where the name stands on it. `rise`: how far the name is on its way there from the middle.
    func outline(_ b: NSRect, _ name: String, _ colour: NSColor, rise: CGFloat, line: CGFloat, edge: NSColor) {
        let box = NSRect(x: b.minX, y: b.minY + TermField.head, width: b.width, height: b.height - TermField.head), r = min(small, 9)
        let t = words(name, 13 - 2 * rise, .regular, colour), z = t.size(), room = b.width - TermField.inset * 2, w = min(z.width, room)
        NSGraphicsContext.saveGraphicsState()
        let open = min(1, (rise - 0.35) / 0.35)   // only as the name comes to it
        if open > 0 {
            let half = (w / 2 + 4) * open, all = NSBezierPath(rect: b.insetBy(dx: -1, dy: -1))
            all.appendRect(NSRect(x: TermField.inset + w / 2 - half, y: box.minY - 2, width: half * 2, height: 4)); all.windingRule = .evenOdd; all.addClip()
        }
        let p = NSBezierPath(roundedRect: box.insetBy(dx: line / 2, dy: line / 2), xRadius: r, yRadius: r)
        edge.setStroke(); p.lineWidth = line; p.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let rest = box.midY - z.height / 2, up = box.minY + line / 2 - z.height / 2
        t.draw(in: NSRect(x: TermField.inset, y: rest + (up - rest) * rise, width: room, height: z.height + 1))
    }
    /// This colour as small words in a field: mixed with the ink until it can be read.
    func said(_ c: NSColor) -> NSColor {
        var part: CGFloat = 0, now = c
        while min(Self.contrast(now, field), Self.contrast(now, ground)) < 4.6, part < 1 { part += 0.1; now = Self.mix(ink, into: c, part) }
        return now
    }
}

/// One field or two side by side, and under them what is wrong, in words. A short line fits in the room that is there anyway.
class TermFieldRow: NSView, TermPart {
    static let gap: CGFloat = 14
    let look: FormLook
    private let parts: [(view: NSView, width: CGFloat?)], under = NSTextField(wrappingLabelWithString: "")
    /// Stands at the end of the line under the field.
    private(set) var link: FormButton?
    /// A small wheel before the words: something is being looked at.
    private var spin: TermSpin?
    /// Another field with words of its own comes under it.
    var airy = false
    var spins = false { didSet {
        guard spins != oldValue else { return }
        if spin == nil { let s = TermSpin(); s.controlSize = .mini; spin = s; addSubview(s) }
        spin?.turns = spins; superview?.superview?.needsLayout = true
    } }
    init(_ look: FormLook, _ parts: [(view: NSView, width: CGFloat?)]) {
        self.look = look; self.parts = parts
        super.init(frame: .zero)
        under.font = look.font(11.5); under.isSelectable = false; under.isHidden = true
        for v in parts.map(\.view) + [under] { addSubview(v) }
    }
    convenience init(_ look: FormLook, _ one: NSView) { self.init(look, [(one, nil)]) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    var words: String { under.isHidden ? "" : under.stringValue }
    /// `warns`: something is to be put right; otherwise it is only good to know.
    func say(_ words: String?, warns: Bool = true) {
        under.stringValue = words ?? ""; under.isHidden = words == nil
        under.textColor = warns ? look.warn : look.quiet
        superview?.superview?.needsLayout = true
    }
    func link(_ b: FormButton?) { link?.removeFromSuperview(); link = b; if let b { b.font = look.font(11.5, .medium); addSubview(b) } }
    func lay(_ w: CGFloat) -> CGFloat {
        let gap: CGFloat = 8, fixed = parts.compactMap(\.width).reduce(0, +), n = parts.count { $0.width == nil }
        let share = (w - fixed - gap * CGFloat(parts.count - 1)) / CGFloat(max(1, n))
        var x: CGFloat = 0
        for p in parts { let d = p.width ?? share; p.view.frame = NSRect(x: x, y: 0, width: d, height: TermField.height); x += d + gap }
        guard !under.isHidden else { return TermField.height + Self.gap }
        let side = link.map { $0.isHidden ? 0 : $0.intrinsicContentSize.width } ?? 0, lead: CGFloat = spins ? 17 : 0, room = w - TermField.inset * 2 + 4 - (side > 0 ? side - 2 : 0) - lead
        let h = under.sizeThatFits(NSSize(width: room, height: 400)).height
        spin?.frame = NSRect(x: TermField.inset, y: TermField.height + 5, width: 12, height: 12)
        under.frame = NSRect(x: TermField.inset - 2 + lead, y: TermField.height + 3, width: room, height: h)
        // Its letters end where the text of the field does; its height is no more than the line has room for.
        link?.frame = NSRect(x: w - TermField.inset - side + 6, y: TermField.height, width: side, height: 21)
        return TermField.height + max(Self.gap, h + (link == nil && !airy ? 5 : 11))
    }
}

/// A field for a name that fills itself. The best name stands in it, quietly, until something is typed; two more are under it, as plain
/// lines. A click puts one in the field, and the one that was there takes its place.
final class TermNameRow: TermFieldRow {
    let field: TermField, namer = TermNamer()
    private(set) var lines: [TermNameLine] = []
    /// As they stand: the first in the field, the others under it.
    private var order: [String] = []
    /// It was opened without a name. One that has a name already keeps no room for others.
    private let bare: Bool
    /// It was put there by a click, not typed.
    private var picked: String?
    /// A name was taken, or others came: the form looks at itself again, and calls `draw`.
    var onPick: () -> Void = {}

    init(_ look: FormLook, _ field: TermField) {
        self.field = field; bare = field.input.isBlank
        super.init(look, [(field, nil)])
        lines = (1..<TermNaming.most).map { i in TermNameLine(look) { [weak self] in self?.take(i) } }
        lines.forEach(addSubview)
        namer.onChange = { [weak self] in self?.onPick() }
    }
    required init?(coder: NSCoder) { nil }
    /// Nothing was typed.
    var isOpen: Bool { field.input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// What is kept: what was typed, else the name on offer.
    var value: String { isOpen ? order.first ?? "" : field.input.stringValue }

    func draw() {
        if !isOpen, field.input.stringValue != picked { picked = nil }
        if Set(order) != Set(namer.names) {
            order = namer.names
            if let picked, !order.contains(picked) { order.insert(picked, at: 0) } else if let picked, let i = order.firstIndex(of: picked) { order.swapAt(0, i) }
        }
        field.stand = isOpen ? order.first : nil
        // Someone who types a name of their own is left in peace.
        let rest = isOpen || picked != nil ? Array(order.dropFirst()) : []
        for (i, l) in lines.enumerated() { l.name = bare && words.isEmpty && rest.indices.contains(i) ? rest[i] : "" }
    }
    private func take(_ i: Int) {
        guard order.indices.contains(i) else { return }
        order.swapAt(0, i)
        picked = order[0]; field.input.stringValue = order[0]
        field.show(); field.focus()
        onPick()
    }
    /// The room for the other names is there from the start: nothing under it moves when they come or go.
    override func lay(_ w: CGFloat) -> CGFloat {
        let h = super.lay(w)
        guard namer.mode != .off, bare else { return h }
        for (i, l) in lines.enumerated() { l.frame = NSRect(x: 0, y: TermField.height + 3 + CGFloat(i) * TermNameLine.height, width: w, height: TermNameLine.height) }
        return max(h, TermField.height + 3 + CGFloat(lines.count) * TermNameLine.height + 12)
    }
}

/// One more name: plain words in line with the text of the field, and all of the line is the button.
final class TermNameLine: NSButton {
    static let height: CGFloat = 25
    private let look: FormLook, run: () -> Void
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    /// Empty: there is none.
    var name = "" { didSet { guard name != oldValue else { return }; isHidden = name.isEmpty; toolTip = name; setAccessibilityLabel(L("Use the name \(name)", "Dùng tên \(name)")); needsDisplay = true } }
    init(_ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.run = run
        super.init(frame: .zero)
        title = ""; isBordered = false; focusRingType = .none; isHidden = true
        target = self; action = #selector(pressed)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewDidHide() { super.viewDidHide(); hovering = false }
    override func draw(_ dirtyRect: NSRect) {
        let focused = window?.firstResponder === self, lit = hovering || isHighlighted || focused, r = min(look.small, 7)
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.ink.withAlphaComponent(isHighlighted ? 0.1 : 0.05).setFill(); shape.fill() }
        if focused { look.accent.setStroke(); shape.lineWidth = 1.5; shape.stroke() }
        let t = look.words(name, 13, .regular, lit ? look.ink : look.quiet), h = t.size().height
        t.draw(in: NSRect(x: TermField.inset, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - TermField.inset * 2, height: h + 1))
    }
}

/// A field that opens a menu: its name, what is chosen, and an arrow.
final class TermPicker: NSButton {
    private let look: FormLook, name: String, items: () -> [TermChoiceItem]
    private var detail = ""
    private var open = false { didSet { needsDisplay = true } }
    init(_ look: FormLook, _ name: String, items: @escaping () -> [TermChoiceItem]) {
        self.look = look; self.name = name; self.items = items
        super.init(frame: .zero)
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(.popUpButton); setAccessibilityLabel(name)
    }
    required init?(coder: NSCoder) { nil }
    func show(_ s: String, detail: String) {
        title = s; self.detail = detail
        toolTip = detail.isEmpty ? s : detail + "/" + s
        setAccessibilityValue(toolTip); needsDisplay = true
    }
    /// ⌘V while the keyboard is here; and something is held over the form that would be put here.
    var onPaste: (() -> Void)?
    var isAimed = false { didSet { if isAimed != oldValue { needsDisplay = true } } }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard let onPaste, window?.firstResponder === self, e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers == "v" else { return super.performKeyEquivalent(with: e) }
        onPaste(); return true
    }
    @objc private func pressed() {
        guard !open else { return }
        window?.makeFirstResponder(self)
        open = true
        TermMenu.open(items(), under: self, width: bounds.width, look) { [weak self] in self?.open = false }
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76, 125].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func draw(_ dirtyRect: NSRect) {
        let on = open || isAimed || window?.firstResponder === self, top = TermField.head
        look.outline(bounds, name, on ? look.said(look.accent) : look.quiet, rise: 1, line: on ? 1.5 : 1, edge: on ? look.accent : look.rim)
        look.put(open ? "chevron.up" : "chevron.down", 10, look.quiet, in: NSRect(x: bounds.width - 28, y: top, width: 16, height: bounds.height - top))
        let x = TermField.inset, w = bounds.width - x - 34
        let t = look.words(title, 13, .regular, look.ink), h = t.size().height
        t.draw(in: NSRect(x: x, y: ((bounds.height + top - h) / 2).rounded(), width: w, height: h + 1))
    }
}
