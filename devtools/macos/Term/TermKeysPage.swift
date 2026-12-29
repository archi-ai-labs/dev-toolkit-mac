import AppKit

/// All the keys on one page of the panel.
final class TermKeysPage: TermGuest {
    private let scroll = NSScrollView(), list: TermKeysList
    init(_ look: FormLook) {
        list = TermKeysList(look)
        super.init(look, TermKeys.name(.keys))
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { nil }
    override var stops: [NSView] { [list] }
    override func focusFirst() { window?.makeFirstResponder(list) }
    override func layout() {
        super.layout()
        scroll.frame = bounds
        list.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(TermKeysList.height, bounds.height))
    }
}

private final class TermKeysList: NSView {
    private let look: FormLook
    private static let line: CGFloat = 25, head: CGFloat = 26, gap: CGFloat = 16, top: CGFloat = 14
    static var height: CGFloat { top + TermKeys.all.reduce(0) { $0 + head + CGFloat($1.lines.count) * line + gap } }
    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        setAccessibilityLabel(TermKeys.all.map { p in p.name + ": " + p.lines.map { $0.says + " " + $0.keys.joined(separator: ", ") }.joined(separator: "; ") }.joined(separator: ". "))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        guard let s = enclosingScrollView, [125, 126].contains(e.keyCode) else { return super.keyDown(with: e) }
        let y = s.contentView.bounds.minY + (e.keyCode == 125 ? 50 : -50)
        s.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, y), max(0, bounds.height - s.contentView.bounds.height)))); s.reflectScrolledClipView(s.contentView)
    }

    override func draw(_ dirtyRect: NSRect) {
        let x: CGFloat = 16, end = bounds.width - 16
        var y = Self.top
        for p in TermKeys.all {
            look.put(p.icon, 12, look.quiet, in: NSRect(x: x, y: y, width: 18, height: 18))
            look.words(p.name, 13, .semibold, look.ink).draw(at: NSPoint(x: x + 24, y: y))
            y += Self.head
            for l in p.lines {
                var right = end
                for k in l.keys.reversed() {
                    let t = look.words(k, 12, .medium, look.ink), box = NSRect(x: right - t.size().width - 12, y: y + 2, width: t.size().width + 12, height: 19)
                    look.shade(0.1).setFill(); NSBezierPath(roundedRect: box, xRadius: min(look.small, 5), yRadius: min(look.small, 5)).fill()
                    t.draw(at: NSPoint(x: box.minX + 6, y: (box.midY - t.size().height / 2).rounded()))
                    right = box.minX - 5
                }
                let s = look.words(l.says, 12.5, .regular, look.quiet)
                s.draw(in: NSRect(x: x + 24, y: (y + 11.5 - s.size().height / 2).rounded(), width: max(0, right - x - 30), height: 18))
                y += Self.line
            }
            y += Self.gap
        }
    }
}
