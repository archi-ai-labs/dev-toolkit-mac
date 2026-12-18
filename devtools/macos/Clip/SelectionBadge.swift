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

/// Small pill next to the pointer: the Dev Buddy logo and what the selection decodes to, and a Translate
/// segment when the decoded value (or the selection) reads as prose in another language. Neutral card colours,
/// like a system popover, so it does not shout over the user's text. It never takes the keyboard:
/// the user's next key still goes to their app. A click opens the full decode panel, or translates.
///
/// Usage log: `badge.shown` when it appears, `badge.outcome` when it goes (decode, translate, timeout,
/// dismissed, replaced) with how long it was up. Never the text.
@MainActor
final class SelectionBadge {
    private final class BadgePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// The rounded card both segments sit in. It clips their hover fill to its corners.
    private final class CardView: NSView {
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.cornerRadius = bounds.height / 2
            layer?.masksToBounds = true
            layer?.backgroundColor = TranslatePanel.Palette.card.cgColor
            layer?.borderColor = TranslatePanel.Palette.cardLine.cgColor
            layer?.borderWidth = 1
        }
    }

    /// One clickable part of the pill.
    private final class SegmentView: NSView {
        var onClick: (() -> Void)?
        private var hover = false { didSet { needsDisplay = true } }
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.backgroundColor = (hover ? TranslatePanel.Palette.hover : NSColor.clear).cgColor
        }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event: NSEvent) { hover = true }
        override func mouseExited(with event: NSEvent) { hover = false }
        override func mouseUp(with event: NSEvent) { onClick?() }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func accessibilityPerformPress() -> Bool { onClick?(); return true }
        func reset() { hover = false }
    }

    private let panel = BadgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let card = CardView()
    private let decodeSegment = SegmentView()
    private let translateSegment = SegmentView()
    private let divider = NSBox()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private var hideTimer: Timer?
    private var action: (() -> Void)?
    private var translateAction: (() -> Void)?
    private(set) var shownText: String?
    /// For the usage log: when it appeared (monotonic) and what it showed.
    private var shownAt: UInt64?
    private var shownKind = ""
    static let lifetime: TimeInterval = 6

    var isShowing: Bool { panel.isVisible }

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        card.wantsLayer = true
        decodeSegment.wantsLayer = true
        translateSegment.wantsLayer = true
        decodeSegment.onClick = { [weak self] in self?.finish("decode") }
        translateSegment.onClick = { [weak self] in self?.finish("translate") }

        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 18).isActive = true
        title.textColor = TranslatePanel.Palette.ink
        title.font = .systemFont(ofSize: 12.5, weight: .semibold)
        let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)!)
        chevron.contentTintColor = TranslatePanel.Palette.quiet
        chevron.symbolConfiguration = .init(pointSize: 10, weight: .bold)
        fill(decodeSegment, with: [icon, title, chevron], insets: NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 10))

        let globe = NSImageView(image: NSImage(systemSymbolName: "translate", accessibilityDescription: nil)!)
        globe.contentTintColor = TranslatePanel.Palette.teal
        globe.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        let translateTitle = NSTextField(labelWithString: L("Translate", "Dịch"))
        translateTitle.textColor = TranslatePanel.Palette.teal
        translateTitle.font = .systemFont(ofSize: 12.5, weight: .semibold)
        fill(translateSegment, with: [globe, translateTitle], insets: NSEdgeInsets(top: 0, left: 9, bottom: 0, right: 11))

        divider.boxType = .custom
        divider.borderWidth = 0
        divider.fillColor = TranslatePanel.Palette.cardLine
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true

        let row = NSStackView(views: [decodeSegment, divider, translateSegment])
        row.orientation = .horizontal; row.spacing = 0; row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor), row.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            row.topAnchor.constraint(equalTo: card.topAnchor), row.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            row.heightAnchor.constraint(equalToConstant: 28),
            decodeSegment.heightAnchor.constraint(equalTo: row.heightAnchor),
            translateSegment.heightAnchor.constraint(equalTo: row.heightAnchor),
            divider.heightAnchor.constraint(equalToConstant: 16),
        ])
        for segment in [decodeSegment, translateSegment] {
            segment.setAccessibilityElement(true)
            segment.setAccessibilityRole(.button)
        }
        translateSegment.setAccessibilityLabel(L("Translate", "Dịch"))
        translateSegment.toolTip = L("Translate this text", "Dịch đoạn này")
        panel.contentView = card
    }

    private func fill(_ segment: SegmentView, with views: [NSView], insets: NSEdgeInsets) {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal; stack.spacing = 6; stack.alignment = .centerY
        stack.edgeInsets = insets
        stack.translatesAutoresizingMaskIntoConstraints = false
        segment.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: segment.leadingAnchor), stack.trailingAnchor.constraint(equalTo: segment.trailingAnchor),
            stack.topAnchor.constraint(equalTo: segment.topAnchor), stack.bottomAnchor.constraint(equalTo: segment.bottomAnchor),
        ])
    }

    /// Shows `label` (what was recognised) next to the pointer; `onOpen` runs when it is clicked.
    /// With `onTranslate`, a Translate segment sits beside it. `selectedAt` (UsageClock) is when the
    /// selection was made, for the time-to-badge measure.
    func show(text: String, label: String, selectedAt: UInt64? = nil, onTranslate: (() -> Void)? = nil, onOpen: @escaping () -> Void) {
        if shownAt != nil { finish("replaced") }
        shownText = text
        action = onOpen
        translateAction = onTranslate
        shownKind = label
        title.stringValue = label
        let offerTranslate = onTranslate != nil
        translateSegment.isHidden = !offerTranslate
        divider.isHidden = !offerTranslate
        decodeSegment.reset(); translateSegment.reset()
        decodeSegment.toolTip = L("Click to decode (or press ⌃⇧T T)", "Bấm để giải mã (hoặc ⌃⇧T T)")
        decodeSegment.setAccessibilityLabel(L("Decode: \(label)", "Giải mã: \(label)"))
        card.layoutSubtreeIfNeeded()
        let size = NSSize(width: ceil(card.fittingSize.width), height: 28)
        let mouse = NSEvent.mouseLocation
        let visible = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: mouse.x + 10, y: mouse.y + 12)   // above and right of the pointer, off the selected text
        origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - size.width - 4)
        origin.y = min(max(origin.y, visible.minY + 4), visible.maxY - size.height - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        card.needsDisplay = true
        panel.orderFrontRegardless()
        shownAt = UsageClock.now()
        var props: [String: Any] = ["kind": label, "translate": offerTranslate]
        if let selectedAt { props["ms"] = UsageClock.ms(since: selectedAt) }
        UsageLog.shared.log("badge.shown", props)
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: Self.lifetime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish("timeout") }
        }
    }

    /// Hidden by a click or a key press elsewhere.
    func hide() { finish("dismissed") }

    private func finish(_ outcome: String) {
        let act = outcome == "decode" ? action : outcome == "translate" ? translateAction : nil
        if let shownAt {
            UsageLog.shared.log("badge.outcome", ["outcome": outcome, "kind": shownKind, "ms": UsageClock.ms(since: shownAt)])
        }
        shownAt = nil
        hideTimer?.invalidate(); hideTimer = nil
        shownText = nil
        action = nil; translateAction = nil
        panel.orderOut(nil)
        act?()
    }
}
