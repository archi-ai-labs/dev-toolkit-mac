import AppKit

/// A window to try Dev Buddy's own Telex/VNI (VietEngine). It works only inside this window: keys go straight to the engine,
/// past the keyboard of macOS, and nothing typed is kept, counted or sent anywhere.
@MainActor
final class TryTyping: NSObject, NSWindowDelegate {
    static let shared = TryTyping()
    static let methodKey = "typing.own.method", styleKey = "typing.own.newStyle"

    private final class Window: NSWindow, PopupWindow {}
    private var window: NSWindow?
    private(set) var field: TryField?
    private let method = NSSegmentedControl(labels: [L("Simple Telex", "Telex đơn giản"), "Telex", "VNI"], trackingMode: .selectOne, target: nil, action: nil)
    private let style = NSButton(checkboxWithTitle: L("hoà, thuỷ (not hòa, thủy)", "hoà, thuỷ (không phải hòa, thủy)"), target: nil, action: nil)

    func open() {
        if window == nil { build() }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window?.makeFirstResponder(field)
    }

    private func build() {
        let d = UserDefaults.standard
        method.selectedSegment = VietEngine.Method(rawValue: d.string(forKey: Self.methodKey) ?? "").flatMap { Self.order.firstIndex(of: $0) } ?? 0
        method.target = self; method.action = #selector(changed)
        method.setAccessibilityLabel(L("Way of typing", "Kiểu gõ"))
        style.state = d.object(forKey: Self.styleKey) as? Bool ?? true ? .on : .off
        style.target = self; style.action = #selector(changed)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: 170))
        let field = TryField(frame: scroll.bounds)
        field.autoresizingMask = [.width]
        field.minSize = NSSize(width: 0, height: 170); field.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        field.isVerticallyResizable = true
        field.setAccessibilityLabel(L("Try typing here", "Gõ thử ở đây"))
        scroll.documentView = field; scroll.hasVerticalScroller = true; scroll.borderType = .lineBorder
        let hint = NSTextField(labelWithString: L("Works only in this box. Esc gives back the letters you typed.", "Chỉ chạy trong ô này. Esc: trả lại chữ đã gõ."))
        hint.textColor = .secondaryLabelColor; hint.font = .systemFont(ofSize: 12)
        let stack = NSStackView(views: [method, scroll, style, hint])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        NSLayoutConstraint.activate([scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 170), scroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 440),
                                     scroll.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -16)])
        let w = Window(contentRect: NSRect(x: 0, y: 0, width: 472, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = L("Dev Buddy's own keyboard (trial)", "Bộ gõ của Dev Buddy (thử nghiệm)")
        w.contentView = stack; w.isReleasedWhenClosed = false; w.delegate = self
        w.center()
        self.field = field; window = w
        apply()
    }

    private static let order: [VietEngine.Method] = [.simpleTelex, .telex, .vni]
    @objc private func changed() {
        UserDefaults.standard.set(Self.order[method.selectedSegment].rawValue, forKey: Self.methodKey)
        UserDefaults.standard.set(style.state == .on, forKey: Self.styleKey)
        apply(); window?.makeFirstResponder(field)
    }
    private func apply() { field?.set(Self.order[max(0, method.selectedSegment)], newStyle: style.state == .on) }

    func windowWillClose(_ n: Notification) { window = nil; field = nil }   // what was typed goes with it
    var view: NSView? { if window == nil { build() }; return window?.contentView }
}

/// A text box whose letters go through VietEngine.
final class TryField: NSTextView {
    private var engine = VietEngine()
    private var word = NSRange(location: 0, length: 0)   // the word being typed, as shown

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isRichText = false; allowsUndo = false; font = .systemFont(ofSize: 18); textContainerInset = NSSize(width: 6, height: 8)
        isAutomaticSpellingCorrectionEnabled = false; isAutomaticTextReplacementEnabled = false; isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false; isContinuousSpellCheckingEnabled = false; isAutomaticTextCompletionEnabled = false
    }
    override convenience init(frame: NSRect) {
        let store = NSTextStorage(), layout = NSLayoutManager(), box = NSTextContainer(size: NSSize(width: frame.width, height: .greatestFiniteMagnitude))
        box.widthTracksTextView = true
        store.addLayoutManager(layout); layout.addTextContainer(box)
        self.init(frame: frame, textContainer: box)
        kept = store
    }
    required init?(coder: NSCoder) { fatalError() }
    private var kept: NSTextStorage?   // a text view made this way does not hold its storage

    func set(_ method: VietEngine.Method, newStyle: Bool) { finish(); engine.method = method; engine.newStyle = newStyle }

    override func keyDown(with e: NSEvent) {
        if !e.modifierFlags.intersection([.command, .control, .option]).isEmpty { finish(); return super.keyDown(with: e) }
        switch e.keyCode {
        case 51 where !engine.isEmpty: engine.backspace(); show(engine.text)
        case 51: deleteBackward(nil)
        case 53: if !engine.isEmpty { engine.escape(); show(engine.text) }
        default:
            guard let s = e.characters, let c = s.first, s.count == 1, !c.isNewline, c != "\t", let u = c.unicodeScalars.first, u.value >= 32, u.value != 127, !(0xF700...0xF8FF).contains(u.value)
            else { finish(); return super.keyDown(with: e) }   // Return, Tab, arrows, delete
            if engine.takes(c) {
                if engine.isEmpty { word = selectedRange() }
                engine.type(c); show(engine.text)
            } else { finish(); word = selectedRange(); show(s); word = selectedRange() }
        }
    }
    override func mouseDown(with e: NSEvent) { finish(); super.mouseDown(with: e) }
    override func resignFirstResponder() -> Bool { finish(); return super.resignFirstResponder() }

    private func finish() {
        guard !engine.isEmpty else { return }
        let was = engine.text, now = engine.end()
        if was != now { show(now) }
    }
    private func show(_ s: String) {
        guard shouldChangeText(in: word, replacementString: s) else { return }
        textStorage?.replaceCharacters(in: word, with: NSAttributedString(string: s, attributes: typingAttributes))
        didChangeText()
        word.length = (s as NSString).length
        setSelectedRange(NSRange(location: NSMaxRange(word), length: 0))
        scrollRangeToVisible(selectedRange())
    }
}
