import AppKit

/// All the keys on one page.
final class TermKeysSheet: TermSheet {
    private static let size = NSSize(width: 720, height: 482)
    private var shut: FormButton!

    init(_ look: FormLook) {
        super.init(look, L("Shortcuts", "Phím tắt"))
        let page = TermKeysPage(look)
        page.frame.size = Self.size
        page.wantsLayer = true
        page.layer?.backgroundColor = look.shade(look.dark ? 0.04 : 0).cgColor
        page.layer?.cornerRadius = min(look.corner, 16); page.layer?.borderWidth = 1; page.layer?.borderColor = look.shade(0.2).cgColor
        shut = FormButton("", .link, look, icon: "xmark") { [weak self] in self?.finish() }
        shut.setAccessibilityLabel(L("Close", "Đóng")); shut.hint(L("Close", "Đóng"), keys: "esc", look)
        shut.frame = NSRect(x: Self.size.width - 46, y: 18, width: 28, height: 26)
        page.addSubview(shut)
        setContentSize(Self.size)
        contentView = page
    }
    override func focusFirst() { _ = makeFirstResponder(shut) }
    override func go() { finish() }
    override func cancelOperation(_ sender: Any?) { finish() }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .shift, .control, .option]) == .command, ["/", "w"].contains(e.charactersIgnoringModifiers) { finish(); return true }
        return super.performKeyEquivalent(with: e)
    }
}

private final class TermKeysPage: NSView {
    private let look: FormLook
    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel(TermKeys.all.map { p in p.name + ": " + p.lines.map { $0.says + " " + $0.keys.joined(separator: ", ") }.joined(separator: "; ") }.joined(separator: ". "))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        look.words(TermKeys.name(.keys), 17, .semibold, look.ink).draw(at: NSPoint(x: 24, y: 20))
        let all = TermKeys.all, gap: CGFloat = 36, w = (bounds.width - 48 - gap) / 2
        for (i, side) in [all.prefix(2), all.dropFirst(2)].enumerated() {
            var y: CGFloat = 60
            for p in side { y = draw(p, x: 24 + CGFloat(i) * (w + gap), y: y, width: w) + 16 }
        }
    }
    private func draw(_ p: TermKeys.Part, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        look.put(p.icon, 12, look.quiet, in: NSRect(x: x, y: y, width: 18, height: 18))
        look.words(p.name, 13, .semibold, look.ink).draw(at: NSPoint(x: x + 24, y: y))
        var y = y + 24
        for l in p.lines {
            var right = x + width
            for k in l.keys.reversed() {
                let t = look.words(k, 12, .medium, look.ink), box = NSRect(x: right - t.size().width - 12, y: y + 1, width: t.size().width + 12, height: 19)
                look.shade(0.1).setFill(); NSBezierPath(roundedRect: box, xRadius: min(look.small, 5), yRadius: min(look.small, 5)).fill()
                t.draw(at: NSPoint(x: box.minX + 6, y: (box.midY - t.size().height / 2).rounded()))
                right = box.minX - 5
            }
            let s = look.words(l.says, 12.5, .regular, look.quiet)
            s.draw(in: NSRect(x: x + 24, y: (y + 10.5 - s.size().height / 2).rounded(), width: right - x - 30, height: 18))
            y += 23
        }
        return y
    }
}
