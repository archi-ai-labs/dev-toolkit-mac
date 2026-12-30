import AppKit

/// The left edge of the panel: dragged, it makes the panel wider or narrower; a double click puts back the usual width. With the
/// keyboard on it the arrows do the same, and Return is the double click.
final class TermEdge: NSView {
    static let width: CGFloat = 16
    var onTake: () -> Void = {}, onMove: (_ left: CGFloat) -> Void = { _ in }, onDrop: () -> Void = {}
    /// Wider or narrower by one step.
    var onStep: (Int) -> Void = { _ in }, onUsual: () -> Void = {}
    /// What the panel has now, and the most it can have here.
    var width: CGFloat = 0, limit: CGFloat = 0
    private let look: FormLook
    private var from: CGFloat?, moved = false
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        toolTip = L("Drag to resize, double click for the usual width", "Kéo để đổi độ rộng, bấm đúp để về mức thường")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true); setAccessibilityRole(.splitter)
        setAccessibilityLabel(L("Width of the panel", "Độ rộng của khung bên phải"))
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: L("Usual width", "Độ rộng thường")) { [weak self] in self?.onUsual(); return true }])
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    /// By Tab only: a drag leaves the keyboard where it is.
    override var acceptsFirstResponder: Bool { ![.leftMouseDown, .rightMouseDown].contains(NSApp.currentEvent?.type) }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    private var cursor: NSCursor { .columnResize(directions: width <= TermAsideWidth.least ? .left : width >= limit ? .right : [.left, .right]) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }
    override func cursorUpdate(with event: NSEvent) { cursor.set() }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { from = nil; return onUsual() }
        from = e.locationInWindow.x; moved = false
        onTake(); needsDisplay = true
    }
    override func mouseDragged(with e: NSEvent) {
        guard let from else { return }
        let dx = from - e.locationInWindow.x
        // A hand is never quite still in a click.
        if !moved, abs(dx) < 3 { return }
        moved = true
        onMove(dx); cursor.set()
    }
    override func mouseUp(with e: NSEvent) {
        guard from != nil else { return }
        from = nil; needsDisplay = true
        if moved { onDrop() }
        window?.invalidateCursorRects(for: self)
    }
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 123: onStep(1)
        case 124: onStep(-1)
        case 36, 76: onUsual()
        default: super.keyDown(with: e)
        }
    }
    override func accessibilityValue() -> Any? { Int(width) }
    override func accessibilityPerformIncrement() -> Bool { onStep(1); return true }
    override func accessibilityPerformDecrement() -> Bool { onStep(-1); return true }

    /// Nothing until it is pointed at: then a line where the panel begins.
    override func draw(_ dirtyRect: NSRect) {
        let focused = window?.firstResponder === self
        guard hovering || from != nil || focused else { return }
        (from != nil || focused ? look.accent : look.quiet).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - 1.5, y: bounds.midY - 28, width: 3, height: 56), xRadius: 1.5, yRadius: 1.5).fill()
    }
}
