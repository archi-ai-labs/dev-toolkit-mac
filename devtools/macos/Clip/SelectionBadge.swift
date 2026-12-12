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
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else { return retry(nil) }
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
    static let maxLength = 5_000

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
        // The app updates its selection on mouse-up; ask a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid() else { return }
            SelectedText.read { [weak self] text in
                guard let self, let text, text.count <= Self.maxLength else { return }
                self.onSelection?(text)
            }
        }
    }
}

/// Small pill next to the pointer: the Dev Tools logo and what the selection decodes to. Neutral card colours,
/// like a system popover, so it does not shout over the user's text. It never takes the keyboard:
/// the user's next key still goes to their app. A click opens the full decode panel.
@MainActor
final class SelectionBadge {
    private final class BadgePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private final class PillView: NSView {
        var onClick: (() -> Void)?
        private var hover = false { didSet { needsDisplay = true } }
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            layer?.cornerRadius = bounds.height / 2
            layer?.backgroundColor = (hover ? TranslatePanel.Palette.hover : TranslatePanel.Palette.card).cgColor
            layer?.borderColor = TranslatePanel.Palette.cardLine.cgColor
            layer?.borderWidth = 1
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
    }

    private let panel = BadgePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let pill = PillView()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private var hideTimer: Timer?
    private var action: (() -> Void)?
    private(set) var shownText: String?

    var isShowing: Bool { panel.isVisible }

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        pill.wantsLayer = true
        pill.onClick = { [weak self] in
            let act = self?.action
            self?.hide()
            act?()
        }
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
        let row = NSStackView(views: [icon, title, chevron])
        row.orientation = .horizontal; row.spacing = 6; row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 10)
        row.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: pill.leadingAnchor), row.trailingAnchor.constraint(equalTo: pill.trailingAnchor),
            row.topAnchor.constraint(equalTo: pill.topAnchor), row.bottomAnchor.constraint(equalTo: pill.bottomAnchor),
            row.heightAnchor.constraint(equalToConstant: 28),
        ])
        pill.setAccessibilityElement(true)
        pill.setAccessibilityRole(.button)
        panel.contentView = pill
    }

    /// Shows `label` (what was recognised) next to the pointer; `onOpen` runs when it is clicked.
    func show(text: String, label: String, onOpen: @escaping () -> Void) {
        shownText = text
        action = onOpen
        title.stringValue = label
        pill.toolTip = L("Click to decode (or press ⌃⇧T T)", "Bấm để giải mã (hoặc ⌃⇧T T)")
        pill.setAccessibilityLabel(L("Decode: \(label)", "Giải mã: \(label)"))
        pill.layoutSubtreeIfNeeded()
        let size = NSSize(width: ceil(pill.fittingSize.width), height: 28)
        let mouse = NSEvent.mouseLocation
        let visible = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: mouse.x + 10, y: mouse.y + 12)   // above and right of the pointer, off the selected text
        origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - size.width - 4)
        origin.y = min(max(origin.y, visible.minY + 4), visible.maxY - size.height - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        pill.needsDisplay = true
        panel.orderFrontRegardless()
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func hide() {
        hideTimer?.invalidate(); hideTimer = nil
        shownText = nil
        panel.orderOut(nil)
    }
}
