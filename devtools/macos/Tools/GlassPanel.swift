import AppKit

// The panel's window in the Smoked glass theme, and where the panel's parts sit in each theme.

/// Where the content area starts inside the panel, in points: the NOW and Habits views are laid over it.
/// The same numbers are in index.html (`--rail-w` and `grid-template-columns`).
struct PanelLayout: Equatable {
    var left: CGFloat
    /// Corner of the content area's right edge; 0 where the popover's own corner does it.
    var corner: CGFloat = 0
    /// The theme is dark whatever the Mac is set to, so the pages laid over it must be too.
    var dark = false
    /// The solid colour of a page laid over the content area; nil leaves the page its own.
    var ground: String?
    /// The page's own body is clear, so the glass shows; `ground` is then for what floats inside it.
    var clear = false

    /// A script that gives such a page the panel's ground. `variable`: the page's name for its background colour.
    func dress(variable: String) -> String? {
        guard let ground else { return nil }
        let css = ":root{\(variable):\(ground)!important}" + (clear ? "body{background:transparent!important}" : "")
        // A sheet made in script: the habits page's Content-Security-Policy refuses a <style> element.
        return "{const s=new CSSStyleSheet();s.replaceSync('\(css)');document.adoptedStyleSheets=[...document.adoptedStyleSheets,s]}"
    }

    static func of(theme: String?) -> PanelLayout {
        switch theme {
        case "smoke": PanelLayout(left: smokeRail + smokeGap + column, corner: smokeCorner, dark: true, ground: "#2A3138", clear: true)
        case "graphite": PanelLayout(left: 56 + column, dark: true, ground: "#1A1B1D")
        case "dial": PanelLayout(left: 56 + column, dark: true, ground: "#0F1416")
        default: PanelLayout(left: 56 + 160)
        }
    }
    /// The pages of a group, in the three dark themes.
    static let column: CGFloat = 172
    static let smokeRail: CGFloat = 52, smokeRailHeight: CGFloat = 392, smokeGap: CGFloat = 12, smokeCorner: CGFloat = 26

    /// `header`: the page's own header kept in view above the view.
    func frame(in box: NSRect, header: CGFloat = 0) -> NSRect {
        NSRect(x: left, y: 0, width: box.width - left, height: box.height - header)
    }
}

/// A popover without the system's frame and arrow: a clear window holding two pieces of smoked glass, the capsule of icons
/// and the sheet. It keeps NSPopover's interface, so the rest of the app does not know which of the two it has.
final class GlassPopover: NSPopover {
    private var panel: Window?
    private var open = false
    private var watching: [Any] = []
    private var frontWatch: NSObjectProtocol?
    private weak var anchor: NSView?

    private final class Window: NSPanel {
        var onCancel: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onCancel() }
    }

    override var isShown: Bool { open }

    override func show(relativeTo rect: NSRect, of view: NSView, preferredEdge: NSRectEdge) {
        guard let content = contentViewController?.view, let host = view.window else { return }
        anchor = view
        let size = contentSize
        let p = panel ?? make(size)
        panel = p
        if content.superview !== p.contentView, let ground = p.contentView {
            content.frame = ground.bounds
            content.autoresizingMask = [.width, .height]
            ground.addSubview(content)
        }
        let button = host.convertToScreen(view.convert(rect, to: nil))
        p.setFrameOrigin(Self.origin(size, under: button, in: (host.screen ?? NSScreen.main)?.visibleFrame ?? button))
        guard !open else { return p.makeKeyAndOrderFront(nil) }
        open = true
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        p.invalidateShadow()
        fade(p, to: 1, 0.15) {}
        watch(p)
    }

    /// Under the icon, the sheet's middle below it, whole on the screen.
    static func origin(_ size: NSSize, under button: NSRect, in area: NSRect) -> NSPoint {
        let sheetMiddle = PanelLayout.smokeRail + PanelLayout.smokeGap + (size.width - PanelLayout.smokeRail - PanelLayout.smokeGap) / 2
        let x = min(max(button.midX - sheetMiddle, area.minX + 8), max(area.minX + 8, area.maxX - size.width - 8))
        return NSPoint(x: x.rounded(), y: max(area.minY + 8, min(button.minY, area.maxY) - 8 - size.height).rounded())
    }

    override func performClose(_ sender: Any?) { close() }
    override func close() {
        guard open, let p = panel else { return }
        open = false
        unwatch()
        fade(p, to: 0, animates ? 0.1 : 0) { [weak self] in if self?.open != true { p.orderOut(nil) } }
        delegate?.popoverDidClose?(Notification(name: NSPopover.didCloseNotification, object: self))
    }

    deinit {
        watching.forEach(NSEvent.removeMonitor)
        if let frontWatch { NSWorkspace.shared.notificationCenter.removeObserver(frontWatch) }
    }

    /// Closes the way a transient popover does: a click elsewhere, Esc, or another app coming to the front. A click on the
    /// icon is left to the icon, which closes the panel itself; macOS's own prompts are not apps and leave it open.
    private func watch(_ p: Window) {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.onAnchor(NSEvent.mouseLocation) { self.close() } }
        }) { watching.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let w = e.window, w !== self.panel, w !== self.anchor?.window, w.sheetParent !== self.panel,
                      w.parent !== self.panel, NSApp.modalWindow == nil, w.level.rawValue < NSWindow.Level.popUpMenu.rawValue else { return }
                self.close()
            }
            return e
        }) { watching.append(m) }
        frontWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let app, app.activationPolicy == .regular, app != NSRunningApplication.current else { return }
            MainActor.assumeIsolated { self?.close() }
        }
    }
    private func unwatch() {
        watching.forEach(NSEvent.removeMonitor); watching = []
        if let frontWatch { NSWorkspace.shared.notificationCenter.removeObserver(frontWatch) }
        frontWatch = nil
    }
    private func onAnchor(_ at: NSPoint) -> Bool {
        guard let v = anchor, let w = v.window else { return false }
        return w.convertToScreen(v.convert(v.bounds, to: nil)).insetBy(dx: -2, dy: -4).contains(at)
    }

    private func make(_ size: NSSize) -> Window {
        let p = Window(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.level = .statusBar
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.appearance = NSAppearance(named: .darkAqua)
        p.animationBehavior = .none
        p.onCancel = { [weak self] in self?.close() }
        let ground = NSView(frame: NSRect(origin: .zero, size: size))
        let L = PanelLayout.self
        ground.addSubview(SmokedGlass(NSRect(x: 0, y: ((size.height - L.smokeRailHeight) / 2).rounded(), width: L.smokeRail, height: L.smokeRailHeight), radius: L.smokeRail / 2))
        ground.addSubview(SmokedGlass(NSRect(x: L.smokeRail + L.smokeGap, y: 0, width: size.width - L.smokeRail - L.smokeGap, height: size.height), radius: L.smokeCorner))
        p.contentView = ground
        return p
    }

    private func fade(_ w: NSWindow, to alpha: CGFloat, _ seconds: TimeInterval, then: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : seconds
            w.animator().alphaValue = alpha
        }, completionHandler: then)
    }
}

/// The desktop blurred by macOS, under a dark tint strong enough that small words read at 4.5:1 with white behind it.
/// Solid when Reduce Transparency is on.
final class SmokedGlass: NSView {
    static let tint = NSColor(srgbRed: 30 / 255, green: 36 / 255, blue: 42 / 255, alpha: 1)
    static let cover: CGFloat = 0.8

    init(_ frame: NSRect, radius: CGFloat) {
        super.init(frame: frame)
        let blur = NSVisualEffectView(frame: bounds)
        blur.material = .hudWindow; blur.blendingMode = .behindWindow; blur.state = .active
        blur.maskImage = Frosted.mask(radius)
        let glaze = NSView(frame: bounds)
        glaze.wantsLayer = true
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        glaze.layer?.backgroundColor = Self.tint.withAlphaComponent(solid ? 1 : Self.cover).cgColor
        glaze.layer?.cornerRadius = radius
        glaze.layer?.borderWidth = 1
        glaze.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        for v in [blur, glaze] { v.autoresizingMask = [.width, .height]; addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
}
