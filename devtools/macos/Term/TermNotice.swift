import AppKit

/// One line at the foot of the panel, or of the window where the panel is shut: what was just removed and the way back, or why something
/// did not work. It goes by itself. Something removed after another keeps the first one's way back; a word in between loses neither.
final class TermNotice: NSView {
    /// So long it stands.
    static var time = 8.0
    struct Way { var words: String, back: () -> Void }
    private(set) var ways: [Way] = []
    private var note: (words: String, act: TermDeed?)?
    private let look: FormLook, words = NSTextField(wrappingLabelWithString: ""), act: FormButton, shut: FormButton
    private var run: () -> Void = {}, timer: Timer?
    /// On one line, over the window's own foot.
    var slim = true { didSet { if slim != oldValue { dress() } } }
    var says: String { isHidden ? "" : words.stringValue }

    init(_ look: FormLook) {
        // The other way round, so that it is seen without another colour.
        var own = look; own.ink = look.ground; own.ground = look.ink; own.accent = look.ground
        self.look = own
        weak var me: TermNotice?
        act = FormButton("", .link, own) { me?.press() }
        shut = FormButton("", .link, own, icon: "xmark") { me?.close() }
        super.init(frame: .zero)
        me = self
        isHidden = true; wantsLayer = true
        layer?.backgroundColor = own.ground.cgColor
        words.font = own.font(12.5); words.textColor = own.ink; words.isSelectable = false
        act.font = own.font(12.5, .semibold)
        shut.hint(L("Close", "Đóng"), look); shut.setAccessibilityLabel(L("Close", "Đóng"))
        for v in [words, act, shut] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}

    func removed(_ s: String, back: @escaping () -> Void) { ways.append(Way(words: s, back: back)); note = nil; show() }
    func say(_ s: String, _ act: TermDeed? = nil) { note = (s, act); show() }
    var canUndo: Bool { !ways.isEmpty }
    /// The latest one comes back, and the one before it is the next.
    func undo() {
        guard let w = ways.popLast() else { return }
        note = nil
        w.back()
        if note == nil { if ways.isEmpty { close() } else { show() } }
        tell(L("It is back", "Đã lấy lại"))
    }
    private func press() { if note != nil { let r = run; note = nil; next(); r() } else { undo() } }
    /// What was said is over; what can still be undone stands a while longer.
    private func next() { note = nil; if ways.isEmpty { close() } else { show() } }
    func close() {
        timer?.invalidate(); timer = nil
        ways = []; note = nil
        let held = holds
        isHidden = true
        if held { onLeft() }
        superview?.needsLayout = true
    }
    /// It went while the keyboard was on it.
    var onLeft: () -> Void = {}
    private var holds: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    private func show() {
        let came = isHidden
        dress()
        superview?.needsLayout = true
        if came { isHidden = false; superview?.layoutSubtreeIfNeeded(); TermMotion.glide(self, from: frame.offsetBy(dx: 0, dy: 24), scales: false) }
        tell(words.stringValue)
        wait(Self.time)
    }
    private func wait(_ s: Double) {
        timer?.invalidate()
        let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            // Someone is about to press it.
            if self.holds || self.window.map({ $0.isVisible && self.bounds.contains(self.convert($0.mouseLocationOutsideOfEventStream, from: nil)) }) == true { return self.wait(2) }
            self.note == nil ? self.close() : self.next()
        } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func tell(_ s: String) { NSAccessibility.post(element: window ?? self, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    private func dress() {
        if let n = note { words.stringValue = n.words; act.title = n.act?.name ?? ""; run = n.act?.run ?? {}; act.hint(n.act?.says ?? "", look) }
        else if let w = ways.last { words.stringValue = w.words; act.title = L("Undo", "Hoàn tác"); act.hint(L("Put it back", "Lấy lại"), keys: "⌘Z", look) }
        act.isHidden = act.title.isEmpty; act.setAccessibilityLabel(act.title); act.invalidateIntrinsicContentSize()
        words.maximumNumberOfLines = slim ? 1 : 0; words.lineBreakMode = slim ? .byTruncatingTail : .byWordWrapping
        words.toolTip = words.stringValue
        setAccessibilityLabel(words.stringValue)
        layer?.cornerRadius = slim ? 0 : min(look.small, 9)
        needsLayout = true
    }
    /// The same line in other colours.
    func follow(_ old: TermNotice) { ways = old.ways; note = old.note; old.timer?.invalidate(); if !old.isHidden { show() } }

    private var side: CGFloat { (act.isHidden ? 0 : act.intrinsicContentSize.width + 4) + 32 }
    /// So tall in this width.
    func height(in w: CGFloat) -> CGFloat { max(38, words.sizeThatFits(NSSize(width: w - 12 - side, height: 400)).height + 18) }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        shut.frame = NSRect(x: w - 30, y: (h - 24) / 2, width: 24, height: 24)
        let a = act.isHidden ? 0 : act.intrinsicContentSize.width
        act.frame = NSRect(x: shut.frame.minX - a - 2, y: (h - 24) / 2, width: a, height: 24)
        let room = max(0, w - 12 - side), t = min(h, words.sizeThatFits(NSSize(width: room, height: 400)).height)
        words.frame = NSRect(x: 12, y: ((h - t) / 2).rounded(), width: room, height: t)
    }
}
