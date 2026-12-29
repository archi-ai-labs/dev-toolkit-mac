import AppKit

/// The names on offer in one form: the rules' at once, and the model's after them where the person chose that and the rules are
/// not sure. It only ever offers; what is typed is the form's own business.
@MainActor final class TermNamer {
    /// Asks Haiku or the model on this Mac: which, the words for the system, the question; its answer, or nil. Set by the app.
    static var ask: ((TermNamingMode, String, String) async -> String?)?
    /// Whether that one can be used now, and which model it is.
    static var look: (TermNamingMode) async -> TermNamingModel = { _ in TermNamingModel() }
    /// How long the typing must have rested.
    static var rest = Duration.milliseconds(700)
    /// Each question that was answered is asked once. In memory only.
    private static var known: [String: String] = [:]
    static func forget() { known = [:] }

    private(set) var names: [String] = []
    var onChange: () -> Void = {}
    private var wait: Task<Void, Never>?, last: (text: String, group: String)?, asked = false
    let mode: TermNamingMode
    init(_ mode: TermNamingMode = .saved()) { self.mode = mode }

    /// `open`: nothing was typed as the name, so a better one may still come. Someone who types their own is not asked for.
    func command(_ text: String, group: String, among all: [TermCommand], closed: [String], open: Bool) {
        guard mode != .off else { return }
        let same = last.map { $0 == (text, group) } ?? false
        if !same || !open { stop() }
        if !same {
            last = (text, group); asked = false
            let own = TermNaming.command(text, group: group, among: all, closed: closed)
            asked = own.sure   // then there is nothing to ask
            set(own.list)
        }
        guard mode.asks, open, !asked, wait == nil, let ask = Self.ask else { return }
        let own = names, mode = mode
        wait = Task { [weak self] in
            try? await Task.sleep(for: Self.rest)
            if Task.isCancelled { return }
            var answer = ""
            if let question = TermNaming.question(text, group: group, among: all, closed: closed) {
                let kept = mode.rawValue + question
                if let old = Self.known[kept] { answer = old } else {
                    let said = await ask(mode, TermNaming.system, question)
                    if Task.isCancelled { return }
                    if Self.known.count >= 100 { Self.known = [:] }
                    if let said { answer = said; Self.known[kept] = said }
                }
            }
            guard let self else { return }
            self.wait = nil; self.asked = true
            let better = TermNaming.read(answer, command: text, taken: all.filter { TermFolder.same($0.group, group) }.map(\.name))
            if !better.isEmpty { self.set(TermNaming.good(better + own, taken: [])) }
        }
    }
    func set(_ list: [String]) { if mode != .off, list != names { names = list; onChange() } }
    /// The form is gone, or the command is another: no answer is waited for.
    func stop() { wait?.cancel(); wait = nil }
}

/// A name's field that fills itself: the best name stands in it, quietly, until something is typed; the others are under it.
@MainActor final class TermNameField {
    let field: NSTextField, namer: TermNamer, view: NSStackView
    private let look: FormLook, example: String, others = TermNameRow(), tag: NSTextField
    /// It was put there by a click on one of the names, not typed.
    private var picked: String?
    /// A name was taken, or others came: the form looks at itself again, and calls `draw`.
    var onPick: () -> Void = {}

    init(_ sheet: TermSheet, _ field: NSTextField, _ box: FormBox, title: String, example: String) {
        self.field = field; self.example = example; look = sheet.look; namer = TermNamer()
        tag = sheet.label(L("Suggested, type to change", "Gợi ý, gõ để đổi"), 12, .regular)
        tag.textColor = look.quiet; tag.alphaValue = 0
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let head = NSStackView(views: [sheet.label(title), gap, tag])
        // The room for the other names is there from the start: nothing under it moves when they come.
        view = NSStackView(views: namer.mode == .off ? [head, box] : [head, box, others])
        view.orientation = .vertical; view.alignment = .leading; view.spacing = 6
        for v in view.views { v.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true }
        namer.onChange = { [weak self] in self?.onPick() }
    }
    /// Nothing was typed.
    var isOpen: Bool { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// What is kept: what was typed, else the name on offer.
    var value: String { isOpen ? namer.names.first ?? "" : field.stringValue }

    func draw() {
        let best = isOpen ? namer.names.first : nil
        field.placeholderAttributedString = NSAttributedString(string: best ?? example, attributes: [.font: field.font!, .foregroundColor: best == nil ? look.quiet : FormLook.mix(look.quiet, into: look.ink, 0.45)])
        field.setAccessibilityPlaceholderValue(best.map { L("Suggested: \($0)", "Gợi ý: \($0)") } ?? example)
        tag.alphaValue = best == nil ? 0 : 1; tag.setAccessibilityElement(best != nil)
        if !isOpen, field.stringValue != picked { picked = nil }
        // Someone who types a name of their own is left in peace.
        let rest = isOpen ? Array(namer.names.dropFirst()) : picked == nil ? [] : namer.names.filter { $0 != picked }
        others.show(Array(rest.prefix(TermNaming.most - 1)), look) { [weak self] n in self?.take(n) }
    }
    private func take(_ n: String) {
        picked = n; field.stringValue = n
        field.window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: n.utf16.count, length: 0)
        onPick()
    }
}

/// The other names, side by side in one line.
final class TermNameRow: NSView {
    private var parts: [TermNameChip] = [], names: [String] = []
    init() { super.init(frame: .zero); heightAnchor.constraint(equalToConstant: 26).isActive = true; setAccessibilityElement(false) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    func show(_ list: [String], _ look: FormLook, run: @escaping (String) -> Void) {
        guard list != names else { return }
        names = list
        parts.forEach { $0.removeFromSuperview() }
        parts = list.map { n in TermNameChip(n, look) { run(n) } }
        parts.forEach(addSubview)
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let gap: CGFloat = 6, want = parts.map(\.intrinsicContentSize.width), room = bounds.width - gap * CGFloat(max(0, parts.count - 1))
        let half = room / CGFloat(max(1, parts.count)), over = want.reduce(0, +) > room
        // Too long for both: the short one keeps its width, the other gets what is left.
        var x: CGFloat = 0
        for (i, p) in parts.enumerated() {
            let rest = parts.count == 2 ? want[1 - i] : 0
            let w = !over ? want[i] : min(want[i], max(half, room - rest))
            p.frame = NSRect(x: x, y: 0, width: w.rounded(.down), height: 26); x += w + gap
        }
    }
}

/// One name to take with a click.
final class TermNameChip: NSButton {
    private let look: FormLook, run: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    init(_ name: String, _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.run = run
        super.init(frame: .zero)
        title = name; toolTip = name
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityLabel(L("Use the name \(name)", "Dùng tên \(name)"))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override var mouseDownCanMoveWindow: Bool { false }
    override func keyDown(with e: NSEvent) { if [36, 76].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override var intrinsicContentSize: NSSize { NSSize(width: look.words(title, 12, .regular, look.ink).size().width.rounded(.up) + 21, height: 26) }
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 7), focused = window?.firstResponder === self
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: focused ? 1 : 0.5, dy: focused ? 1 : 0.5), xRadius: r, yRadius: r)
        if hovering || isHighlighted { look.ink.withAlphaComponent(isHighlighted ? 0.14 : 0.07).setFill(); shape.fill() }
        (focused ? look.accent : look.edge).setStroke(); shape.lineWidth = focused ? 2 : 1; shape.stroke()
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let t = NSMutableAttributedString(attributedString: look.words(title, 12, .regular, look.ink)); t.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: t.length))
        let h = t.size().height
        t.draw(in: NSRect(x: 10, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 20, height: h))
    }
}
