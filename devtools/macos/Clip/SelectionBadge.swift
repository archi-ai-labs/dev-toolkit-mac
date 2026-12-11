import AppKit
import ApplicationServices

/// The text selected in the focused element, read through Accessibility. Never sends ⌘C and never touches the
/// clipboard, so it can run after every selection. Apps that do not expose their selection (often Chrome and
/// Electron apps) return nil: ⌃⇧T T still works there.
enum SelectedText {
    static func read() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)   // a busy app must not freeze the menu bar app
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let ref = focused, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        let element = ref as! AXUIElement
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        if (subrole as? String) == (kAXSecureTextFieldSubrole as String) { return nil }   // password fields
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

/// Calls `onSelection` after the user selects text in another app: a mouse drag, or a double or triple click.
@MainActor
final class SelectionWatcher {
    var onSelection: ((String) -> Void)?
    /// Any click or key press elsewhere: the badge goes away.
    var onActivity: (() -> Void)?
    private var monitors: [Any] = []
    private var downAt: NSPoint = .zero
    static let maxLength = 5_000

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] e in
            self?.downAt = NSEvent.mouseLocation
            self?.onActivity?()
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
            guard let self, NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid(),
                  let text = SelectedText.read(), text.count <= Self.maxLength else { return }
            self.onSelection?(text)
        }
    }
}

/// Small pill next to the pointer that names what the selection decodes to. It never takes the keyboard:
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
            layer?.backgroundColor = (hover ? TranslatePanel.Palette.indigoBand.0 : TranslatePanel.Palette.indigoFill).cgColor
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
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        title.textColor = .white
        title.font = .systemFont(ofSize: 12.5, weight: .semibold)
        let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)!)
        chevron.contentTintColor = .white
        chevron.symbolConfiguration = .init(pointSize: 10, weight: .bold)
        let row = NSStackView(views: [icon, title, chevron])
        row.orientation = .horizontal; row.spacing = 6; row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 0, left: 11, bottom: 0, right: 10)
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
    func show(text: String, label: String, symbol: String, onOpen: @escaping () -> Void) {
        shownText = text
        action = onOpen
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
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
