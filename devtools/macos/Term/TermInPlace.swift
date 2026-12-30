import AppKit

/// A name typed right where it stands: of a tab, of a group, of a file. Return keeps it, Esc leaves it as it was. What is wrong is said
/// under it, and it stays.
final class TermInPlace: NSView, NSTextFieldDelegate {
    let input = TermInput()
    private let look: FormLook, leaves: Bool, check: (String) -> String?, keep: (String, @escaping (String?) -> Void) -> Void
    /// It is over. True: the keyboard was in it, and is to go somewhere.
    var onEnd: (Bool) -> Void = { _ in }
    /// Something went wrong when it was not there any more to say so.
    var onLate: (String) -> Void = { _ in }
    private let first: String
    private var waits = false, done = false
    private(set) var wrong = false { didSet { edge() } }

    /// `leaves`: a click elsewhere keeps what was typed; otherwise it is let go. `check`: what is wrong with it. `keep` answers when it knows.
    init(_ look: FormLook, _ text: String, says: String, example: String = "", code: Bool = false, leaves: Bool, check: @escaping (String) -> String?, keep: @escaping (String, @escaping (String?) -> Void) -> Void) {
        self.look = look; self.leaves = leaves; self.check = check; self.keep = keep; first = text
        super.init(frame: .zero)
        wantsLayer = true; layer?.backgroundColor = look.field.cgColor; layer?.cornerRadius = min(look.small, 7)
        input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none
        input.font = code ? .monospacedSystemFont(ofSize: 12.5, weight: .regular) : look.font(13); input.textColor = look.ink
        input.cell?.isScrollable = true; input.cell?.wraps = false; input.cell?.usesSingleLineMode = true
        input.stringValue = text; input.delegate = self
        input.placeholderAttributedString = NSAttributedString(string: example, attributes: [.font: input.font!, .foregroundColor: look.quiet])
        input.setAccessibilityLabel(says)
        input.onFocus = { [weak self] on in if !on { self?.left() } }
        addSubview(input)
        edge()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(input) }
    private func edge() { layer?.borderWidth = 1.5; layer?.borderColor = (wrong ? look.warn : look.accent).cgColor }
    override func layout() {
        super.layout()
        let h = input.intrinsicContentSize.height
        input.frame = NSRect(x: 6, y: ((bounds.height - h) / 2).rounded(), width: max(0, bounds.width - 12), height: h)
    }
    /// All of it is picked, so that typing takes its place; of a file name only what is before the ending.
    func begin(upTo n: Int? = nil) {
        window?.makeFirstResponder(input)
        input.currentEditor()?.selectedRange = NSRange(location: 0, length: n ?? input.stringValue.utf16.count)
    }

    private var words: String { input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func say(_ s: String) {
        wrong = true; input.setAccessibilityHelp(s)
        guard let root = window?.contentView else { return onLate(s) }
        TermHintBoard.shared.say(s, under: root.convert(bounds, from: self), in: root, look)
    }
    func go() {
        guard !waits, !done else { return }
        let w = words
        if w == first, check(w) == nil { return end() }
        if let s = check(w) { return say(s) }
        waits = true
        keep(w) { [weak self] s in
            guard let self, !self.done else { return }
            self.waits = false
            guard let s else { return self.end() }
            if self.window == nil { self.done = true; self.onLate(s) } else { self.say(s); if !self.input.isActive { self.begin() } }
        }
    }
    func end() {
        guard !done else { return }
        done = true
        let held = input.isActive || window != nil && window?.firstResponder === window
        removeFromSuperview()
        onEnd(held)
    }
    private func left() {
        guard !done, !waits, window != nil else { return }
        if leaves, check(words) == nil { go() } else { end() }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil, !waits { done = true } }
    func controlTextDidChange(_ n: Notification) { if wrong, check(words) == nil { wrong = false; input.setAccessibilityHelp(nil) } }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.insertNewline(_:)): go()
        case #selector(NSResponder.cancelOperation(_:)): if !waits { end() }
        default: return false
        }
        return true
    }
}
