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

/// A button on an opened card, or a line of its menu.
struct TermDeed {
    var name: String, icon: String, says = "", apart = false
    /// Its name on a small button.
    var brief: String?
    var run: () -> Void
}

/// What a card shows and offers. Two are the same when they look the same.
struct TermCardFace {
    var name: String, code: String
    /// What is still to be typed after it, in a word.
    var asks = ""
    /// A small sign after the name.
    var mark: String?
    /// The command comes first, and this below it.
    var under: String?
    /// Said under the command once it is open.
    var note: String?
    /// Said on the line too while it is pointed at: it can be run from there.
    var warns: String?
    /// One press on the line itself, while it is pointed at: run, paste, and what else there is.
    var quick: [TermDeed] = []
    /// On the opened card, the main one first; and what a right click has.
    var acts: [TermDeed] = [], menu: [TermDeed] = []
}

/// One command: what it is for, and under it the command as it is typed, with a mark where a name is still to come. A click opens it in
/// its place, with the whole command and its buttons; it never runs or types anything by itself. A right click has the rest.
final class TermCard: NSButton {
    let face: TermCardFace
    private let look: FormLook
    var onTurn: () -> Void = {}
    private var buttons: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showQuick() } }
    private var quick: [TermQuick] = [], lift: TermLift?
    /// Pointed at, or the keyboard is here: the buttons, and the whole command where it did not fit. That lies over the lines below for
    /// the moment; no line moves, and the line under the pointer is always the one that is lit.
    private var isUp: Bool { let here = window?.firstResponder; return !isOpen && !face.quick.isEmpty && (hovering || here === self || quick.contains { $0 === here }) }
    private func showQuick() {
        guard !face.quick.isEmpty else { return }
        let on = isUp
        if on, quick.isEmpty {
            let l = TermLift { [weak self] in self?.drawLift($0) }
            lift = l; addSubview(l)
            quick = face.quick.map { q in
                let b = TermQuick(q, main: q.icon == "play", look)
                // A tip would lie over the command that is being read; a sign alone needs one.
                if b.title.isEmpty { b.hint(q.name, look) } else { b.setAccessibilityHelp(q.says) }
                b.setAccessibilityLabel(q.name + ", " + face.name)
                b.onLeave = { [weak self] in self?.showQuickSoon() }
                addSubview(b)
                return b
            }
        }
        for v in quick as [NSView] + [lift].compactMap({ $0 }) { v.isHidden = !on }
        clipsToBounds = false; if let list = superview as? TermList { if on { list.top = self } else if list.top === self { list.top = nil } }
        needsLayout = true; needsDisplay = true
    }
    /// After the keyboard has moved on.
    private func showQuickSoon() { if !face.quick.isEmpty { DispatchQueue.main.async { [weak self] in self?.showQuick() } } }
    /// Without a name the command is all there is to show.
    private var isBare: Bool { face.name == face.code && face.under == nil }
    static let height: CGFloat = 46, bareHeight: CGFloat = 30
    /// Room under the last line of a list, for what shows below it while it is pointed at.
    static let below: CGFloat = 48
    private static let inset: CGFloat = 12, foot: CGFloat = 32
    /// What is pointed at reaches a little over its line on both sides, so that the buttons stand free in it and no word has to move.
    static let air: CGFloat = 6
    /// Between two lines of a list: clear to see, and enough that a command on two lines ends before the next one.
    static let apart: CGFloat = 22
    var isOpen = false { didSet { if isOpen != oldValue { turned() } } }

    init(_ face: TermCardFace, _ look: FormLook) {
        self.look = look; self.face = face
        super.init(frame: .zero)
        title = face.name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        if face.quick.isEmpty { hint(L("Click to see all of it", "Bấm để xem đầy đủ"), look) }
        setAccessibilityLabel([face.name, face.under ?? face.code + face.asks, face.note ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityExpanded(false)
        setAccessibilityCustomActions((face.acts + face.menu).map { t in NSAccessibilityCustomAction(name: t.name) { t.run(); return true } })
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { onTurn() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 36 where e.modifierFlags.contains(.control): openMenu()
        case 36, 76: performClick(nil)
        case 53 where isOpen: window?.makeFirstResponder(self); onTurn()
        default: super.keyDown(with: e)
        }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; showQuickSoon(); scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; showQuickSoon(); return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with e: NSEvent) { if e.modifierFlags.contains(.control) { rightMouseDown(with: e) } else { super.mouseDown(with: e) } }
    override func rightMouseDown(with e: NSEvent) { openMenu(at: convert(e.locationInWindow, from: nil)) }
    private func openMenu(at p: NSPoint? = nil) {
        TermMenu.open(face.menu.map { a in TermChoiceItem(title: a.name, icon: a.icon, apart: a.apart, run: a.run) }, under: p == nil ? buttons.last ?? self : self, at: p, look)
    }
    override func accessibilityPerformShowMenu() -> Bool { openMenu(); return true }
    override func accessibilityChildren() -> [Any]? { isOpen ? buttons : quick.filter { !$0.isHidden } }

    private func turned() {
        if face.quick.isEmpty { hint(isOpen ? "" : L("Click to see all of it", "Bấm để xem đầy đủ"), look) }
        setAccessibilityExpanded(isOpen); showQuick()
        if isOpen, buttons.isEmpty {
            buttons = face.acts.enumerated().map { i, a in
                let b = FormButton(a.name, i == 0 && face.quick.isEmpty ? .primary : .plain, look, run: a.run)
                b.hint(a.says, look)
                return b
            }
            if !face.menu.isEmpty {
                let more = FormButton("", .link, look, icon: "ellipsis") { [weak self] in self?.openMenu() }
                more.hint(L("More", "Thêm lựa chọn"), look); more.setAccessibilityLabel(L("More", "Thêm lựa chọn"))
                buttons.append(more)
            }
            buttons.forEach(addSubview)
        }
        for b in buttons { b.isHidden = !isOpen }
        needsLayout = true; needsDisplay = true
    }
    /// The keyboard goes to the button that only types it, never to the one that runs.
    func focusSafe() { window?.makeFirstResponder(face.acts.count > 1 ? buttons[1] : buttons.first ?? self) }

    // MARK: Its size and its looks

    /// All of the command, as it is typed, on as many lines as it takes.
    private var whole: NSAttributedString {
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byWordWrapping; st.lineSpacing = 2
        let mono = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        let s = NSMutableAttributedString(string: face.code, attributes: [.font: mono, .foregroundColor: look.ink, .paragraphStyle: st])
        if !face.asks.isEmpty { s.append(NSAttributedString(string: face.asks == "…" ? "…" : "‹\(face.asks)›", attributes: [.font: mono, .foregroundColor: look.quiet, .paragraphStyle: st])) }
        return s
    }
    private func tall(_ s: NSAttributedString, _ w: CGFloat) -> CGFloat { s.boundingRect(with: NSSize(width: max(40, w), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height.rounded(.up) }
    private func notes(_ s: String, _ c: NSColor? = nil) -> NSAttributedString {
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: s, attributes: [.font: look.font(12), .foregroundColor: c ?? look.quiet, .paragraphStyle: st])
    }
    private func parts(_ w: CGFloat) -> (name: NSRect, under: NSRect, well: NSRect, note: NSRect, foot: CGFloat, all: CGFloat) {
        let m = Self.inset, inner = w - m * 2
        var y: CGFloat = 10
        func row(_ h: CGFloat, _ gap: CGFloat) -> NSRect { let r = NSRect(x: m, y: y, width: inner, height: h); if h > 0 { y += h + gap }; return r }
        let name = row(face.name == face.code ? 0 : 18, 3), under = row(face.under == nil ? 0 : 16, 5)
        let well = row(tall(whole, inner - 20) + 16, 8), note = row(face.note.map { tall(notes($0), inner) } ?? 0, 8)
        return (name, under, well, note, y + 2, y + 2 + Self.foot + m)
    }
    /// So tall in this width. `flat`: while it is shut.
    func height(in w: CGFloat, flat: CGFloat) -> CGFloat { isOpen ? parts(w).all : flat }

    override func layout() {
        super.layout()
        var edge = bounds.width - Self.air - 3
        for b in quick.reversed() { let s = b.intrinsicContentSize; b.frame = NSRect(x: edge - s.width, y: quickTop, width: s.width, height: s.height); edge -= s.width + Self.air }
        if let lift, !lift.isHidden { let r = NSRect(x: 0, y: -Self.air, width: bounds.width, height: max(bounds.height - 1, liftText().all) + Self.air * 2); if lift.frame != r { lift.frame = r }; lift.needsDisplay = true; if let list = superview as? TermList, list.top === self { list.clear(convert(r, to: list)) } }
        guard isOpen else { return }
        let y = parts(bounds.width).foot
        var x = Self.inset
        // A long name on the first one takes its room from the next, never from the menu's place.
        let end = bounds.width - Self.inset - (buttons.last?.title.isEmpty == true ? 40 : 0)
        for b in buttons {
            let menu = b.title.isEmpty, w = menu ? 32 : min(b.intrinsicContentSize.width, max(48, end - x))
            b.frame = NSRect(x: menu ? bounds.width - Self.inset - w : x, y: y, width: w, height: Self.foot)
            x += w + 8
        }
    }

    /// The name with the command under it, on no ground of its own until it is pointed at: a list, not a wall of boxes.
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, isOpen ? 10 : 7), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r), focused = window?.firstResponder === self
        if isOpen { look.shade(0.06).setFill(); box.fill() } else if hovering || isHighlighted { look.shade(isHighlighted ? 0.13 : 0.08).setFill(); box.fill() }
        if focused { look.accent.setStroke(); box.lineWidth = 2; box.stroke() } else if isOpen { look.shade(0.16).setStroke(); box.lineWidth = 1; box.stroke() }
        if isOpen { drawOpen() } else if !isUp { drawLine() }
    }
    private func drawOpen() {
        let p = parts(bounds.width)
        if p.name.height > 0 { look.words(face.name, 13.5, .semibold, look.ink).draw(in: p.name) }
        if let under = face.under { look.words(under, 11.5, .regular, look.quiet).draw(in: p.under) }
        look.well.setFill(); NSBezierPath(roundedRect: p.well, xRadius: min(look.small, 7), yRadius: min(look.small, 7)).fill()
        whole.draw(with: p.well.insetBy(dx: 10, dy: 8), options: [.usesLineFragmentOrigin, .usesFontLeading])
        if let note = face.note { notes(note).draw(with: p.note, options: [.usesLineFragmentOrigin, .usesFontLeading]) }
    }
    private var quickTop: CGFloat { isBare ? 4 : 1 }
    /// The line with all of its words, each on as many lines as it takes; the buttons keep the top right corner.
    private func liftText() -> (rows: [(NSAttributedString, NSRect)], all: CGFloat) {
        let m: CGFloat = 11, w = bounds.width - m * 2, side = quick.map { $0.intrinsicContentSize.width + Self.air }.reduce(0, +)
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byWordWrapping
        let quiet = look.on(lit).quiet
        func code(_ c: NSColor, _ size: CGFloat) -> NSAttributedString {
            let f = NSFont.monospacedSystemFont(ofSize: size, weight: .regular), s = NSMutableAttributedString(string: face.code.trimmingCharacters(in: .whitespaces), attributes: [.font: f, .foregroundColor: c, .paragraphStyle: st])
            if !face.asks.isEmpty { s.append(NSAttributedString(string: face.asks == "…" ? " …" : " ‹\(face.asks)›", attributes: [.font: f, .foregroundColor: quiet, .paragraphStyle: st])) }
            return s
        }
        func name(_ s: String) -> NSAttributedString {
            let st = NSMutableParagraphStyle(); st.lineBreakMode = .byWordWrapping
            return NSAttributedString(string: s, attributes: [.font: look.font(13, .medium), .foregroundColor: look.ink, .paragraphStyle: st])
        }
        var rows: [(NSAttributedString, NSRect)] = [], y: CGFloat = isBare ? 7 : 4
        func put(_ s: NSAttributedString, _ w: CGFloat, least: CGFloat) { let h = max(least, tall(s, w)); rows.append((s, NSRect(x: m, y: y, width: w, height: h))); y += h }
        let beside = max(60, w - side - 4), under = quickTop + (quick.map(\.intrinsicContentSize.height).max() ?? 0) + 4
        /// The first line stops at the buttons, the others have all of the width.
        func wrap(_ s: NSAttributedString, least: CGFloat) {
            let n = CTTypesetterSuggestLineBreak(CTTypesetterCreateWithAttributedString(s), 0, Double(beside))
            guard n > 0, n < s.length else { return put(s, beside, least: least) }
            put(s.attributedSubstring(from: NSRange(location: 0, length: n)), beside + 4, least: least); y = max(y, under)
            put(s.attributedSubstring(from: NSRange(location: n, length: s.length - n)), w, least: 15)
        }
        if isBare { wrap(code(look.ink, 11.5), least: 15) }
        else if let more = face.under { wrap(code(look.ink, 12), least: 18); put(notes(more, quiet), w, least: 15) }
        else {
            put(name(face.name), beside, least: 18); y += 5
            put(code(look.ink, 11.5), w, least: 15)
        }
        if let warns = face.warns { y += 2; put(notes(warns, quiet), w, least: 15) }
        return (rows, y + 3)
    }
    private var lit: NSColor { look.shade(0.09) }
    private func drawLift(_ r: NSRect) {
        let box = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: min(look.small, 7), yRadius: min(look.small, 7))
        lit.setFill(); box.fill()
        look.shade(0.2).setStroke(); box.lineWidth = 1; box.stroke()   // its end is to be seen over the lines round it
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        for (s, r) in liftText().rows { s.draw(with: r.offsetBy(dx: 0, dy: Self.air), options: [.usesLineFragmentOrigin, .usesFontLeading]) }
    }
    private func drawLine() {
        let room = bounds.width - 22
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
        if !isBare {
            let name = face.under == nil ? look.words(title, 13, .medium, look.ink) : NSAttributedString(string: face.code, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: look.ink, .paragraphStyle: st]), wide = min(name.size().width + 1, max(0, room - (face.mark == nil ? 0 : 20)))
            name.draw(in: NSRect(x: 11, y: 4, width: wide, height: 18))
            if let mark = face.mark { look.put(mark, 10, look.quiet, in: NSRect(x: 11 + wide + 5, y: 4, width: 14, height: 17)) }
        }
        if let under = face.under { return look.words(under, 11.5, .regular, look.quiet).draw(in: NSRect(x: 11, y: 27, width: room, height: 16)) }
        let mid: CGFloat = isBare ? bounds.midY : 34
        let c = NSAttributedString(string: face.code.trimmingCharacters(in: .whitespaces), attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), .foregroundColor: isBare ? look.ink : look.quiet, .paragraphStyle: st]), s = c.size()
        let ask = look.words(face.asks, 10.5, .medium, look.quiet), pill = face.asks.isEmpty ? 0 : min(ask.size().width + 12, room * 0.5), long = min(s.width + 1, room - (pill > 0 ? pill + 6 : 0))
        c.draw(in: NSRect(x: 11, y: (mid - s.height / 2).rounded(), width: long, height: s.height))
        guard pill > 0 else { return }
        let p = NSRect(x: 11 + long + 6, y: mid - 7.5, width: pill, height: 15), edge = NSBezierPath(roundedRect: p.insetBy(dx: 0.5, dy: 0.5), xRadius: min(look.small, 4), yRadius: min(look.small, 4))
        edge.setLineDash([3, 2], count: 2, phase: 0); look.edge.setStroke(); edge.stroke()
        ask.draw(in: NSRect(x: p.minX + 6, y: (p.midY - ask.size().height / 2).rounded(), width: p.width - 10, height: ask.size().height))
    }

    /// One of the cards in `list` opens and the one before it shuts; the lines below move over. `opened` is the one that is open after it.
    static func turn(_ c: TermCard, in list: NSView, _ opened: inout NSUserInterfaceItemIdentifier?, _ lay: () -> Void) {
        opened = opened == c.identifier ? nil : c.identifier
        let now = opened
        TermFoldHead.fold(in: list) {
            for v in list.subviews { if let v = v as? TermCard { v.isOpen = v.identifier == now } }
            lay()
        }
        if now != nil { c.scrollToVisible(c.bounds) }
    }
}

/// The picture of a line that is pointed at. It can be taller than its line, and takes no clicks: those below are for the lines there.
private final class TermLift: NSView {
    private let paint: (NSRect) -> Void
    init(_ paint: @escaping (NSRect) -> Void) { self.paint = paint; super.init(frame: .zero); wantsLayer = true; setAccessibilityElement(false) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { paint(bounds) }
}

/// A small button on a line, in greys so that it does not shout: Run a little stronger than Paste, the rest only a sign.
final class TermQuick: NSButton {
    private let look: FormLook, main: Bool, icon: String, run: () -> Void
    var onLeave: () -> Void = {}
    private var hovering = false { didSet { needsDisplay = true } }
    init(_ d: TermDeed, main: Bool, _ look: FormLook) {
        self.look = look; self.main = main; icon = d.icon; run = d.run
        super.init(frame: .zero)
        title = d.brief ?? ""; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { TermMotion.tap(self); run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; onLeave(); return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    private var words: NSAttributedString { look.words(title, 11.5, main ? .semibold : .medium, look.ink) }
    override var intrinsicContentSize: NSSize { NSSize(width: title.isEmpty ? 24 : (words.size().width + 20).rounded(.up), height: 22) }
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 6), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r), press = isHighlighted ? 0.06 : hovering ? 0.04 : 0
        if !title.isEmpty || press > 0 { look.shade((main ? 0.19 : 0.14) + press).setFill(); box.fill() }
        if title.isEmpty { look.put(icon, 11, look.ink, in: bounds) } else { let s = words.size(); words.draw(at: NSPoint(x: ((bounds.width - s.width) / 2).rounded(), y: ((bounds.height - s.height) / 2).rounded())) }
        if window?.firstResponder === self { look.accent.setStroke(); let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: max(0, r - 2), yRadius: max(0, r - 2)); p.lineWidth = 1.5; p.stroke() }
    }
}

/// What can be done with a command from a card.
@MainActor
struct TermCardActs {
    var run: (TermCommand) -> Void = { _ in }, paste: (TermCommand) -> Void = { _ in }
    /// Where there is no terminal: opens it to edit, or keeps it.
    var keep: (TermCommand) -> Void = { _ in }
    /// `mine`: one of the person's own. `types`: there is a terminal to type into. `screens`: so many get it at once, said before the click.
    func face(_ c: TermCommand, name: String, asks: String = "", mine: Bool, types: Bool, screens: Int = 0) -> TermCardFace {
        var f = TermCardFace(name: name, code: c.text, asks: asks)
        let changes = TermRecipe.all.contains { $0.changes && $0.text == c.text } ? L("Changes something on that machine.", "Lệnh này có thay đổi trên máy đó.") : nil
        guard types else {
            f.acts = [mine ? TermDeed(name: L("Edit", "Sửa"), icon: "pencil") { keep(c) } : TermDeed(name: L("Save", "Lưu"), icon: "star") { keep(c) }]
            f.note = changes
            return f
        }
        let many = screens > 1
        let put = TermDeed(name: L("Paste", "Dán"), icon: "text.insert", says: many ? L("Typed at the prompt of \(screens) screens; you press Return", "Gõ sẵn vào dòng lệnh của \(screens) màn, bạn nhấn Return") : L("Typed at the prompt; you press Return", "Gõ sẵn vào dòng lệnh, bạn nhấn Return"), brief: many ? L("Paste in \(screens)", "Dán \(screens) màn") : L("Paste", "Dán")) { paste(c) }
        if c.isWhole {
            f.acts = [TermDeed(name: many ? L("Run in \(screens) screens", "Chạy trên \(screens) màn") : L("Run", "Chạy"), icon: "play", says: many ? L("Runs it in all \(screens) screens now", "Chạy ngay trên cả \(screens) màn") : L("Runs it in the terminal now", "Chạy ngay trong terminal"), brief: many ? L("Run in \(screens)", "Chạy \(screens) màn") : L("Run", "Chạy")) { run(c) }, put]
            f.note = changes
        } else {
            f.acts = [put]
            f.note = [changes, L("Paste it, then type the rest.", "Dán rồi gõ tiếp phần còn thiếu.")].compactMap { $0 }.joined(separator: " ")
        }
        f.quick = f.acts; f.warns = changes
        return f
    }
}

extension TermDeed {
    static func copy(_ s: String) -> TermDeed { TermDeed(name: L("Copy", "Chép"), icon: "doc.on.doc") { let p = NSPasteboard.general; p.clearContents(); p.setString(s, forType: .string) } }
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
    /// What can be done with the group: `add` and the menu's button stand on the line while it is pointed at, and a right click has the menu.
    private let add: TermDeed?, offers: [TermDeed]
    private var tools: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showTools() } }
    static let height: CGFloat = 34

    /// `says`: how many, e.g. "3 commands".
    init(_ name: String, key: String, says: String, open: Bool, add: TermDeed? = nil, menu: [TermDeed] = [], _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.key = key; self.says = says; self.open = open; self.add = add; offers = menu; self.run = run
        super.init(frame: .zero)
        title = name; isBordered = false; focusRingType = .none; wantsLayer = true
        target = self; action = #selector(pressed)
        hint(open ? L("Fold", "Gập lại") : L("Unfold", "Mở ra"), look)
        setAccessibilityRole(.disclosureTriangle)
        setAccessibilityLabel(name + ", " + says)
        setAccessibilityExpanded(open); setAccessibilityValue(open ? 1 : 0)
        setAccessibilityCustomActions(([add].compactMap { $0 } + menu).map { t in NSAccessibilityCustomAction(name: t.name) { t.run(); return true } })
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
        case 36 where e.modifierFlags.contains(.control) && !offers.isEmpty: openMenu()
        case 36, 76: performClick(nil)
        case 123 where open, 124 where !open: performClick(nil)
        default: super.keyDown(with: e)
        }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; showToolsSoon(); scrollToVisible(bounds); return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; showToolsSoon(); return true }
    override func mouseDown(with e: NSEvent) { if e.modifierFlags.contains(.control), !offers.isEmpty { rightMouseDown(with: e) } else { super.mouseDown(with: e) } }
    override func rightMouseDown(with e: NSEvent) { if offers.isEmpty { super.rightMouseDown(with: e) } else { openMenu(at: convert(e.locationInWindow, from: nil)) } }
    private func openMenu(at p: NSPoint? = nil) {
        TermMenu.open(offers.map { a in TermChoiceItem(title: a.name, icon: a.icon, apart: a.apart, run: a.run) }, under: p == nil ? tools.last ?? self : self, at: p, look)
    }
    override func accessibilityPerformShowMenu() -> Bool { guard !offers.isEmpty else { return false }; openMenu(); return true }
    private func showTools() {
        guard !offers.isEmpty else { return }
        let here = window?.firstResponder as? NSView, on = hovering || here === self || tools.contains { $0 === here }
        if on, tools.isEmpty {
            let more = TermDeed(name: L("More", "Thêm lựa chọn"), icon: "ellipsis") { [weak self] in self?.openMenu() }
            tools = [add, more].compactMap { $0 }.map { t in
                let b = FormButton("", .link, look, icon: t.icon, run: t.run)
                b.hint(t.name, look); b.setAccessibilityLabel(t.name + ", " + title)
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
    override func layout() { super.layout(); for (i, b) in tools.enumerated() { b.frame = NSRect(x: bounds.width - 30 - CGFloat(tools.count - i) * 28, y: 4, width: 28, height: 26) } }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 7), box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.shade(isHighlighted ? 0.12 : 0.07).setFill(); box.fill() }
        if window?.firstResponder === self { look.accent.setStroke(); box.lineWidth = 2; box.stroke() }
        look.put(open ? "chevron.down" : "chevron.right", 10, look.quiet, in: NSRect(x: bounds.width - 24, y: 0, width: 16, height: bounds.height))
        let n = look.words(says, 12, .regular, look.quiet), t = look.words(title, 13, .semibold, look.ink), h = t.size().height
        let busy = tools.first.map { !$0.isHidden } ?? false, x = bounds.width - 30 - (busy ? CGFloat(tools.count) * 28 : n.size().width)
        if !busy { n.draw(at: NSPoint(x: x, y: ((bounds.height - n.size().height) / 2).rounded())) }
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
    var acts = TermCardActs()
    var onKeep: (TermRecipe) -> Void = { _ in }, onEdit: (TermCommand) -> Void = { _ in }, onName: (TermCommand) -> Void = { _ in }, onRemove: (TermCommand) -> Void = { _ in }
    /// The library has some of what was searched for among the person's own: to it, with the same words.
    var onLibrary: (String) -> Void = { _ in }
    /// A new command in this group; another name for the group; the group goes.
    var onAdd: (String) -> Void = { _ in }, onRename: (String) -> Void = { _ in }, onUngroup: (String) -> Void = { _ in }
    /// There is a terminal to type into.
    var types: Bool { didSet { if types != oldValue { fill() } } }
    /// So many screens get a command that is run or pasted; under 2: only the one in front.
    var screens = 0 { didSet { if screens != oldValue { fill() } } }
    private enum Block { case empty(NSView), head(NSView), tiles([NSView]), cards([NSView], CGFloat, CGFloat) }
    private let look: FormLook, library: Bool, aside: Bool, scroll = NSScrollView(), list = TermList(), none = NSTextField(wrappingLabelWithString: "")
    private var blocks: [Block] = [], cards: [TermCard] = []
    private(set) var group: String?, words = ""
    private var saved: [TermCommand] = [], folders: [String] = [], folds = TermFolds()
    /// The card that shows all of its command.
    private var opened: NSUserInterfaceItemIdentifier?

    /// `aside`: on the panel.
    init(_ look: FormLook, types: Bool, library: Bool = false, aside: Bool = false) {
        self.look = look; self.types = types; self.library = library; self.aside = aside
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

    func show(_ commands: [TermCommand], folders all: [String]) {
        let list = TermCommand.inOrder(commands), now = TermFolds.saved()
        if list != saved || now != folds || all != folders { folds = now; saved = list; folders = all; fill() }
    }
    func sorted() { fill(); TermMotion.turn(scroll) }
    func find(_ s: String) { let w = s.trimmingCharacters(in: .whitespaces); if w != words { words = w; fill(); scroll.contentView.scroll(to: .zero) } }
    /// At the subjects again, whatever it was left at.
    func start() { if group != nil { group = nil; fill(); scroll.contentView.scroll(to: .zero) } }
    /// As another one was: the same page, drawn anew.
    func follow(_ other: TermDeck) { group = other.group; words = other.words; opened = other.opened; fill() }
    /// Out of a subject. False when there is nowhere to go back to.
    func back() -> Bool {
        guard group != nil, words.isEmpty else { return false }
        go(nil, forward: false)
        return true
    }
    private func go(_ g: String?, forward: Bool) {
        let held = window?.firstResponder is TermTile || (window?.firstResponder as? NSView)?.isDescendant(of: list) == true
        group = g; opened = nil
        fill(); layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: .zero)
        if held { focusFirst() }
        TermMotion.push(scroll, forward: forward)
    }
    /// Return in the field: the first one opens, and the keyboard is on Paste, so Return once more types it.
    func pressFirst() {
        guard let c = cards.first else { link?.performClick(nil); return }
        if !c.isOpen { turn(c) }
        c.focusSafe()
    }
    private func turn(_ c: TermCard) { TermCard.turn(c, in: list, &opened) { needsLayout = true; layoutSubtreeIfNeeded() } }
    /// The name of a group is typed in its heading. False: the heading is not there.
    func name(folder g: String, _ field: TermInPlace) -> Bool {
        guard let h = list.subviews.first(where: { ($0 as? TermFoldHead)?.key == "commands/" + g }), !isHiddenOrHasHiddenAncestor else { return false }
        layoutSubtreeIfNeeded(); h.scrollToVisible(h.bounds)
        field.frame = NSRect(x: 2, y: h.frame.minY + 2, width: h.frame.width - 4, height: h.frame.height - 4); field.autoresizingMask = .width
        list.addSubview(field); field.begin()
        return true
    }
    /// It is seen: out of its fold, and in sight.
    func reveal(folder g: String) {
        guard !library, let h = list.subviews.first(where: { ($0 as? TermFoldHead)?.key == "commands/" + g }) else { return }
        layoutSubtreeIfNeeded(); h.scrollToVisible(h.bounds)
    }
    /// A command that was just saved: out of its fold, and in sight. What is searched for stays.
    func reveal(command id: String) {
        guard !library, !aside || isLive, let c = saved.first(where: { $0.id == id }) else { return }
        if words.isEmpty, !c.group.isEmpty { var f = TermFolds.saved(); f.forget("commands/" + c.group); if f != folds { f.save(); folds = f; fill() } }
        layoutSubtreeIfNeeded()
        if let v = cards.first(where: { $0.identifier?.rawValue == "card " + id }) { v.scrollToVisible(v.bounds.insetBy(dx: 0, dy: -24)); TermMotion.tap(v) }
    }
    func focusFirst() { if let v = list.inOrder.first(where: { $0 is TermCard || $0 is TermTile || $0 is TermFoldHead }) ?? link { window?.makeFirstResponder(v) } }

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
            let shown = searching ? Set(mine.map(\.group)) : Set(mine.map(\.group) + folders)
            for g in shown.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
                if !searching, !g.isEmpty {
                    let key = "commands/" + g, open = TermFolds.saved().isOpen(key)
                    let h = TermFoldHead(g, key: key, says: Self.count(mine.count { $0.group == g }), open: open,
                                         add: TermDeed(name: L("Add a command to this group", "Thêm lệnh vào nhóm này"), icon: "plus") { [weak self] in self?.onAdd(g) }, menu: menu(folder: g), look) { [weak self] in self?.fold(key) }
                    h.identifier = .init("head " + key)
                    blocks.append(.head(h)); list.addSubview(h)
                    if !open { continue }
                    if !mine.contains(where: { $0.group == g }) {
                        let b = FormButton(L("Add a command", "Thêm lệnh"), .link, look, icon: "plus") { [weak self] in self?.onAdd(g) }
                        b.setAccessibilityLabel(b.title + ", " + g)
                        blocks.append(.empty(b)); list.addSubview(b)
                        continue
                    }
                }
                put(order(mine.filter { $0.group == g && $0.name.isEmpty }).map(card), TermCard.bareHeight, inset: g.isEmpty || searching ? 0 : 12)
                put(order(mine.filter { $0.group == g && !$0.name.isEmpty }).map(card), inset: g.isEmpty || searching ? 0 : 12)
            }
        }
        let nothing = library ? searching && TermRecipe.groups(words).isEmpty : mine.isEmpty && (searching || folders.isEmpty)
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
        for c in cards { c.isOpen = c.identifier == opened; c.onTurn = { [weak self, weak c] in if let c { self?.turn(c) } } }
        needsLayout = true
    }
    private func menu(folder g: String) -> [TermDeed] {
        [TermDeed(name: L("Add a command", "Thêm lệnh vào nhóm"), icon: "plus") { [weak self] in self?.onAdd(g) },
         TermDeed(name: L("Rename", "Đổi tên nhóm"), icon: "pencil") { [weak self] in self?.onRename(g) },
         TermDeed(name: L("Remove the group", "Xoá nhóm"), icon: "trash", apart: true) { [weak self] in self?.onUngroup(g) }]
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
        var f = acts.face(c, name: c.title, asks: c.text.hasSuffix(" ") ? "…" : "", mine: true, types: types, screens: screens)
        f.menu = (c.name.isEmpty && TermNamingMode.saved() != .off ? [TermDeed(name: L("Suggest a name", "Gợi ý tên"), icon: "character.cursor.ibeam") { [weak self] in self?.onName(c) }] : [])
            + [TermDeed(name: L("Edit", "Sửa"), icon: "pencil") { [weak self] in self?.onEdit(c) },
                  TermDeed(name: L("Remove", "Xoá"), icon: "trash", apart: true) { [weak self] in self?.onRemove(c) }]
        let card = TermCard(f, look)
        card.identifier = .init("card " + c.id)
        return card
    }
    private func card(_ r: TermRecipe) -> TermCard {
        let kept = saved.contains { $0.text == r.text }
        var f = acts.face(r.command, name: r.name, asks: r.asks, mine: false, types: types, screens: screens)
        f.mark = r.changes ? "exclamationmark.triangle" : kept ? "star.fill" : nil
        f.menu = (kept ? [] : [TermDeed(name: L("Save to my commands", "Lưu vào lệnh của tôi"), icon: "star") { [weak self] in self?.onKeep(r) }]) + [.copy(r.text)]
        let card = TermCard(f, look)
        card.identifier = .init("recipe " + r.text)
        return card
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        none.frame = NSRect(x: 10, y: 8, width: max(0, bounds.width - 20), height: none.isHidden ? 0 : none.sizeThatFits(NSSize(width: max(0, bounds.width - 20), height: 400)).height)
        let w = bounds.width, gap: CGFloat = 8
        var y: CGFloat = none.isHidden ? 0 : none.frame.maxY
        if case .cards = blocks.first { y += TermCard.air }
        /// `inset`: what is in a folder stands a little in from its heading. `down`: between two lines.
        func grid(_ v: [NSView], least: CGFloat, height: CGFloat, inset: CGFloat = 0, down: CGFloat) {
            let w = w - inset, n = max(1, Int((w + gap) / (least + gap))), each = ((w - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
            for row in stride(from: 0, to: v.count, by: n) {
                var most = height
                for (i, x) in v[row..<min(row + n, v.count)].enumerated() {
                    let h = (x as? TermCard)?.height(in: each, flat: height) ?? height
                    x.frame = NSRect(x: inset + CGFloat(i) * (each + gap), y: y, width: each, height: h)
                    most = max(most, h)
                }
                y += most + down
            }
        }
        for b in blocks {
            switch b {
            case .head(let v as TermFoldHead): v.frame = NSRect(x: 0, y: y, width: w, height: TermFoldHead.height); y += TermFoldHead.height + TermCard.air
            case .empty(let v): v.frame = NSRect(x: 12, y: y, width: v.intrinsicContentSize.width, height: 28); y += 34
            case .head(let v): y += y == 0 ? 0 : 14; v.setFrameOrigin(NSPoint(x: v is FormButton ? 0 : 9, y: y)); y += max(24, v.frame.height) + TermCard.air
            case .tiles(let v): grid(v, least: 240, height: TermTile.height, down: 2)
            case .cards(let v, let h, let x): grid(v, least: 270, height: h, inset: x, down: TermCard.apart)
            }
        }
        list.frame = NSRect(x: 0, y: 0, width: w, height: y + TermCard.below)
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
    /// One that can not be used now stays in its place, grey. `says`: what it is, or why not, when the pointer rests on it.
    func allow(_ i: Int, _ yes: Bool, says: String, _ look: FormLook) { parts[i].isEnabled = yes; parts[i].alphaValue = yes ? 1 : 0.4; parts[i].hint(says, look) }
    func pick(_ i: Int) {
        at = i
        for (k, p) in parts.enumerated() { p.setAccessibilityValue(k == i ? 1 : 0) }
        let was = TermMotion.seen(thumb)
        needsLayout = true; layoutSubtreeIfNeeded()
        TermMotion.glide(thumb, from: was, scales: false)
    }
    override func layout() {
        super.layout()
        // As wide as one another, unless one has too long a name for that: then what is left over is shared.
        let even = bounds.width / CGFloat(parts.count), own = parts.map(\.intrinsicContentSize.width), roomy = own.reduce(0, +) + 12 * CGFloat(parts.count) <= bounds.width
        let need = own.map { $0 + (roomy ? 12 : 4) }, over = need.contains { $0 > even }
        let spare = (bounds.width - need.reduce(0, +)) / CGFloat(parts.count)
        var x: CGFloat = 0
        for (i, p) in parts.enumerated() {
            let w = over && spare > 0 ? need[i] + spare : even
            p.frame = NSRect(x: x + 2, y: 2, width: w - 4, height: bounds.height - 4); x += w
        }
        thumb.frame = parts[at].frame
    }
}
