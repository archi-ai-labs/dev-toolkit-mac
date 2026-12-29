import AppKit

/// One of several (radio) or a switch of its own, with a mark that is not only a colour.
final class TermChoice: NSButton {
    private let look: FormLook, icon: String?, radio: Bool, run: () -> Void
    var on = false { didSet { setAccessibilityValue(on ? 1 : 0); invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// Only its sign, where there is no room for the words.
    var brief = false { didSet { if brief != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } } }
    /// Said beside its sign where there is no room for the words.
    private var short = ""
    func say(_ s: String, short: String, on: Bool) {
        guard s != title || on != self.on || short != self.short else { return }
        title = s; self.short = short; self.on = on
        setAccessibilityLabel(s)
    }
    /// It changes what every key does: on, it has the accent.
    private var strong: Bool { icon == TermKeys.broadcast }
    init(_ title: String, icon: String?, _ look: FormLook, radio: Bool, run: @escaping () -> Void) {
        self.look = look; self.icon = icon; self.radio = radio; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(radio ? .radioButton : .checkBox)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { wantsLayer = true; TermMotion.tap(self); run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    private var words: NSAttributedString { NSAttributedString(string: brief ? short : title, attributes: [.font: look.font(12.5, .medium), .foregroundColor: look.ink]) }
    override var intrinsicContentSize: NSSize { NSSize(width: brief && short.isEmpty ? 38 : (words.size().width + (strong ? 46 : 40)).rounded(.up), height: 30) }
    override func draw(_ dirtyRect: NSRect) {
        let r = look.small == 0 ? 0 : bounds.height / 2, p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on, strong { look.accent.withAlphaComponent(look.dark ? 0.24 : 0.14).setFill(); p.fill() } else if on, radio || brief { look.shade(0.14).setFill(); p.fill() }
        let focused = window?.firstResponder === self
        (focused || on && strong ? look.accent : on ? look.ink : look.edge).setStroke()
        p.lineWidth = focused ? 2 : 1; p.stroke()
        let name = icon ?? (on ? "checkmark.square" : "square")
        if let i = look.icon(name, 11.5, on && strong ? look.accent : on ? look.ink : look.quiet) {
            i.draw(in: NSRect(x: (brief ? 12 : 11) + (14 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if brief, short.isEmpty { return }
        let t = words
        t.draw(at: NSPoint(x: strong ? 34 : 29, y: ((bounds.height - t.size().height) / 2).rounded()))
    }
}
