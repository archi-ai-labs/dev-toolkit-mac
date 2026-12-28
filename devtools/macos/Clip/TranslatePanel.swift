import AppKit
import AVFoundation
import Carbon.HIToolbox

/// Floating result window near the mouse. Esc closes, ↩ or ⌘C copies the main result, 1–9 copy a decoded row.
final class TranslatePanelWindow: NSPanel {
    var onEscape: (() -> Void)?
    var onCopy: (() -> Void)?
    var onDigit: ((Int) -> Void)?
    var onLetter: ((Character) -> Bool)?   // true when the panel used the key (O, N open explorer links)
    var hasTextSelection: () -> Bool = { false }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            let command = event.modifierFlags.contains(.command)
            switch Int(event.keyCode) {
            case kVK_Escape:
                onEscape?(); return
            case kVK_Return, kVK_ANSI_KeypadEnter:
                onCopy?(); return
            case kVK_ANSI_C where command && !hasTextSelection():
                onCopy?(); return
            default:
                if !command, let ch = event.charactersIgnoringModifiers, let n = Int(ch), (1...9).contains(n) {
                    onDigit?(n); return
                }
                if !command, let c = event.charactersIgnoringModifiers?.lowercased().first, onLetter?(c) == true { return }
            }
        }
        super.sendEvent(event)
    }
}

/// Solid panel background that follows light and dark mode (a see-through panel let the page behind show through).
final class SolidPanelView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = TranslatePanel.Palette.body.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
    }
}

/// Coloured band at the top: teal when translating, indigo when decoding. It says what the panel is doing
/// before anything is read, and holds the panel-wide tools (open in Dev Buddy, pin, close).
/// The band is the drag handle: the window is borderless, so there is no title bar to grab.
final class PanelHeaderView: NSView {
    var colors: (NSColor, NSColor) = (.black, .black) { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: colors.0, ending: colors.1)?.draw(in: bounds, angle: 0)
    }

    /// Buttons and the engine switch keep their clicks. The title and the empty band move the window.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is NSButton || current is NSSegmentedControl { return hit }
            view = current.superview
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

/// A section of the panel: a card on the grey body. The main result's card gets a coloured border.
final class PanelCardView: NSView {
    var accent: NSColor?
    /// Set on the main result: the whole card copies on click, not just its Copy button.
    var onClick: (() -> Void)?
    private var tracking: NSTrackingArea?
    private var hover = false {
        didSet { guard hover != oldValue else { return }; Motion.crossfade(layer); needsDisplay = true }
    }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let tint = hover ? accent : nil
        layer?.backgroundColor = (tint.map { TranslatePanel.Palette.card.blended(withFraction: 0.07, of: $0) ?? TranslatePanel.Palette.card }
                                  ?? TranslatePanel.Palette.card).cgColor
        layer?.cornerRadius = 10
        layer?.borderWidth = accent == nil ? 1 : (hover ? 2 : 1.5)
        layer?.borderColor = (accent ?? TranslatePanel.Palette.cardLine).cgColor
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking); self.tracking = nil }
        if onClick != nil {
            let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
            addTrackingArea(t); tracking = t
        }
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) {
        guard onClick != nil else { return super.mouseDown(with: event) }
        Motion.press(self, to: 0.985)
    }
    override func mouseUp(with event: NSEvent) {
        guard let onClick else { return super.mouseUp(with: event) }
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }
    override func resetCursorRects() { if onClick != nil { addCursorRect(bounds, cursor: .pointingHand) } }
    override func accessibilityPerformPress() -> Bool { onClick?(); return onClick != nil }
}

/// One decoded line: label, value, copy icon. Click (or its number key) copies the value and shows a tick.
final class PanelRowView: NSView {
    let value: String
    var onCopy: ((String) -> Void)?
    private let icon = NSImageView()
    private var hover = false { didSet { guard hover != oldValue else { return }; Motion.crossfade(layer); needsDisplay = true; refreshIcon() } }
    private var justCopied = false
    private var tracking: NSTrackingArea?

    init(index: Int, label: String, value: String, width: CGFloat) {
        self.value = value
        super.init(frame: .zero)
        wantsLayer = true
        let key = TranslatePanel.label(label, size: 13, color: TranslatePanel.Palette.quiet)
        key.lineBreakMode = .byTruncatingTail
        key.toolTip = index <= 9 ? L("\(label) · press \(index) to copy", "\(label) · phím \(index) để chép") : label
        let val = TranslatePanel.wrapping(value, size: 14, mono: true, width: width - 132 - 24 - 50)
        val.isSelectable = false   // the whole row is the copy target: a click must not start a text selection
        icon.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        icon.contentTintColor = TranslatePanel.Palette.quiet
        icon.symbolConfiguration = .init(pointSize: 12, weight: .regular)
        icon.isHidden = true   // shown on hover: the row itself says it can be copied
        for v in [key, val, icon] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            key.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            key.widthAnchor.constraint(equalToConstant: 132),
            key.firstBaselineAnchor.constraint(equalTo: val.firstBaselineAnchor),
            val.leadingAnchor.constraint(equalTo: key.trailingAnchor, constant: 8),
            val.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            val.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            icon.leadingAnchor.constraint(greaterThanOrEqualTo: val.trailingAnchor, constant: 8),
            icon.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L("Copy \(label): \(value)", "Chép \(label): \(value)"))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); tracking = t
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 7
        layer?.backgroundColor = hover ? TranslatePanel.Palette.hover.cgColor : NSColor.clear.cgColor
    }
    override func mouseUp(with event: NSEvent) { copyNow() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    private func refreshIcon() { icon.isHidden = !(hover || justCopied) }
    override func accessibilityPerformPress() -> Bool { copyNow(); return true }

    /// Copies and shows a green tick for 1.2 s (copy-confirm), right where the user looked.
    func copyNow() {
        onCopy?(value)
        justCopied = true; refreshIcon()
        icon.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: L("Copied", "Đã chép"))
        icon.contentTintColor = TranslatePanel.Palette.ok
        Motion.flash(self, TranslatePanel.Palette.okWash)
        icon.wantsLayer = true; Motion.pop(icon)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            self.justCopied = false; self.refreshIcon()
            self.icon.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            self.icon.contentTintColor = TranslatePanel.Palette.quiet
        }
    }
}

/// Small, quick feedback motions for the panel. Each one answers "did that register?": a hover fades in, a press
/// dips, a copy flashes green. All are skipped when Reduce Motion is on (the state still changes, only without motion).
@MainActor
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Fades whatever the layer changes to next (background, border, contents) over `d` seconds.
    static func crossfade(_ layer: CALayer?, _ d: CFTimeInterval = 0.12) {
        guard !reduced, let layer else { return }
        let t = CATransition(); t.type = .fade; t.duration = d
        layer.add(t, forKey: "crossfade")
    }

    /// Scales around the view's centre (layer-backed views anchor at a corner, so the centre is worked out).
    private static func around(_ v: NSView, _ k: CGFloat) -> NSValue {
        guard let layer = v.layer else { return NSValue(caTransform3D: CATransform3DIdentity) }
        let cx = layer.bounds.width * (0.5 - layer.anchorPoint.x), cy = layer.bounds.height * (0.5 - layer.anchorPoint.y)
        var t = CATransform3DMakeTranslation(cx, cy, 0)
        t = CATransform3DScale(t, k, k, 1)
        return NSValue(caTransform3D: CATransform3DTranslate(t, -cx, -cy, 0))
    }

    /// A press: dips to 96 % and springs back in 0.22 s.
    static func press(_ v: NSView, to k: CGFloat = 0.96) {
        guard !reduced, let layer = v.layer else { return }
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [around(v, 1), around(v, k), around(v, 1)]
        a.keyTimes = [0, 0.35, 1]
        a.duration = 0.22
        a.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        layer.add(a, forKey: "press")
    }

    /// A confirmation: grows a little past full size and settles (a tick appearing).
    static func pop(_ v: NSView) {
        guard !reduced, let layer = v.layer else { return }
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [around(v, 0.6), around(v, 1.15), around(v, 1)]
        a.keyTimes = [0, 0.55, 1]
        a.duration = 0.28
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(a, forKey: "pop")
    }

    /// Washes the view's background with `color`, then fades back to what it was, over 0.6 s.
    static func flash(_ v: NSView, _ color: NSColor) {
        guard !reduced, let layer = v.layer else { return }
        var from: CGColor = color.cgColor
        v.effectiveAppearance.performAsCurrentDrawingAppearance { from = color.cgColor }
        let a = CABasicAnimation(keyPath: "backgroundColor")
        a.fromValue = from
        a.toValue = layer.backgroundColor ?? NSColor.clear.cgColor
        a.duration = 0.6
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(a, forKey: "flash")
    }
}

/// Resolves a dynamic colour for the view's light or dark appearance.
@MainActor
func cg(_ c: NSColor, in v: NSView) -> CGColor {
    var out = c.cgColor
    v.effectiveAppearance.performAsCurrentDrawingAppearance { out = c.cgColor }
    return out
}

/// White glyph button in the coloured header (open, pin, close): a soft white disc fades in under the pointer.
final class HeaderButton: NSButton {
    private var tracking: NSTrackingArea?
    private var hover = false { didSet { guard hover != oldValue else { return }; Motion.crossfade(layer); needsDisplay = true } }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 7
        layer?.backgroundColor = hover ? NSColor.white.withAlphaComponent(0.18).cgColor : NSColor.clear.cgColor
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); tracking = t
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { Motion.press(self, to: 0.9); super.mouseDown(with: event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// The filled Copy button. Brightens under the pointer, dips on press, and turns
/// green with a tick after a copy. Drawn here because the system push button has no hover state.
final class PanelFillButton: NSButton {
    var fill: NSColor { didSet { needsDisplay = true } }
    var hot = false { didSet { guard hot != oldValue else { return }; Motion.crossfade(layer); needsDisplay = true } }
    private var tracking: NSTrackingArea?

    init(_ title: String, symbol: String, fill: NSColor, target: AnyObject?, action: Selector) {
        self.fill = fill
        super.init(frame: .zero)
        self.target = target; self.action = action
        isBordered = false; bezelStyle = .regularSquare
        wantsLayer = true
        set(title, symbol: symbol)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ title: String, symbol: String) {
        let t = NSMutableAttributedString()
        let a = NSTextAttachment()
        a.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [.white])))
        if let img = a.image { a.bounds = NSRect(x: 0, y: -1.5, width: img.size.width, height: img.size.height) }
        t.append(NSAttributedString(attachment: a))
        t.append(NSAttributedString(string: " " + title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white]))
        attributedTitle = t
        setAccessibilityLabel(title)
        invalidateIntrinsicContentSize()
    }
    override var intrinsicContentSize: NSSize {
        let s = attributedTitle.size()
        return NSSize(width: ceil(s.width) + 22, height: 24)
    }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 7
        layer?.backgroundColor = (hot ? fill.blended(withFraction: 0.16, of: .white) ?? fill : fill).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = hot ? 0.18 : 0
        layer?.shadowRadius = 3
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        layer?.masksToBounds = false
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); tracking = t
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Full-width pill that opens a link ([globe] Tronscan · mainnet ↗). Under the pointer it takes an indigo tint and
/// border and its arrow turns indigo, so the user sees which one a click (or its key) will open.
final class PanelPillButton: NSButton {
    private var normal: NSAttributedString
    private var hot: NSAttributedString
    private let radius: CGFloat
    private var tracking: NSTrackingArea?
    private var hover = false { didSet { guard hover != oldValue else { return }; Motion.crossfade(layer); paint() } }

    init(title: NSAttributedString, hot: NSAttributedString, height: CGFloat = 34, target: AnyObject?, action: Selector) {
        radius = height / 2
        normal = title; self.hot = hot
        super.init(frame: .zero)
        self.target = target; self.action = action
        isBordered = false; bezelStyle = .regularSquare
        wantsLayer = true
        attributedTitle = title
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = radius
        layer?.backgroundColor = cg(hover ? TranslatePanel.Palette.pillHot : TranslatePanel.Palette.pill, in: self)
        layer?.borderWidth = 1
        layer?.borderColor = hover ? cg(TranslatePanel.Palette.indigo.withAlphaComponent(0.55), in: self) : NSColor.clear.cgColor
    }
    private func paint() {
        attributedTitle = hover ? hot : normal
        needsDisplay = true
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); tracking = t
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { Motion.press(self); super.mouseDown(with: event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    func say(_ title: NSAttributedString, hot: NSAttributedString) { normal = title; self.hot = hot; paint() }

    /// Its key (O / N) was pressed: light it up and dip it as if clicked, so the keyboard gets the same feedback.
    func flash() {
        hover = true
        Motion.press(self)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.hover = false }
    }
}

/// Result window of ⌃⇧T T (option A of design-review/2026-12-09-translate-panel.html).
/// Translating: header band (pin, close) and cards for the models, the source, the translation (main, with Copy),
/// the Lạc Việt dictionary entry and Claude's notes on hard terms. Decoding: the source, the main value (Copy) and
/// one copyable row per other format. ↩ / ⌘C copy the main result; a selection inside the panel copies as usual.
@MainActor
final class TranslatePanel: NSObject, NSWindowDelegate {
    private let panel: TranslatePanelWindow
    private let header = PanelHeaderView()
    private let headerIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let engineSwitch = NSSegmentedControl(labels: ["Apple", "Haiku", "OpenRouter"], trackingMode: .selectAny, target: nil, action: nil)
    private let openButton = HeaderButton()
    private let pinButton = HeaderButton()
    private let closeButton = HeaderButton()
    private let stack = NSStackView()
    private let scrollView = NSScrollView()
    private let hintLabel = NSTextField(labelWithString: "")

    private var source = ""
    private var chosen: [TranslateEngine] = [.apple]
    private var slots: [TranslateSlot] = []
    private var entry: DictEntry?
    private var error: String?
    private var direction = ""
    private var speechCode = "en-US"
    private var notice: String?
    private var decoded: Decoded?
    private var rows: [PanelRowView] = []
    private var pinned = false
    private var linkButtons: [String: PanelPillButton] = [:]
    private var copyButtons: Set<ObjectIdentifier> = []
    private weak var mainCopy: PanelFillButton?
    private var renderCount = 0
    private var primaryActions: [ObjectIdentifier: () -> Void] = [:]
    private var suppressEngineChange = false

    var isShowing: Bool { panel.isVisible }
    var currentSource: String { source }

    /// Called with the text the user copies (main result, a row, the dictionary entry).
    var onCopy: ((String) -> Void)?
    /// The highlighted models changed. Translate the same text with that set.
    var onEngines: (([TranslateEngine], String) -> Void)?
    /// "Open in Dev Buddy" on a decoded value; the button is hidden until this is set.
    var onOpen: ((Decoded, String) -> Void)?
    /// Whether "Open in Dev Buddy" has a page for this kind.
    var canOpen: (Decoded) -> Bool = { _ in true }

    static let width: CGFloat = 700
    /// Around the cards, and inside each of them.
    private static let edge: CGFloat = 20, pad: CGFloat = 18
    private static let maxBody: CGFloat = 640
    private static let maxSource = 2_000
    private static let headerHeight: CGFloat = 54
    private static let footerHeight: CGFloat = 38

    // MARK: Colours (dynamic: resolved when drawn, so light and dark mode both work)

    enum Palette {
        static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
            NSColor(name: nil) { a in
                let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
            }
        }
        static let body = dyn(0xF4F5F7, 0x1A1C20)
        static let card = dyn(0xFFFFFF, 0x25282D)
        static let cardLine = dyn(0xE3E6EA, 0x363A41)
        static let hover = dyn(0xF0F2F4, 0x2F3339)
        static let ink = dyn(0x17191C, 0xE8EAED)
        static let soft = dyn(0x3C4249, 0xCDD1D6)    // ≈ 10:1 on the card
        static let quiet = dyn(0x565F6B, 0xA2A9B2)   // ≥ 5:1 on the card
        static let ok = dyn(0x237040, 0x5CC487)
        static let warn = dyn(0x96590A, 0xE8A94A)
        static let teal = dyn(0x0B7A83, 0x3FB8C1)
        static let indigo = dyn(0x4A4FB0, 0x8E93EA)
        static let wordClass = teal
        static let pill = dyn(0xECEEF1, 0x30343A)
        static let pillHot = dyn(0xE6E7FA, 0x33365A)   // indigo tint under the pointer; ink stays ≥ 10:1
        static let okWash = dyn(0xDDF1E4, 0x1F3A2A)    // a copied row flashes this, then fades back
        // the Copy button after a copy: deep green in both modes, white text ≥ 4.5:1
        static let okFill = NSColor(srgbRed: 0x23 / 255, green: 0x70 / 255, blue: 0x40 / 255, alpha: 1)
        // filled Copy buttons: the same deep tone in light and dark, so white text keeps ≥ 4.5:1 (5.1 and 6.6)
        static let tealFill = NSColor(srgbRed: 0x0B / 255, green: 0x7A / 255, blue: 0x83 / 255, alpha: 1)
        static let indigoFill = NSColor(srgbRed: 0x4A / 255, green: 0x4F / 255, blue: 0xB0 / 255, alpha: 1)
        // header bands: white text stays ≥ 4.5:1 across the whole gradient
        static let tealBand = (NSColor(srgbRed: 0x0A / 255, green: 0x66 / 255, blue: 0x6E / 255, alpha: 1),
                               NSColor(srgbRed: 0x0E / 255, green: 0x76 / 255, blue: 0x80 / 255, alpha: 1))
        static let indigoBand = (NSColor(srgbRed: 0x37 / 255, green: 0x3B / 255, blue: 0x90 / 255, alpha: 1),
                                 NSColor(srgbRed: 0x47 / 255, green: 0x4C / 255, blue: 0xAA / 255, alpha: 1))
    }

    override init() {
        panel = TranslatePanelWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 200),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: true)
        super.init()
        configure()
    }

    // MARK: Public

    func showSlots(source: String, slots: [TranslateSlot], entry: DictEntry?, direction: String, speech: String, notice: String?) {
        let place = !panel.isVisible || (!pinned && self.source != source)
        self.source = source
        self.slots = slots
        self.chosen = slots.map(\.engine)
        self.entry = entry
        self.direction = direction
        self.speechCode = speech
        self.notice = notice
        self.error = nil
        self.decoded = nil
        render(resetPosition: place)
    }

    /// A machine value (timestamp, JWT, Base64, JSON…) was selected: show it decoded instead of translated.
    /// `takeKeys: false` shows the panel without the keyboard (opened by a selection, not by the user): typing
    /// stays in their app, and `closeIfPassive()` drops it on their next click elsewhere.
    func showDecoded(source: String, _ d: Decoded, takeKeys: Bool = true) {
        self.source = source; entry = nil; slots = []; error = nil; notice = nil; decoded = d
        self.takeKeys = takeKeys
        render(resetPosition: !panel.isVisible || !pinned)
    }

    private var takeKeys = true

    func closeIfPassive() {
        if panel.isVisible, !panel.isKeyWindow, !pinned { close() }
    }

    func showError(_ message: String, source: String? = nil) {
        if let source { self.source = source } else if !panel.isVisible { self.source = ""; entry = nil }
        slots = []; error = message; notice = nil; decoded = nil
        render(resetPosition: !panel.isVisible)
    }

    func close() {
        if NowSpeaker.shared.owner == "translate" { NowSpeaker.shared.stop() }
        panel.orderOut(nil)
    }

    // MARK: Content

    private func render(resetPosition: Bool) {
        defer { takeKeys = true }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = []; primaryActions = [:]; linkButtons = [:]; copyButtons = []; mainCopy = nil
        renderCount += 1
        if let d = decoded { renderDecoded(d) } else { renderTranslation() }
        present(resetPosition: resetPosition)
    }

    private var inner: CGFloat { Self.width - 2 * Self.edge - 2 * Self.pad }

    private func seconds(_ t: TimeInterval) -> String {
        Lang.current == .vi ? String(format: "%.1f giây", t).replacingOccurrences(of: ".", with: ",") : String(format: "%.1f s", t)
    }

    private func renderTranslation() {
        header.colors = Palette.tealBand
        headerIcon.image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: nil)
        titleLabel.stringValue = direction.isEmpty ? L("Translate", "Dịch") : direction
        subtitleLabel.stringValue = L("Word by word. Other readings sit on each cloud model.", "Sát từng từ. Góc dịch khác nằm ở từng model cloud.")
        openButton.isHidden = true
        let ready = slots.contains { $0.text != nil }
        setHint(ready ? [(["↩", "⌘C"], L("copy the first translation", "chép bản dịch đầu")), (["Esc"], L("close", "đóng"))]
                      : [(["Esc"], L("close", "đóng"))])

        if !source.isEmpty {
            let words = source.split(whereSeparator: \.isWhitespace).count
            let shown = source.count > Self.maxSource ? String(source.prefix(Self.maxSource)) + "…" : source
            let speak = iconButton("speaker.wave.2", L("Listen", "Nghe câu gốc"), #selector(speakSource))
            addCard(title: L("Original · \(words) \(words == 1 ? "word" : "words")", "Gốc · \(words) từ"), tools: [speak, copySource()],
                    body: [Self.wrapping(shown.trimmingCharacters(in: .whitespacesAndNewlines), size: 15, color: Palette.soft, width: inner)])
        }

        if let notice {
            addCard(title: nil, accent: Palette.teal, tools: [], body: [Self.wrapping(notice, size: 15, color: Palette.ink, width: inner)])
        } else if slots.isEmpty {
            let body = Self.wrapping("⚠︎ " + (error ?? L("Translating…", "Đang dịch…")), size: 15, color: error == nil ? Palette.quiet : Palette.warn, width: inner)
            addCard(title: nil, accent: error == nil ? Palette.teal : Palette.warn, tools: [], body: [body])
        } else {
            addEngineSwitch()
            for slot in slots { addModelCard(slot) }
        }

        if let entry {
            let copyEntry = iconButton("doc.on.doc", L("Copy dictionary entry", "Chép mục từ điển"), #selector(copyDictionary))
            addCard(title: L("Lạc Việt dictionary", "Từ điển Lạc Việt"), tools: [copyEntry], body: [dictionaryField(entry)])
        }
    }

    private func renderDecoded(_ d: Decoded) {
        header.colors = Palette.indigoBand
        headerIcon.image = NSImage(systemSymbolName: Self.symbol(for: d.kind), accessibilityDescription: nil)
        titleLabel.stringValue = L("Decode", "Giải mã")
        subtitleLabel.stringValue = d.kind
        engineSwitch.isHidden = true
        openButton.isHidden = onOpen == nil || !canOpen(d)   // only kinds with a page tool (time, JWT, JSON…)

        let shown = source.count > 400 ? String(source.prefix(400)) + "…" : source
        addCard(title: L("Original", "Gốc"), tools: [copySource()], body: [Self.wrapping(shown, size: 14, color: Palette.soft, mono: true, width: inner)])
        if let c = d.swatch, c.count == 4 { addSwatch(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])) }

        // The main card holds what ↩ copies: the first row when that is the copy target (a time), otherwise the
        // whole copy target (JWT payload, formatted JSON, decoded text) under its own name.
        guard let first = d.rows.first else { return }
        let isMain = first.value == d.copy || first.value.hasPrefix(d.copy + ",") || d.rows.count == 1
        let mainTitle = isMain ? first.label : d.copyLabel.prefix(1).uppercased() + d.copyLabel.dropFirst()
        let mainValue = isMain ? first.value : d.copy
        let long = mainValue.count > 80 || mainValue.contains("\n")
        let copy = primaryButton(L("Copy", "Chép"), accent: Palette.indigoFill) { [weak self] in self?.copyMain() }
        let mainField = Self.wrapping(mainValue, size: long ? 14 : 17, weight: long ? .regular : .semibold, color: Palette.ink, mono: true, width: inner)
        let mainCard = addCard(title: mainTitle, accent: Palette.indigo, tools: [copy], body: [mainField])
        copyOnClick(mainCard, copy, text: mainField)
        if !d.links.isEmpty { addLinks(d.links, caution: d.caution) }
        let rest = isMain ? Array(d.rows.dropFirst()) : d.rows.filter { $0.value != d.copy }
        let n = min(rest.count, 9)
        var hint: [(keys: [String], text: String)] = [(["↩"], L("copy \(d.copyLabel)", "chép \(d.copyLabel)"))]
        for l in d.links { if let k = l.key { hint.append(([k], l.title.components(separatedBy: " · ")[0])) } }
        if n > 0 { hint.append((n > 1 ? ["1", "\(n)"] : ["1"], L("copy a row", "chép dòng"))) }
        hint.append((["Esc"], L("close", "đóng")))
        setHint(hint)
        guard !rest.isEmpty else { return }
        let list = NSStackView()
        list.orientation = .vertical; list.spacing = 0; list.alignment = .leading
        for (i, r) in rest.enumerated() {
            let row = PanelRowView(index: i + 1, label: r.label, value: r.value, width: Self.width - 2 * Self.edge - 8)
            row.onCopy = { [weak self] v in self?.onCopy?(v) }
            row.translatesAutoresizingMaskIntoConstraints = false
            list.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.edge - 8).isActive = true
            rows.append(row)
        }
        addCard(title: nil, tools: [], body: [list], inset: 4)
    }

    /// Word class as the dictionary writes it (Vietnamese) → what the panel shows. The parsed value stays Vietnamese.
    private static func posLabel(_ pos: String) -> String {
        guard Lang.current == .en else { return pos }
        let names = ["ngoại động từ": "transitive verb", "nội động từ": "intransitive verb", "trợ động từ": "auxiliary verb",
                     "động từ": "verb", "danh từ": "noun", "tính từ": "adjective", "phó từ": "adverb", "giới từ": "preposition",
                     "liên từ": "conjunction", "thán từ": "interjection", "đại từ": "pronoun", "mạo từ": "article",
                     "từ hạn định": "determiner", "số từ": "numeral", "thành ngữ": "idiom", "tiền tố": "prefix",
                     "hậu tố": "suffix", "viết tắt": "abbreviation"]
        return names[pos] ?? pos
    }

    private func dictionaryField(_ e: DictEntry) -> NSTextField {
        let out = NSMutableAttributedString()
        out.append(Self.attr(e.head, size: 14, color: Palette.ink, weight: .semibold))
        if let ipa = e.ipa { out.append(Self.attr("   /\(ipa)/", size: 13, color: Palette.quiet)) }
        for g in e.groups {
            out.append(Self.attr("\n" + Self.posLabel(g.pos), size: 11.5, color: Palette.wordClass, weight: .semibold))
            for (i, sense) in g.senses.enumerated() {
                out.append(Self.attr("\n\(i + 1). ", size: 14, color: Palette.quiet))
                out.append(Self.attr(sense.text, size: 14, color: Palette.ink, indent: 16))
                if let ex = sense.example {
                    out.append(Self.attr("\n" + ex, size: 13, color: Palette.soft, italic: true, indent: 16, first: 16))
                }
            }
        }
        if let syn = e.synonyms {
            out.append(Self.attr(L("\nSynonyms: ", "\nĐồng nghĩa: "), size: 13, color: Palette.quiet))
            out.append(Self.attr(syn, size: 13, color: Palette.soft))
        }
        return Self.wrapping(out, width: inner)
    }

    /// Explorer links for the decoded value: one line per thing it could be, a full-width button per network.
    /// Opened in the browser only on click (or O / N); the app never fetches them.
    private func addLinks(_ links: [Decoded.Link], caution: String?) {
        var body: [NSView] = []
        var targets: [String] = []
        for l in links where !targets.contains(l.target) { targets.append(l.target) }
        for target in targets {
            let line = NSStackView()
            line.orientation = .horizontal; line.spacing = 8; line.alignment = .centerY
            line.distribution = .fill
            let name = Self.label(target, size: 13, weight: .semibold, color: Palette.ink)
            name.widthAnchor.constraint(equalToConstant: 104).isActive = true
            line.addArrangedSubview(name)
            let buttons = NSStackView()
            buttons.orientation = .horizontal; buttons.spacing = 8; buttons.distribution = .fillEqually
            for link in links where link.target == target {
                let title = link.title
                // [globe] Tronscan · mainnet ↗: a web page opens. Its key (O / N) is in the footer and the tooltip.
                func face(_ arrow: NSColor) -> NSAttributedString {
                    let t = NSMutableAttributedString()
                    t.append(Self.symbol(link.symbol, size: 12.5))
                    t.append(NSAttributedString(string: "  " + title + "  ", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: Palette.ink]))
                    t.append(Self.symbol("arrow.up.right", size: 10.5, color: arrow))
                    return t
                }
                let b = PanelPillButton(title: face(Palette.quiet), hot: face(Palette.indigo), target: self, action: #selector(linkPressed(_:)))
                linkButtons[link.url] = b
                b.toolTip = link.url.replacingOccurrences(of: "reveal:", with: "") + (link.key.map { L("\nKey: \($0)", "\nPhím \($0)") } ?? "")
                b.setAccessibilityLabel(L("Open \(target) with \(title)", "Mở \(target) bằng \(title)"))
                primaryActions[ObjectIdentifier(b)] = { [weak self] in self?.open(link) }
                buttons.addArrangedSubview(b)
            }
            line.addArrangedSubview(buttons)
            line.translatesAutoresizingMaskIntoConstraints = false
            line.widthAnchor.constraint(equalToConstant: inner).isActive = true
            body.append(line)
        }
        if let caution {
            let s = NSMutableAttributedString()
            s.append(Self.attr("⚠︎ ", size: 12.5, color: Palette.warn, weight: .semibold))
            s.append(Self.attr(caution, size: 12.5, color: Palette.warn))
            body.append(Self.wrapping(s, width: inner))
        }
        addCard(title: links.allSatisfy(\.isWeb) ? L("Open in the browser", "Mở trên trình duyệt") : L("Open", "Mở"), tools: [], body: body)
    }
    /// A sample of the decoded colour, on a checkerboard so transparency shows.
    private func addSwatch(_ color: NSColor) {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 8
        v.layer?.masksToBounds = true
        let checker = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            NSColor(white: 0.85, alpha: 1).setFill(); r.fill()
            NSColor(white: 1, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 6, height: 6).fill(); NSRect(x: 6, y: 6, width: 6, height: 6).fill()
            return true
        }
        v.layer?.backgroundColor = NSColor(patternImage: checker).cgColor
        let fill = CALayer()
        fill.backgroundColor = color.cgColor
        fill.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        fill.frame = NSRect(x: 0, y: 0, width: inner, height: 48)
        v.layer?.addSublayer(fill)
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: inner).isActive = true
        v.heightAnchor.constraint(equalToConstant: 48).isActive = true
        v.setAccessibilityElement(true)
        v.setAccessibilityLabel(L("Colour sample", "Ô màu mẫu"))
        addCard(title: nil, tools: [], body: [v])
    }

    /// The footer: each shortcut drawn as a key with a border, then what it does.
    private func setHint(_ items: [(keys: [String], text: String)]) {
        let out = NSMutableAttributedString()
        let text: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Palette.quiet]
        for (i, item) in items.enumerated() {
            if i > 0 { out.append(NSAttributedString(string: "     ", attributes: text)) }
            for (k, key) in item.keys.enumerated() {
                if k > 0 { out.append(NSAttributedString(string: key.count == 1 && Int(key) != nil ? "–" : " ", attributes: text)) }
                let a = NSTextAttachment()
                a.image = Self.keycap(key)
                a.bounds = NSRect(x: 0, y: -4, width: a.image!.size.width, height: a.image!.size.height)
                out.append(NSAttributedString(attachment: a))
            }
            out.append(NSAttributedString(string: " " + item.text, attributes: text))
        }
        hintLabel.attributedStringValue = out
    }

    /// A key as on a keyboard: the label in a rounded square. Drawn when shown, so it follows light and dark mode.
    static func keycap(_ key: String, height: CGFloat = 16) -> NSImage {
        let font = NSFont.systemFont(ofSize: key.count > 1 ? 9.5 : 10.5, weight: .semibold)
        let label = NSAttributedString(string: key, attributes: [.font: font, .foregroundColor: Palette.soft])
        let width = max(height, ceil(label.size().width) + 8)
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { r in
            let box = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            Palette.card.setFill(); box.fill()
            Palette.quiet.withAlphaComponent(0.7).setStroke(); box.lineWidth = 1; box.stroke()
            let size = label.size()
            label.draw(at: NSPoint(x: (r.width - size.width) / 2, y: (r.height - size.height) / 2 + 0.5))
            return true
        }
    }

    private static func symbol(_ name: String, size: CGFloat, color: NSColor = Palette.ink) -> NSAttributedString {
        let a = NSTextAttachment()
        a.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(paletteColors: [color])))
        if let img = a.image { a.bounds = NSRect(x: 0, y: -2, width: img.size.width, height: img.size.height) }
        return NSAttributedString(attachment: a)
    }

    @objc private func linkPressed(_ sender: NSButton) { primaryActions[ObjectIdentifier(sender)]?() }

    private func open(_ link: Decoded.Link) {
        if link.url.hasPrefix("reveal:") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: String(link.url.dropFirst(7)))])
        } else if let url = URL(string: link.url) {
            NSWorkspace.shared.open(url)
        }
        if !pinned { close() }
    }

    static func symbol(for kind: String) -> String {
        let k = kind.lowercased()
        if k.hasPrefix("colour") || k.hasPrefix("màu") { return "paintpalette" }
        if k.contains("path") || k.contains("đường dẫn") { return "doc.text.magnifyingglass" }
        if k.hasPrefix("date") || k.hasPrefix("ngày giờ") { return "calendar" }
        if k.hasPrefix("object") { return "curlybraces" }
        if k.contains("block") { return "cube" }
        if k.contains("giao dịch") || k.contains("transaction") { return "arrow.left.arrow.right" }
        if kind.contains("TRON") { return "wallet.pass" }
        if kind.hasPrefix("Timestamp") || kind.hasPrefix("Mongo") { return "clock" }
        if kind.hasPrefix("JWT") { return "key" }
        if kind.contains("JSON") { return "curlybraces" }
        if kind.hasPrefix("Base64") { return "doc.text" }
        return "link"
    }

    // MARK: Building blocks

    /// The model row sits above the result cards. Original and Lạc Việt are separate and do not follow a model.
    private func addEngineSwitch() {
        engineSwitch.isHidden = onEngines == nil
        selectChosen()
        engineSwitch.constraints.filter { $0.firstAttribute == .width }.forEach { $0.isActive = false }
        engineSwitch.widthAnchor.constraint(equalToConstant: inner).isActive = true
        let note = Self.label(L("Every highlighted model translates.", "Mỗi model đang bật đều được dịch."), size: 12.5, color: Palette.quiet)
        addCard(title: nil, tools: [], body: [note, engineSwitch])
    }

    private func selectChosen() {
        suppressEngineChange = true
        for (i, engine) in TranslateEngine.order.enumerated() {
            engineSwitch.setSelected(chosen.contains(engine), forSegment: i)
        }
        suppressEngineChange = false
    }

    private func addModelCard(_ slot: TranslateSlot) {
        let body: NSView
        let accent: NSColor
        if let message = slot.error {
            body = Self.wrapping("⚠︎ " + message, size: 15, color: Palette.warn, width: inner)
            accent = Palette.warn
        } else if let text = slot.text {
            body = Self.wrapping(text, size: 18, weight: .semibold, color: Palette.ink, width: inner)
            accent = Palette.teal
        } else {
            body = Self.wrapping(L("Translating…", "Đang dịch…"), size: 15, color: Palette.quiet, width: inner)
            accent = Palette.teal
        }
        var parts = [body]
        if !slot.terms.isEmpty {
            let s = NSMutableAttributedString()
            s.append(Self.attr(L("Other readings", "Góc dịch khác"), size: 12.5, color: Palette.quiet, weight: .semibold))
            for t in slot.terms {
                s.append(Self.attr("\n", size: 6, color: .clear))
                s.append(Self.attr(t.term, size: 14, color: Palette.ink, weight: .semibold))
                s.append(Self.attr("  " + t.meaning, size: 14, color: Palette.soft))
            }
            parts.append(Self.wrapping(s, width: inner))
        }
        let copy = slot.text.map { text in
            primaryButton(L("Copy", "Chép"), accent: Palette.tealFill) { [weak self] in self?.onCopy?(text) }
        }
        let card = addCard(title: slot.engine.chip, accent: accent, tools: copy.map { [$0] } ?? [], body: parts)
        if let copy, let field = body as? NSTextField { copyOnClick(card, copy, text: field) }
    }

    @discardableResult
    private func addCard(title: String?, accent: NSColor? = nil, tools: [NSView], body: [NSView], inset: CGFloat = 18) -> PanelCardView {
        let card = PanelCardView()
        card.accent = accent
        card.wantsLayer = true
        card.translatesAutoresizingMaskIntoConstraints = false
        let col = NSStackView()
        col.orientation = .vertical; col.alignment = .leading; col.spacing = 10
        col.edgeInsets = NSEdgeInsets(top: inset == Self.pad ? 14 : 4, left: inset, bottom: inset == Self.pad ? 18 : 4, right: inset)
        col.translatesAutoresizingMaskIntoConstraints = false
        if let title {
            let head = NSStackView()
            head.orientation = .horizontal; head.spacing = 4; head.alignment = .centerY
            head.addArrangedSubview(Self.label(title, size: 12.5, weight: .semibold, color: Palette.quiet))
            let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            head.addArrangedSubview(spacer)
            tools.forEach { head.addArrangedSubview($0) }
            head.translatesAutoresizingMaskIntoConstraints = false
            col.addArrangedSubview(head)
            head.widthAnchor.constraint(equalToConstant: inner).isActive = true
            head.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        }
        body.forEach { col.addArrangedSubview($0) }
        card.addSubview(col)
        NSLayoutConstraint.activate([
            col.topAnchor.constraint(equalTo: card.topAnchor), col.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            col.leadingAnchor.constraint(equalTo: card.leadingAnchor), col.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.edge).isActive = true
        return card
    }

    /// The whole card copies, the same as its Copy button. The card shows its own hover; the button lights up only
    /// under the pointer. The text stops being selectable (a click must copy, not start a selection).
    private func copyOnClick(_ card: PanelCardView, _ button: PanelFillButton, text: NSTextField) {
        text.isSelectable = false
        card.toolTip = L("Click to copy (↩)", "Bấm để chép (↩)")
        card.onClick = { [weak self, weak button] in
            guard let self, let button else { return }
            self.primaryPressed(button)
        }
        card.setAccessibilityElement(true)
        card.setAccessibilityRole(.button)
        card.setAccessibilityLabel(L("Copy: ", "Chép: ") + text.stringValue)
        card.updateTrackingAreas()
    }

    /// The whole original, also what is cut off on the card. The panel stays, the translation can still be taken.
    private func copySource() -> NSButton {
        func face(_ symbol: String, _ word: String, _ color: NSColor) -> NSAttributedString {
            let t = NSMutableAttributedString(string: "\u{00A0}\u{00A0}")
            t.append(Self.symbol(symbol, size: 12, color: color))
            t.append(NSAttributedString(string: "  " + word + "\u{00A0}\u{00A0}\u{00A0}", attributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium), .foregroundColor: color]))
            return t
        }
        let word = L("Copy original", "Chép gốc"), done = L("Copied", "Đã chép")
        let b = PanelPillButton(title: face("doc.on.doc", word, Palette.soft), hot: face("doc.on.doc", word, Palette.ink), height: 28, target: self, action: #selector(linkPressed(_:)))
        b.toolTip = L("Copy the original text", "Chép lại đoạn gốc")
        b.setAccessibilityLabel(L("Copy the original text", "Chép lại đoạn gốc"))
        primaryActions[ObjectIdentifier(b)] = { [weak self, weak b] in
            guard let self, let b else { return }
            self.onCopy?(self.source)
            b.say(face("checkmark", done, Palette.ink), hot: face("checkmark", done, Palette.ink))
            NSAccessibility.post(element: b, notification: .announcementRequested, userInfo: [.announcement: done, .priority: NSAccessibilityPriorityLevel.high.rawValue])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak b] in b?.say(face("doc.on.doc", word, Palette.soft), hot: face("doc.on.doc", word, Palette.ink)) }
        }
        return b
    }

    private func iconButton(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.isBordered = false
        b.bezelStyle = .regularSquare
        b.contentTintColor = Palette.quiet
        b.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        b.toolTip = tip
        b.setAccessibilityLabel(tip)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 26).isActive = true
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return b
    }

    private func primaryButton(_ title: String, accent: NSColor, _ action: @escaping () -> Void) -> PanelFillButton {
        let b = PanelFillButton(title, symbol: "doc.on.doc", fill: accent, target: self, action: #selector(primaryPressed(_:)))
        b.toolTip = L("Copy (↩)", "Chép (↩)")
        b.wantsLayer = true
        primaryActions[ObjectIdentifier(b)] = action
        copyButtons.insert(ObjectIdentifier(b))
        if mainCopy == nil { mainCopy = b }   // ↩ copies the first result: its button confirms
        return b
    }
    @objc private func primaryPressed(_ sender: NSButton) {
        Motion.press(sender)
        primaryActions[ObjectIdentifier(sender)]?()
        if copyButtons.contains(ObjectIdentifier(sender)) { confirmCopied(sender) }
    }

    /// The Copy button turns green with a tick for a moment: the click (or ↩) registered.
    private func confirmCopied(_ b: NSButton) {
        guard let b = b as? PanelFillButton else { return }
        if b.fill == Palette.okFill { Motion.pop(b); return }   // already showing "Copied"
        let accent = b.fill
        b.set(L("Copied", "Đã chép"), symbol: "checkmark")
        b.fill = Palette.okFill
        Motion.pop(b)
        NSAccessibility.post(element: b, notification: .announcementRequested,
                             userInfo: [.announcement: L("Copied", "Đã chép"), .priority: NSAccessibilityPriorityLevel.high.rawValue])
        let shown = renderCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak b] in
            guard let self, let b, self.renderCount == shown else { return }
            b.set(L("Copy", "Chép"), symbol: "doc.on.doc")
            b.fill = accent
        }
    }

    static func label(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        return f
    }

    static func wrapping(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Palette.ink,
                         mono: Bool = false, width: CGFloat) -> NSTextField {
        wrapping(attr(s, size: size, color: color, weight: weight, mono: mono), width: width)
    }

    static func wrapping(_ s: NSAttributedString, width: CGFloat) -> NSTextField {
        let f = NSTextField(labelWithAttributedString: s)
        f.isSelectable = true
        f.allowsEditingTextAttributes = true   // keeps the styling when text is selected
        f.lineBreakMode = .byWordWrapping
        f.maximumNumberOfLines = 0
        f.cell?.wraps = true
        f.cell?.truncatesLastVisibleLine = false
        f.preferredMaxLayoutWidth = width
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    static func attr(_ s: String, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular, italic: Bool = false,
                     mono: Bool = false, indent: CGFloat = 0, first: CGFloat = 0) -> NSAttributedString {
        var font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        if italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        p.headIndent = indent          // wrapped lines of a sense or an example line up under its text
        p.firstLineHeadIndent = first
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }

    // MARK: Actions

    private func copyMain() {
        if let decoded { onCopy?(decoded.copy) }
        else if let text = slots.first(where: { $0.text != nil })?.text { onCopy?(text) }
        else { return }
        if let b = mainCopy { Motion.press(b); confirmCopied(b) }
        guard !pinned else { return }
        if Motion.reduced { close(); return }
        // Long enough to see "Copied", short enough not to wait for it. A new result in the meantime keeps the panel.
        let shown = renderCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.renderCount == shown, !self.pinned else { return }
            self.close()
        }
    }

    @objc private func copyDictionary() {
        guard let e = entry else { return }
        var lines = [e.head + (e.ipa.map { " /\($0)/" } ?? "")]
        for g in e.groups {
            lines.append(Self.posLabel(g.pos))
            for (i, s) in g.senses.enumerated() { lines.append("\(i + 1). \(s.text)" + (s.example.map { " (\($0))" } ?? "")) }
        }
        onCopy?(lines.joined(separator: "\n"))
    }

    /// Vietnamese is read by the voice kit when it is downloaded (Settings › Voice), anything else by the macOS voice.
    @objc private func speakSource() {
        NowSpeaker.shared.toggle(String(source.prefix(600)), owner: "translate", language: speechCode)
    }

    @objc private func engineChanged() {
        if suppressEngineChange || source.isEmpty { return }
        var picked: [TranslateEngine] = []
        for i in 0..<engineSwitch.segmentCount where engineSwitch.isSelected(forSegment: i) {
            picked.append(TranslateEngine.order[i])
        }
        if picked.isEmpty {
            selectChosen()
            return
        }
        guard picked != chosen else { return }
        onEngines?(picked, source)
    }

    @objc private func openInDevTools() {
        guard let decoded else { return }
        onOpen?(decoded, source)
        if !pinned { close() }
    }

    @objc private func togglePin() {
        pinned.toggle()
        pinButton.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: nil)
        Motion.pop(pinButton)
        pinButton.toolTip = pinned ? L("Unpin (closes when you click elsewhere)", "Bỏ ghim (bảng tự đóng khi bấm ra ngoài)")
                                   : L("Pin (stays open)", "Ghim bảng (không tự đóng)")
        pinButton.setAccessibilityLabel(pinButton.toolTip)
    }

    @objc private func closePressed() { close() }

    // MARK: Layout

    private func configure() {
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.close() }
        panel.onCopy = { [weak self] in self?.copyMain() }
        panel.onLetter = { [weak self] c in
            guard let self, let d = self.decoded, !d.links.isEmpty else { return false }
            guard let link = d.links.first(where: { $0.key?.lowercased() == String(c) }) else { return false }
            if let b = self.linkButtons[link.url], !Motion.reduced {
                b.flash()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in self?.open(link) }
            } else {
                self.open(link)
            }
            return true
        }
        panel.onDigit = { [weak self] n in
            guard let self, n <= self.rows.count else { return }
            self.rows[n - 1].copyNow()
        }
        panel.hasTextSelection = { [weak self] in
            guard let self, let editor = self.panel.firstResponder as? NSTextView else { return false }
            return editor.selectedRange().length > 0
        }

        let root = SolidPanelView()
        root.wantsLayer = true
        panel.contentView = root

        // header band
        headerIcon.contentTintColor = .white
        headerIcon.symbolConfiguration = .init(pointSize: 14, weight: .semibold)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold); titleLabel.textColor = .white
        subtitleLabel.font = .systemFont(ofSize: 12); subtitleLabel.textColor = NSColor.white.withAlphaComponent(0.88)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        engineSwitch.target = self; engineSwitch.action = #selector(engineChanged)
        engineSwitch.controlSize = .regular
        engineSwitch.segmentDistribution = .fillEqually
        engineSwitch.translatesAutoresizingMaskIntoConstraints = false
        engineSwitch.setContentHuggingPriority(.defaultLow, for: .horizontal)
        engineSwitch.setAccessibilityLabel(L("Translation models. Every highlighted model translates.", "Model dịch. Mỗi model đang bật đều được dịch."))
        engineSwitch.setToolTip(L("On or off. Every highlighted model translates.", "Bật hoặc tắt. Mỗi model đang bật đều được dịch."), forSegment: 0)
        engineSwitch.setToolTip(L("On or off. Every highlighted model translates.", "Bật hoặc tắt. Mỗi model đang bật đều được dịch."), forSegment: 1)
        engineSwitch.setToolTip(L("On or off. Every highlighted model translates.", "Bật hoặc tắt. Mỗi model đang bật đều được dịch."), forSegment: 2)
        let headerButtons: [(NSButton, String, String, Selector)] = [
            (openButton, "arrow.up.forward.square", L("Open in Dev Buddy", "Mở trong Dev Buddy"), #selector(openInDevTools)),
            (pinButton, "pin", L("Pin (stays open)", "Ghim bảng (không tự đóng)"), #selector(togglePin)),
            (closeButton, "xmark", L("Close (Esc)", "Đóng (Esc)"), #selector(closePressed)),
        ]
        for (b, sym, tip, sel) in headerButtons {
            b.image = NSImage(systemSymbolName: sym, accessibilityDescription: tip)
            b.isBordered = false; b.bezelStyle = .regularSquare
            b.contentTintColor = .white
            b.symbolConfiguration = .init(pointSize: 13, weight: .medium)
            b.target = self; b.action = sel
            b.toolTip = tip; b.setAccessibilityLabel(tip)
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        }
        let flex = NSView(); flex.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [headerIcon, titleLabel, subtitleLabel, flex, openButton, pinButton, closeButton])
        bar.orientation = .horizontal; bar.spacing = 7; bar.alignment = .centerY
        bar.setCustomSpacing(10, after: subtitleLabel)
        bar.edgeInsets = NSEdgeInsets(top: 0, left: Self.edge, bottom: 0, right: 12)
        bar.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(bar)

        // body
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: Self.edge, left: Self.edge, bottom: Self.edge, right: Self.edge)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        scrollView.documentView = doc
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        // footer
        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = Palette.quiet
        let footLine = NSBox(); footLine.boxType = .separator

        for v in [header, scrollView, footLine, hintLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            bar.leadingAnchor.constraint(equalTo: header.leadingAnchor), bar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            bar.topAnchor.constraint(equalTo: header.topAnchor), bar.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footLine.topAnchor),

            doc.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            doc.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor), stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor), stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),

            footLine.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footLine.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footLine.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.footerHeight),
            hintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.edge),
            hintLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.footerHeight / 2),
        ])
    }

    private func present(resetPosition: Bool) {
        stack.layoutSubtreeIfNeeded()
        let bodyHeight = ceil(stack.fittingSize.height)
        // Tall texts scroll; on a small screen sooner.
        let room = (Self.mouseScreen?.visibleFrame.height ?? 900) - 40 - Self.headerHeight - Self.footerHeight
        let clampedBody = min(max(bodyHeight, 60), Self.maxBody, max(room, 200))
        let height = Self.headerHeight + clampedBody + Self.footerHeight + 1

        let opening = !panel.isVisible
        var frame = panel.frame
        frame.size = NSSize(width: Self.width, height: height)
        if resetPosition || !panel.isVisible {
            frame.origin = Self.originNearMouse(size: frame.size)
        } else {
            frame.origin.y += panel.frame.height - height // grow downwards, keep the top edge
        }
        header.needsDisplay = true
        scrollView.documentView?.scroll(.zero)
        guard opening, !Motion.reduced else {
            panel.alphaValue = 1
            panel.setFrame(frame, display: true)
            if takeKeys { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
            return
        }
        panel.alphaValue = 0
        panel.setFrame(frame.offsetBy(dx: 0, dy: 6), display: true)
        let cards = stack.arrangedSubviews.prefix(6)
        cards.forEach { $0.alphaValue = 0 }
        if takeKeys { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(frame, display: true)
        }
        let shown = renderCount
        for (i, card) in cards.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 + 0.035 * Double(i)) { [weak self, weak card] in
                guard let self, let card, self.renderCount == shown else { card?.alphaValue = 1; return }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.16
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    card.animator().alphaValue = 1
                }
            }
        }
    }

    private static var mouseScreen: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    }
    private static func originNearMouse(size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let visible = mouseScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: mouse.x - 40, y: mouse.y - size.height - 16)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        if origin.y < visible.minY + 8 { origin.y = max(min(mouse.y + 16, visible.maxY - size.height - 8), visible.minY + 8) }
        return origin
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        if !pinned { close() } // clicked elsewhere; a pinned panel stays until Esc or ✕
    }

    #if DEBUG_PANEL
    /// Renders the panel with canned data into a PNG, to look at the layout without the hotkey.
    func snapshot(to url: URL) {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif
}

/// Top-down document view for the scrolling body.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
