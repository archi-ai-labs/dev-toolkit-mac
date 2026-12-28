import AppKit
import ApplicationServices

/// The text selected in the focused element, read through Accessibility. Never sends ⌘C and never touches the
/// clipboard, so it can run after every selection.
/// Chrome and Electron apps (Cursor, VS Code, Slack…) build their accessibility tree only when asked: the first
/// read in such an app sets `AXManualAccessibility` on it, and web pages are read through text markers.
@MainActor
enum SelectedText {
    private static var askedApps: Set<pid_t> = []

    /// `retry` runs once more a moment later when the app has just been asked to build its tree.
    static func read(retry: @escaping (String?) -> Void) {
        guard Permissions.granted(.accessibility), let front = NSWorkspace.shared.frontmostApplication else { return retry(nil) }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)   // a busy app must not freeze the menu bar app
        if let text = selection(in: app) { return retry(text) }
        guard !askedApps.contains(pid) else { return retry(nil) }
        askedApps.insert(pid)
        // Chromium and Electron honour this flag; other apps answer "unsupported" and nothing changes.
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { retry(selection(in: app)) }
    }

    private static func selection(in app: AXUIElement) -> String? {
        guard let element: AXUIElement = copy(app, kAXFocusedUIElementAttribute) else { return nil }
        if let subrole: String = copy(element, kAXSubroleAttribute), subrole == kAXSecureTextFieldSubrole as String { return nil }
        var text: String? = copy(element, kAXSelectedTextAttribute)
        if text?.isEmpty ?? true {
            // Web pages: the selection is a text-marker range on the web area, not plain selected text.
            if let range: CFTypeRef = copy(element, "AXSelectedTextMarkerRange") {
                var value: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(element, "AXStringForTextMarkerRange" as CFString, range, &value) == .success {
                    text = value as? String
                }
            }
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private static func copy<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(value) == AXUIElementGetTypeID() ? (value as! T) : nil }
        return value as? T
    }
}

/// Calls `onSelection` after the user selects text in another app: a mouse drag, or a double or triple click.
@MainActor
final class SelectionWatcher {
    var onSelection: ((String) -> Void)?
    /// Any click or key press elsewhere: the badge goes away.
    var onActivity: (() -> Void)?
    /// A click in another app (not a key press): closes a panel that opened by itself.
    var onMouseDown: (() -> Void)?
    private var monitors: [Any] = []
    private var downAt: NSPoint = .zero
    /// UsageClock time of the mouse-up that made the last selection (for the time-to-badge measure).
    private(set) var selectedAt: UInt64 = 0
    /// How the last selection was read: "ax" (Accessibility) or "copy" (⌘C fallback). For the usage log.
    private(set) var lastVia = "ax"
    static let maxLength = 5_000

    /// Apps whose text views do not give their selection to Accessibility. There, and only there, a selection
    /// is read the way ⌃⇧T T reads it: ⌘C, then the previous clipboard is put back and nothing reaches the
    /// clip history (SelectionGrabber). Elsewhere a selection never touches the clipboard.
    static let copyFallbackApps: Set<String> = ["ru.keepcoder.Telegram"]
    /// Reads the selection by ⌘C for `copyFallbackApps`; nil when nothing was selected.
    var readByCopy: (() async -> String?)?

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] e in
            self?.downAt = NSEvent.mouseLocation
            self?.onActivity?()
            self?.onMouseDown?()
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] e in
            self?.mouseUp(clicks: e.clickCount)
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] _ in
            self?.onActivity?()
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func mouseUp(clicks: Int) {
        let up = NSEvent.mouseLocation
        let dragged = hypot(up.x - downAt.x, up.y - downAt.y) > 4
        guard dragged || clicks >= 2 else { return }
        selectedAt = UsageClock.now()
        // The app updates its selection on mouse-up; ask a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return }
            let bundle = front.bundleIdentifier ?? ""
            SelectedText.read { [weak self] text in
                guard let self else { return }
                if let text {
                    guard text.count <= Self.maxLength else { return }
                    self.lastVia = "ax"
                    self.onSelection?(text)
                    return
                }
                guard Self.copyFallbackApps.contains(bundle), let readByCopy = self.readByCopy else { return }
                Task { @MainActor [weak self] in
                    guard let text = await readByCopy(), text.count <= Self.maxLength,
                          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle else { return }
                    self?.lastVia = "copy"
                    self?.onSelection?(text)
                }
            }
        }
    }
}

/// One clickable part of the pill: an icon and a word. Without `act` it only says something.
struct BadgePart {
    enum Look { case plain, accent, done, quiet }
    var icon: NSImage?
    var title: String
    var look: Look = .plain
    var chevron = false
    /// What VoiceOver reads, also the tooltip.
    var about: String
    /// How the badge ended when this part was pressed.
    var outcome: String
    /// Pressed, the badge stays: reading aloud, copying the result.
    var stays = false
    /// On a card: which line of buttons, from the top.
    var line = 0
    var act: (() -> Void)?

    static func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }
}

/// What a card says above its buttons: the thing copied, and under it what came of it, without a press.
struct BadgeNote {
    enum Result: Equatable { case none, loading(String), text(String), rows([Decoded.Row]) }
    var symbol: String
    /// Secrets are hidden in it already.
    var head: String
    var result: Result = .none

    /// Long enough to read it.
    var stay: TimeInterval {
        switch result {
        case .none: SelectionBadge.copyLifetime
        case .loading: 15   // the result starts it again
        case .text(let t): min(25, max(8, 5 + Double(t.count) / 12))
        case .rows(let r): min(15, 8 + Double(r.count))
        }
    }
}

/// The app's one small pill next to the pointer. After a selection it shows the Dev Buddy logo and what the text decodes to; after
/// a plain ⌘C, one thing worth doing (Clip/CopyOffer.swift). Neutral card colours, like a system popover, so it does not shout
/// over the user's text. It never takes the keyboard: the next key still goes to their app. A click anywhere else lets the pill go, not a card.
/// It waits while the pointer is on it, then fades.
@MainActor
final class SelectionBadge {
    private final class BadgePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// The rounded card the parts sit in. It clips their hover fill to its corners, and knows when the pointer is on it.
    private final class CardView: NSView {
        var menuFor: (() -> NSMenu?)?
        override func menu(for event: NSEvent) -> NSMenu? { menuFor?() }
        var onHover: ((Bool) -> Void)?
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.cornerRadius = min(bounds.height / 2, 14)
            layer?.masksToBounds = true
            layer?.backgroundColor = TranslatePanel.Palette.card.cgColor
            layer?.borderColor = TranslatePanel.Palette.cardLine.cgColor
            layer?.borderWidth = 1
        }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }

    private final class PartView: NSView {
        let part: BadgePart
        var onClick: (() -> Void)?
        var menuFor: (() -> NSMenu?)?
        private var hover = false { didSet { needsDisplay = true } }

        /// `big`: on a card, which is read; the pill after a selection stays small.
        init(_ part: BadgePart, big: Bool) {
            self.part = part
            super.init(frame: .zero)
            wantsLayer = true
            translatesAutoresizingMaskIntoConstraints = false
            let ink = part.look == .accent ? TranslatePanel.Palette.teal : part.look == .done ? TranslatePanel.Palette.ok : part.look == .quiet ? TranslatePanel.Palette.quiet : TranslatePanel.Palette.ink
            var views: [NSView] = []
            if let image = part.icon {
                let v = NSImageView(image: image)
                if image.isTemplate {
                    v.contentTintColor = part.look == .plain ? TranslatePanel.Palette.teal : ink
                    v.symbolConfiguration = .init(pointSize: big ? 14 : 12, weight: .semibold)
                } else {   // the app's logo
                    v.imageScaling = .scaleProportionallyUpOrDown
                    v.widthAnchor.constraint(equalToConstant: 18).isActive = true
                    v.heightAnchor.constraint(equalToConstant: 18).isActive = true
                }
                views.append(v)
            }
            let title = NSTextField(labelWithString: part.title)
            title.textColor = ink
            title.font = .systemFont(ofSize: big ? 14 : 12.5, weight: .semibold)
            if !part.title.isEmpty { views.append(title) }
            if part.chevron, let image = BadgePart.symbol("chevron.right") {
                let v = NSImageView(image: image)
                v.contentTintColor = TranslatePanel.Palette.quiet
                v.symbolConfiguration = .init(pointSize: 10, weight: .bold)
                views.append(v)
            }
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal; stack.spacing = 6; stack.alignment = .centerY
            stack.edgeInsets = NSEdgeInsets(top: 0, left: part.icon?.isTemplate == false ? 6 : big ? 14 : 10, bottom: 0, right: part.chevron ? 10 : big ? 14 : 12)
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            toolTip = part.about
            setAccessibilityElement(true)
            setAccessibilityRole(part.act == nil ? .staticText : .button)
            setAccessibilityLabel(part.about)
        }
        required init?(coder: NSCoder) { fatalError() }

        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.backgroundColor = (hover && part.act != nil ? TranslatePanel.Palette.hover : NSColor.clear).cgColor
        }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { hover = true }
        override func mouseExited(with event: NSEvent) { hover = false }
        /// The app is never in front when the badge shows: without this the first click would only be swallowed.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() } }
        override func menu(for event: NSEvent) -> NSMenu? { menuFor?() }
        override func resetCursorRects() { if part.act != nil { addCursorRect(bounds, cursor: .pointingHand) } }
        override func accessibilityPerformPress() -> Bool { onClick?(); return part.act != nil }
    }

    private let panel = BadgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let card = CardView()
    private let column = NSStackView()
    private var hovering = false, pointer = NSPoint.zero, menu: (() -> NSMenu?)?
    /// It is a card about a copy, not the pill after a selection.
    private(set) var note: BadgeNote?
    private var hideTimer: Timer?, until: TimeInterval = 0
    private var clicks: Any?
    private var onEnd: ((String, Int) -> Void)?
    private var shownAt: UInt64?
    private var leaving = false, pressed = false   // pressed: a part that lets it stay was used
    /// The text it is about, while it is up: the same selection again does not start it over.
    private(set) var shownText: String?

    static let height: CGFloat = 28, cardHeight: CGFloat = 38
    /// After a selection.
    static let lifetime: TimeInterval = 6
    /// After a copy; and once the pointer has left it.
    static let copyLifetime: TimeInterval = 5, afterHover: TimeInterval = 2.5
    /// A card with something to press.
    static let pressLifetime: TimeInterval = 9
    /// VoiceOver needs the time to get there.
    static let voiceOverLifetime: TimeInterval = 30

    var isShowing: Bool { panel.isVisible }
    func isIts(_ window: NSWindow) -> Bool { window === panel }

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        card.wantsLayer = true
        card.onHover = { [weak self] on in self?.hover(on) }
        column.orientation = .vertical; column.spacing = 0; column.alignment = .leading
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        card.menuFor = { [weak self] in self?.openMenu() }
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor), column.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            column.topAnchor.constraint(equalTo: card.topAnchor), column.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        panel.contentView = card
    }

    // MARK: After a selection

    /// Shows `label` (what was recognised) next to the pointer; `onOpen` runs when it is clicked.
    /// With `onTranslate`, a Translate part sits beside it. `selectedAt` (UsageClock) is when the
    /// selection was made, for the time-to-badge measure.
    /// Usage log: `badge.shown` when it appears, `badge.outcome` when it goes (decode, translate, timeout,
    /// dismissed, replaced) with how long it was up. Never the text.
    func show(text: String, label: String, selectedAt: UInt64? = nil, onTranslate: (() -> Void)? = nil, onOpen: @escaping () -> Void) {
        var parts = [BadgePart(icon: NSApp.applicationIconImage, title: label, chevron: true, about: L("Decode: \(label)", "Giải mã: \(label)"), outcome: "decode", act: onOpen)]
        if let onTranslate {
            parts.append(BadgePart(icon: BadgePart.symbol("translate"), title: L("Translate", "Dịch"), look: .accent, about: L("Translate this text", "Dịch đoạn này"),
                                   outcome: "translate", act: onTranslate))
        }
        show(parts, about: text, stay: Self.lifetime) { outcome, ms in
            UsageLog.shared.log("badge.outcome", ["outcome": outcome, "kind": label, "ms": ms])
        }
        var props: [String: Any] = ["kind": label, "translate": onTranslate != nil]
        if let selectedAt { props["ms"] = UsageClock.ms(since: selectedAt) }
        UsageLog.shared.log("badge.shown", props)
    }

    // MARK: Any badge

    /// `menu`: on a right click. `keepPlace`: where the last one stood, when this one answers a click on it.
    /// `onEnd`: once, with the pressed part's outcome or timeout, dismissed or replaced, and how long it was up.
    func show(_ parts: [BadgePart], note: BadgeNote? = nil, about text: String?, stay: TimeInterval, keepPlace: Bool = false, menu: (() -> NSMenu?)? = nil, onEnd: @escaping (String, Int) -> Void) {
        let place = panel.frame
        finish("replaced")
        shownText = text
        self.onEnd = onEnd
        self.menu = menu
        if !keepPlace { pointer = NSEvent.mouseLocation; hovering = false }
        lay(parts, note)
        put(keepPlace ? place : nil)
        panel.alphaValue = keepPlace || Self.still ? 1 : 0
        panel.orderFrontRegardless()
        if panel.alphaValue < 1 { fade(to: 1, 0.12) }
        shownAt = UsageClock.now()
        // A card stays its time: people copy and click on at once, and it would be gone before it was read.
        if note == nil { clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.finish("dismissed") } }   // clicks need no permission
        wait(NSWorkspace.shared.isVoiceOverEnabled ? Self.voiceOverLifetime : stay)
        if hovering { hideTimer?.invalidate() }
    }

    /// The result came: the card grows where it is and its time starts again.
    func update(_ parts: [BadgePart], note: BadgeNote) {
        guard shownAt != nil else { return }
        let place = panel.frame
        lay(parts, note)
        put(hovering ? place : nil)
        hovering = hovering && panel.frame.contains(NSEvent.mouseLocation)   // smaller now, it may have left the pointer
        if leaving { leaving = false; fade(to: 1, 0.1) }
        wait(NSWorkspace.shared.isVoiceOverEnabled ? Self.voiceOverLifetime : note.stay)
        if hovering { hideTimer?.invalidate() }
    }

    /// `kept`: the place it had. Its top edge stays there, so that what is being read does not move.
    private func put(_ kept: NSRect?) {
        let size = NSSize(width: ceil(card.fittingSize.width), height: ceil(card.fittingSize.height))
        let at = kept.map { NSPoint(x: $0.minX, y: $0.maxY) } ?? pointer
        let area = (NSScreen.screens.first { NSMouseInRect(at, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = BadgePlace.origin(size, pointer: pointer, in: area)
        if let kept { origin = NSPoint(x: min(kept.minX, area.maxX - size.width - 4), y: max(kept.maxY - size.height, area.minY + 4)) }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        card.needsDisplay = true
        panel.invalidateShadow()
    }

    private func openMenu() -> NSMenu? {
        guard let m = menu?() else { return nil }
        hideTimer?.invalidate()
        DispatchQueue.main.async { [weak self] in self?.wait(Self.afterHover, atLeast: true) }   // runs once the menu is closed
        return m
    }

    static let width: CGFloat = 440

    private static func words(_ s: String, _ font: NSFont, _ color: NSColor, lines: Int, width: CGFloat) -> NSTextField {
        let v = NSTextField(wrappingLabelWithString: s)
        v.font = font; v.textColor = color; v.isSelectable = false
        v.maximumNumberOfLines = lines; v.cell?.truncatesLastVisibleLine = true
        v.preferredMaxLayoutWidth = min(width, ceil((s as NSString).size(withAttributes: [.font: font]).width) + 4)
        v.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        return v
    }

    /// The copied thing with its icon and the way to close it; under it the result.
    private func lay(_ note: BadgeNote) {
        let icon = NSImageView(image: BadgePart.symbol(note.symbol) ?? NSImage())
        icon.contentTintColor = TranslatePanel.Palette.quiet
        icon.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let plain = note.result == .none
        let head = Self.words(note.head, .systemFont(ofSize: plain ? 16 : 14), plain ? TranslatePanel.Palette.ink : TranslatePanel.Palette.quiet, lines: 3, width: Self.width - 86)
        head.setAccessibilityLabel(L("Copied: \(note.head)", "Vừa chép: \(note.head)"))
        let close = PartView(BadgePart(icon: BadgePart.symbol("xmark"), title: "", look: .quiet, about: L("Close", "Đóng"), outcome: "closed", act: {}), big: true)
        close.onClick = { [weak self] in self?.finish("closed") }
        close.widthAnchor.constraint(equalToConstant: 42).isActive = true
        close.heightAnchor.constraint(equalToConstant: Self.cardHeight).isActive = true
        let top = NSStackView(views: [icon, head, NSView(), close])
        top.orientation = .horizontal; top.spacing = 9; top.alignment = .centerY
        top.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 0)
        column.addArrangedSubview(top)
        top.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        var under: [NSView] = []
        switch note.result {
        case .none: break
        case .loading(let s): under = [Self.words(s, .systemFont(ofSize: 15), TranslatePanel.Palette.quiet, lines: 1, width: Self.width - 32)]
        case .text(let s): under = [Self.words(s, .systemFont(ofSize: 18, weight: .medium), TranslatePanel.Palette.ink, lines: 12, width: Self.width - 32)]
        case .rows(let rows):
            // "Your time, Asia/Ho_Chi_Minh": the panel has the whole label.
            let small = NSFont.systemFont(ofSize: 13), rows = rows.prefix(4).map { Decoded.Row(label: String($0.label.prefix { $0 != "," }), value: $0.value) }
            let side = min(130, rows.map { ceil(($0.label as NSString).size(withAttributes: [.font: small]).width) + 5 }.max() ?? 0)
            under = rows.map { r in
                let label = Self.words(r.label, small, TranslatePanel.Palette.quiet, lines: 1, width: side)
                label.widthAnchor.constraint(equalToConstant: side).isActive = true
                let line = NSStackView(views: [label, Self.words(r.value, .monospacedSystemFont(ofSize: 14, weight: .medium), TranslatePanel.Palette.ink, lines: rows.count == 1 ? 6 : 2, width: Self.width - 42 - side)])
                line.orientation = .horizontal; line.spacing = 8; line.alignment = .firstBaseline
                return line
            }
        }
        guard !under.isEmpty else { return }
        let box = NSStackView(views: under)
        box.orientation = .vertical; box.alignment = .leading; box.spacing = 6
        box.edgeInsets = NSEdgeInsets(top: 2, left: 16, bottom: 14, right: 16)
        column.addArrangedSubview(box)
        under.forEach { $0.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -16).isActive = true }
    }

    private static func line() -> NSBox {
        let b = NSBox()
        b.boxType = .custom; b.borderWidth = 0; b.fillColor = TranslatePanel.Palette.cardLine
        b.translatesAutoresizingMaskIntoConstraints = false
        return b
    }

    private func lay(_ parts: [BadgePart], _ note: BadgeNote?) {
        self.note = note
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let note { lay(note) }
        for line in Set(parts.map(\.line)).sorted() {
            if note != nil {
                let edge = Self.line()
                column.addArrangedSubview(edge)
                edge.heightAnchor.constraint(equalToConstant: 1).isActive = true
                edge.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
            }
            column.addArrangedSubview(buttons(parts.filter { $0.line == line }))
        }
        card.layoutSubtreeIfNeeded()
    }

    private func buttons(_ parts: [BadgePart]) -> NSStackView {
        let row = NSStackView()
        row.orientation = .horizontal; row.spacing = 0; row.alignment = .centerY
        row.heightAnchor.constraint(equalToConstant: note == nil ? Self.height : Self.cardHeight).isActive = true
        for (i, part) in parts.enumerated() {
            if i > 0 {
                let line = Self.line()
                row.addArrangedSubview(line)
                line.widthAnchor.constraint(equalToConstant: 1).isActive = true
                line.heightAnchor.constraint(equalToConstant: 18).isActive = true
            }
            let v = PartView(part, big: note != nil)
            v.onClick = { [weak self] in
                guard let act = part.act else { return }
                if part.stays { self?.pressed = true; act() } else { self?.finish(part.outcome, then: act) }
            }
            v.menuFor = { [weak self] in self?.openMenu() }
            row.addArrangedSubview(v)
            v.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true
        }
        if note != nil {   // side by side, however wide the card is
            let rest = NSView()
            rest.setContentHuggingPriority(.init(1), for: .horizontal)
            row.addArrangedSubview(rest)
        }
        return row
    }

    private static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func fade(to alpha: CGFloat, _ seconds: TimeInterval, then: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = seconds
            c.timingFunction = CAMediaTimingFunction(name: alpha > 0 ? .easeOut : .easeIn)
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { then?() } })
    }

    /// `atLeast`: the time it was given still counts. A pointer that only crosses the badge must not shorten it.
    private func wait(_ seconds: TimeInterval, atLeast: Bool = false) {
        hideTimer?.invalidate()
        guard shownAt != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime, seconds = atLeast ? max(seconds, until - now) : seconds
        until = now + seconds
        hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.leave() }
        }
    }

    private func leave() {
        guard !Self.still else { return finish("timeout") }
        leaving = true
        fade(to: 0, 0.25) { [weak self] in if let self, self.leaving { self.finish("timeout") } }
    }

    private func hover(_ on: Bool) {
        hovering = on
        guard shownAt != nil else { return }
        if on {
            hideTimer?.invalidate()
            if leaving { leaving = false; fade(to: 1, 0.1) }
        } else if !leaving { wait(Self.afterHover, atLeast: true) }
    }

    /// Hidden by a click or a key press elsewhere.
    func hide() { finish("dismissed") }
    /// A click or a key somewhere else.
    func activity() { if note == nil { hide() } }

    private func finish(_ outcome: String, then act: (() -> Void)? = nil) {
        guard let shownAt else { return }
        let ended = onEnd, outcome = pressed && outcome != "replaced" ? "used" : outcome
        pressed = false; note = nil; hovering = false
        self.shownAt = nil
        onEnd = nil; shownText = nil; leaving = false
        hideTimer?.invalidate(); hideTimer = nil
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        panel.orderOut(nil)
        ended?(outcome, UsageClock.ms(since: shownAt))
        act?()
    }

    /// The badge as it is drawn, without showing it (Tests/Copy/run.sh draws it into a file).
    func picture(_ parts: [BadgePart], note: BadgeNote? = nil) -> NSView {
        lay(parts, note)
        card.setFrameSize(NSSize(width: ceil(card.fittingSize.width), height: ceil(card.fittingSize.height)))
        card.layoutSubtreeIfNeeded()
        return card
    }
}
