import AppKit

// What a button of the terminal is for, and its key, soon after the pointer rests on it. macOS's own tip comes late and cannot show a key apart.

/// The words of one tip. It belongs to its button. Nothing runs until the pointer is on that button.
@MainActor
final class TermHint: NSObject {
    private(set) var name = "", act: TermAct?, keys = ""
    private weak var view: NSView?
    private let look: FormLook
    private static var slot = 0

    private init(_ v: NSView, _ look: FormLook) {
        view = v; self.look = look
        super.init()
        v.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    static func of(_ v: NSView) -> TermHint? { objc_getAssociatedObject(v, &slot) as? TermHint }
    fileprivate static func set(_ v: NSView, _ name: String, _ act: TermAct?, _ keys: String, _ look: FormLook) {
        let h = of(v) ?? { let h = TermHint(v, look); objc_setAssociatedObject(v, &slot, h, .OBJC_ASSOCIATION_RETAIN_NONATOMIC); return h }()
        let new = act.map(TermKeys.label) ?? keys
        guard (h.name, h.act, h.keys) != (name, act, new) else { return }
        h.name = name; h.act = act; h.keys = new
        v.toolTip = nil
        v.setAccessibilityHelp([name, new].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @objc func mouseEntered(with e: NSEvent) { if let view { TermHintBoard.shared.wait(self, on: view) } }
    @objc func mouseExited(with e: NSEvent) { TermHintBoard.shared.leave(self) }
    fileprivate func bubble() -> TermBubble { TermBubble(name, keys, look) }
}

extension NSView {
    /// Says on hover what this is, and the key that does the same. The signs come from `TermKeys`; `keys` is only for the few keys not in that list.
    func hint(_ name: String, _ look: FormLook) { hint(name, nil, look) }
    func hint(_ name: String, _ act: TermAct? = nil, keys: String = "", _ look: FormLook) { TermHint.set(self, name, act, keys, look) }
}

/// One tip at a time, over everything in its window.
@MainActor
final class TermHintBoard {
    static let shared = TermHintBoard()
    /// So long the pointer rests before the first one; the next buttons answer at once.
    static let delay = 0.45, still = 0.5, longest = 8.0, note = 3.5
    private var timer: Timer?, watch: Any?, bubble: TermBubble?, left = Date.distantPast
    private weak var owner: TermHint?

    func wait(_ h: TermHint, on v: NSView) {
        guard !h.name.isEmpty || !h.keys.isEmpty else { return }
        let soon = Date().timeIntervalSince(left) < Self.still || owner != nil && bubble != nil
        clear(); owner = h
        // A press, a key or a scroll means the person knows.
        watch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] e in self?.clear(); return e }
        after(soon ? 0.05 : Self.delay) { [weak self, weak v] in if let v, self?.owner === h { self?.show(h, on: v) } }
    }
    func leave(_ h: TermHint) { if owner === h { if bubble != nil { left = Date() }; clear() } }
    private func clear() {
        timer?.invalidate(); timer = nil
        if let watch { NSEvent.removeMonitor(watch) }; watch = nil
        bubble?.removeFromSuperview(); bubble = nil; owner = nil
    }
    private func after(_ s: Double, _ run: @escaping @MainActor () -> Void) {
        timer?.invalidate()
        let t = Timer(timeInterval: s, repeats: false) { _ in MainActor.assumeIsolated { run() } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func show(_ h: TermHint, on v: NSView) {
        guard let root = v.window?.contentView, !v.isHiddenOrHasHiddenAncestor else { return clear() }
        place(h.bubble(), by: root.convert(v.visibleRect.intersection(v.bounds), from: v), in: root)
        after(Self.longest) { [weak self] in self?.clear() }
    }
    /// A line that comes by itself and goes again: why a key did nothing, or what changed.
    func say(_ words: String, _ act: TermAct? = nil, under r: NSRect, in root: NSView, _ look: FormLook) {
        clear()
        place(TermBubble(words, act.map(TermKeys.label) ?? "", look), by: r, in: root)
        NSAccessibility.post(element: root.window ?? root, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        after(Self.note) { [weak self] in self?.clear() }
    }
    private func place(_ b: TermBubble, by r: NSRect, in root: NSView) {
        b.frame = Self.spot(b.frame.size, by: r, in: root.bounds, flipped: root.isFlipped)
        root.addSubview(b); bubble = b
        TermMotion.glide(b, from: nil)
    }
    /// Under it, or over it where there is no room, and never past the edge of the window.
    nonisolated static func spot(_ s: NSSize, by r: NSRect, in all: NSRect, flipped: Bool) -> NSRect {
        let gap: CGFloat = 6, rim: CGFloat = 6
        let x = min(max(r.midX - s.width / 2, all.minX + rim), max(all.minX + rim, all.maxX - rim - s.width))
        let low = flipped ? r.maxY + gap : r.minY - gap - s.height, high = flipped ? r.minY - gap - s.height : r.maxY + gap
        let fits = low >= all.minY + rim && low + s.height <= all.maxY - rim
        return NSRect(x: x.rounded(), y: (fits ? low : high).rounded(), width: s.width, height: s.height)
    }
}

/// The picture of it: a few words, then the key on a small plate, as on the page of shortcuts. Clicks go through.
final class TermBubble: NSView {
    private let look: FormLook, words: NSAttributedString, key: NSAttributedString?
    private var room = NSSize.zero
    init(_ name: String, _ keys: String, _ look: FormLook) {
        self.look = look
        let st = NSMutableParagraphStyle(); st.lineBreakMode = .byWordWrapping
        words = NSAttributedString(string: name, attributes: [.font: look.font(12), .foregroundColor: look.ink, .paragraphStyle: st])
        key = keys.isEmpty ? nil : look.words(keys, 11.5, .medium, look.ink)
        super.init(frame: .zero)
        room = words.boundingRect(with: NSSize(width: 260, height: 200), options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        room = NSSize(width: room.width.rounded(.up) + 1, height: room.height.rounded(.up))
        setFrameSize(NSSize(width: room.width + 20 + (key.map { ($0.size().width + 12 + 8).rounded(.up) } ?? 0), height: max(room.height + 12, 30)))
        wantsLayer = true
        let s = NSShadow(); s.shadowBlurRadius = 10; s.shadowOffset = NSSize(width: 0, height: -3); s.shadowColor = .black.withAlphaComponent(0.3)
        shadow = s
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small, 8), p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
        look.ground.setFill(); p.fill(); look.shade(look.dark ? 0.14 : 0.02).setFill(); p.fill(); look.edge.setStroke(); p.stroke()
        words.draw(with: NSRect(x: 10, y: ((bounds.height - room.height) / 2).rounded(), width: room.width, height: room.height), options: [.usesLineFragmentOrigin, .usesFontLeading])
        guard let key else { return }
        let s = key.size(), box = NSRect(x: bounds.width - 8 - s.width - 12, y: ((bounds.height - 19) / 2).rounded(), width: s.width + 12, height: 19)
        look.shade(look.dark ? 0.26 : 0.12).setFill(); NSBezierPath(roundedRect: box, xRadius: min(look.small, 5), yRadius: min(look.small, 5)).fill()
        key.draw(at: NSPoint(x: box.minX + 6, y: (box.midY - s.height / 2).rounded()))
    }
}
