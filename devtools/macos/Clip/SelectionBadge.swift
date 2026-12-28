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
    enum Look { case plain, accent, done }
    var icon: NSImage?
    var title: String
    var look: Look = .plain
    var chevron = false
    /// What VoiceOver reads, also the tooltip.
    var about: String
    /// How the badge ended when this part was pressed.
    var outcome: String
    var act: (() -> Void)?

    static func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }
}

/// The app's one small pill next to the pointer. After a selection it shows the Dev Buddy logo and what the text decodes to; after
/// a plain ⌘C, one thing worth doing (Clip/CopyOffer.swift). Neutral card colours, like a system popover, so it does not shout
/// over the user's text. It never takes the keyboard: the next key still goes to their app, and a click anywhere else lets it go.
/// It waits while the pointer is on it, then fades.
@MainActor
final class SelectionBadge {
    private final class BadgePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// The rounded card the parts sit in. It clips their hover fill to its corners, and knows when the pointer is on it.
    private final class CardView: NSView {
        var onHover: ((Bool) -> Void)?
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.cornerRadius = bounds.height / 2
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

        init(_ part: BadgePart) {
            self.part = part
            super.init(frame: .zero)
            wantsLayer = true
            translatesAutoresizingMaskIntoConstraints = false
            let ink = part.look == .accent ? TranslatePanel.Palette.teal : part.look == .done ? TranslatePanel.Palette.ok : TranslatePanel.Palette.ink
            var views: [NSView] = []
            if let image = part.icon {
                let v = NSImageView(image: image)
                if image.isTemplate {
                    v.contentTintColor = part.look == .plain ? TranslatePanel.Palette.teal : ink
                    v.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
                } else {   // the app's logo
                    v.imageScaling = .scaleProportionallyUpOrDown
                    v.widthAnchor.constraint(equalToConstant: 18).isActive = true
                    v.heightAnchor.constraint(equalToConstant: 18).isActive = true
                }
                views.append(v)
            }
            let title = NSTextField(labelWithString: part.title)
            title.textColor = ink
            title.font = .systemFont(ofSize: 12.5, weight: .semibold)
            views.append(title)
            if part.chevron, let image = BadgePart.symbol("chevron.right") {
                let v = NSImageView(image: image)
                v.contentTintColor = TranslatePanel.Palette.quiet
                v.symbolConfiguration = .init(pointSize: 10, weight: .bold)
                views.append(v)
            }
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal; stack.spacing = 6; stack.alignment = .centerY
            stack.edgeInsets = NSEdgeInsets(top: 0, left: part.icon?.isTemplate == false ? 6 : 10, bottom: 0, right: part.chevron ? 10 : 12)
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
    private let row = NSStackView()
    private var hideTimer: Timer?
    private var clicks: Any?
    private var onEnd: ((String, Int) -> Void)?
    private var shownAt: UInt64?
    private var leaving = false
    /// The text it is about, while it is up: the same selection again does not start it over.
    private(set) var shownText: String?

    static let height: CGFloat = 28
    /// After a selection.
    static let lifetime: TimeInterval = 6
    /// After a copy; and once the pointer has left it.
    static let copyLifetime: TimeInterval = 2, afterHover: TimeInterval = 1
    /// VoiceOver needs the time to get there.
    static let voiceOverLifetime: TimeInterval = 15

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
        row.orientation = .horizontal; row.spacing = 0; row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor), row.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            row.topAnchor.constraint(equalTo: card.topAnchor), row.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            row.heightAnchor.constraint(equalToConstant: Self.height),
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
    func show(_ parts: [BadgePart], about text: String?, stay: TimeInterval, keepPlace: Bool = false, menu: (() -> NSMenu?)? = nil, onEnd: @escaping (String, Int) -> Void) {
        let place = panel.frame.origin
        finish("replaced")
        shownText = text
        self.onEnd = onEnd
        lay(parts, menu: menu)
        let size = NSSize(width: ceil(card.fittingSize.width), height: Self.height)
        let mouse = NSEvent.mouseLocation
        let visible = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = BadgePlace.origin(size, pointer: mouse, in: visible)
        if keepPlace { origin = NSPoint(x: min(place.x, visible.maxX - size.width - 4), y: place.y) }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        card.needsDisplay = true
        panel.alphaValue = keepPlace || Self.still ? 1 : 0
        panel.orderFrontRegardless()
        if panel.alphaValue < 1 { fade(to: 1, 0.12) }
        shownAt = UsageClock.now()
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.finish("dismissed") }   // clicks need no permission
        wait(NSWorkspace.shared.isVoiceOverEnabled ? Self.voiceOverLifetime : stay)
    }

    private func lay(_ parts: [BadgePart], menu: (() -> NSMenu?)?) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, part) in parts.enumerated() {
            if i > 0 {
                let line = NSBox()
                line.boxType = .custom; line.borderWidth = 0; line.fillColor = TranslatePanel.Palette.cardLine
                line.translatesAutoresizingMaskIntoConstraints = false
                row.addArrangedSubview(line)
                line.widthAnchor.constraint(equalToConstant: 1).isActive = true
                line.heightAnchor.constraint(equalToConstant: 16).isActive = true
            }
            let v = PartView(part)
            v.onClick = { [weak self] in if part.act != nil { self?.finish(part.outcome, then: part.act) } }
            v.menuFor = { [weak self] in
                guard let m = menu?() else { return nil }
                self?.hideTimer?.invalidate()
                DispatchQueue.main.async { self?.wait(Self.afterHover) }   // runs once the menu is closed
                return m
            }
            row.addArrangedSubview(v)
            v.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true
        }
        card.layoutSubtreeIfNeeded()
    }

    private static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func fade(to alpha: CGFloat, _ seconds: TimeInterval, then: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = seconds
            c.timingFunction = CAMediaTimingFunction(name: alpha > 0 ? .easeOut : .easeIn)
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { then?() } })
    }

    private func wait(_ seconds: TimeInterval) {
        hideTimer?.invalidate()
        guard shownAt != nil else { return }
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
        guard shownAt != nil else { return }
        if on {
            hideTimer?.invalidate()
            if leaving { leaving = false; fade(to: 1, 0.1) }
        } else if !leaving { wait(Self.afterHover) }
    }

    /// Hidden by a click or a key press elsewhere.
    func hide() { finish("dismissed") }

    private func finish(_ outcome: String, then act: (() -> Void)? = nil) {
        guard let shownAt else { return }
        let ended = onEnd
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
    func picture(_ parts: [BadgePart]) -> NSView {
        lay(parts, menu: nil)
        card.setFrameSize(NSSize(width: ceil(card.fittingSize.width), height: Self.height))
        card.layoutSubtreeIfNeeded()
        return card
    }
}
