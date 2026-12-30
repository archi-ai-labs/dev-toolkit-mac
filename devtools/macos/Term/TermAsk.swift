import AppKit

// What comes up on the panel for a moment, in place of its page or of a form that is being filled in, which waits under it: a question
// before something is lost, and the page of keys. The panel opens for it and shuts after it (TermWindow.call).

class TermGuest: NSView {
    let look: FormLook, title: String
    /// It is done with; what is to be done then comes after the panel is as it was.
    var onEnd: ((() -> Void)?) -> Void = { _ in }
    /// Where Tab goes, in order.
    var stops: [NSView] { [] }
    init(_ look: FormLook, _ title: String) {
        self.look = look; self.title = title
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { onEnd(nil) } else { super.keyDown(with: e) } }
    func focusFirst() {}
}

/// Asked only where something stops or is lost for good.
struct TermQuestion {
    struct Act { var name: String, safe = false, run: () -> Void }
    /// Over the panel, in two words; and what is asked and what would be lost.
    var head: String, title: String, words: String
    /// Without Cancel, which is always there. One that is safe is the first and has the keyboard; otherwise Cancel has it.
    var acts: [Act]
    /// In place of Cancel, where no is an answer too.
    var no: Act?
    /// It does not take the keyboard: who is typing goes on typing.
    var isCalm = false
    /// What it is about is still there.
    var stands: () -> Bool = { true }
}

final class TermAsk: TermGuest {
    let question: TermQuestion
    private let says = NSTextField(wrappingLabelWithString: ""), words = NSTextField(wrappingLabelWithString: "")
    private(set) var buttons: [FormButton] = [], safe: FormButton!

    init(_ look: FormLook, _ q: TermQuestion) {
        question = q
        super.init(look, q.head)
        says.stringValue = q.title; says.font = look.font(15, .semibold); says.textColor = look.ink
        words.stringValue = q.words; words.font = look.font(13); words.textColor = look.quiet
        for t in [says, words] { t.isSelectable = false; addSubview(t) }
        let own = q.acts.contains(where: \.safe)
        buttons = q.acts.map { a in FormButton(a.name, a.safe ? .primary : .plain, look) { [weak self] in self?.onEnd(a.run) } }
        let no = FormButton(q.no?.name ?? L("Cancel", "Huỷ"), own ? .plain : .primary, look) { [weak self] in self?.onEnd(q.no?.run) }
        if q.no == nil { no.hint("", keys: "esc", look) }
        buttons.append(no)
        safe = own ? buttons[q.acts.firstIndex(where: \.safe)!] : no
        buttons.forEach(addSubview)
        for (a, b) in zip(buttons, buttons.dropFirst()) { a.nextKeyView = b }
    }
    required init?(coder: NSCoder) { nil }
    override var stops: [NSView] { buttons }
    override func focusFirst() {
        if !question.isCalm { window?.makeFirstResponder(safe) }
        NSAccessibility.post(element: window ?? self, notification: .announcementRequested, userInfo: [.announcement: question.title + " " + question.words, .priority: (question.isCalm ? NSAccessibilityPriorityLevel.medium : .high).rawValue])
    }
    override func layout() {
        super.layout()
        let x = TermForm.rim, w = max(0, bounds.width - x * 2), gap: CGFloat = 8, high: CGFloat = 34
        // Two side by side; a third, which is the safe one, has the line over them. One under the other where the words do not fit.
        let half = ((w - gap) / 2).rounded(.down), pair = buttons.suffix(2).allSatisfy { $0.intrinsicContentSize.width - 12 <= half }
        let lines = pair ? buttons.dropLast(2).map { [$0] } + [Array(buttons.suffix(2))] : buttons.map { [$0] }
        let foot = CGFloat(lines.count) * (high + gap) - gap
        func tall(_ t: NSTextField) -> CGFloat { t.sizeThatFits(NSSize(width: w + 4, height: 600)).height }
        let a = tall(says), b = min(tall(words), max(0, bounds.height - 18 - a - 6 - 16 - foot - 12))   // the buttons stay in sight
        says.frame = NSRect(x: x - 2, y: 18, width: w + 4, height: a)
        words.frame = NSRect(x: x - 2, y: 18 + a + 6, width: w + 4, height: b)
        var y = words.frame.maxY + 16
        for l in lines {
            if l.count == 2 { l[0].frame = NSRect(x: x, y: y, width: half, height: high); l[1].frame = l[0].frame.offsetBy(dx: half + gap, dy: 0) }
            else { l[0].frame = NSRect(x: x, y: y, width: w, height: high) }
            y += high + gap
        }
    }
}
