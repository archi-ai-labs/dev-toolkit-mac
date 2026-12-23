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
    /// The colours a page laid over the content area takes; nil leaves the page its own.
    var colours: Colours?
    /// The page's own body is clear, so the glass shows; `ground` is then for what floats inside it.
    var clear = false
    /// How the Habits page looks in this theme. It wears every theme; NOW wears only the dark ones above.
    var habits = HabitLook.system

    /// The page's colours for light and for dark (one of them where the theme has only one), letters and corners.
    struct HabitLook: Equatable {
        var light: Colours?, dark: Colours?
        var font = "-apple-system,system-ui,sans-serif"
        /// Small things, buttons and cards, panes.
        var radii = [8, 12, 16]

        static let system = HabitLook(
            light: Colours(ground: "#F2F3F5", surface: "#FFFFFF", raised: "#FFFFFF", line: "#DADDE2", ink: "#1A1D21", quiet: "#565F6B",
                           accent: "#0B7A83", onAccent: "#FFFFFF", ok: "#237040", warn: "#96590A", bad: "#C2362B"),
            dark: Colours(ground: "#17191C", surface: "#212429", raised: "#2A2E33", line: "#32363C", ink: "#E4E7EB", quiet: "#949DA9",
                          accent: "#3FB8C1", onAccent: "#0A1B1D", ok: "#5CC487", warn: "#E8A94A", bad: "#FF7A6E"))
        static let paper = HabitLook(
            light: Colours(ground: "#F3F4F1", surface: "#FBFBFA", raised: "#FBFBFA", line: "#D5D8D2", ink: "#1C1E1A", quiet: "#4E534C",
                           accent: "#1F4D3A", onAccent: "#FFFFFF", ok: "#237040", warn: "#96590A", bad: "#C2362B"),
            font: "\"Iowan Old Style\",Palatino,Georgia,serif", radii: [0, 0, 0])
        static let phosphor = HabitLook(
            dark: Colours(ground: "#0E1411", surface: "#15201B", raised: "#1C2C24", line: "#24352C", ink: "#E5F6EC", quiet: "#A7CDB8",
                          accent: "#3DDC97", onAccent: "#062117", ok: "#5CC487", warn: "#E8A94A", bad: "#FF8D82"),
            font: "ui-monospace,\"SF Mono\",Menlo,monospace", radii: [0, 0, 0])
    }

    /// The theme's colours as index.html has them, solid: these pages use them for lists and dialogs too.
    struct Colours: Equatable {
        var ground, surface, raised, line, ink, quiet, accent, onAccent, ok, warn, bad: String
    }
    enum Page { case now, habits }

    /// A script that gives such a page the panel's colours and letters, under the names the page itself uses
    /// (now/public/styles.css and popover.css; nep/src/styles/tokens.css).
    func dress(_ page: Page) -> String? {
        if page == .habits { return dressHabits() }
        guard let c = colours else { return nil }
        let system = "-apple-system,system-ui,sans-serif"
        let names: [(String, String)] = [
            ("bg", c.ground), ("surface", c.surface), ("surface-2", c.raised), ("surface-3", c.raised), ("hover", c.raised), ("field", c.ground),
            ("border", c.line), ("border-strong", c.line), ("line", c.line), ("rule", c.line),
            ("text", c.ink), ("text-2", c.quiet), ("text-3", c.quiet), ("mute", c.quiet), ("faint", c.quiet), ("dim", c.quiet),
            ("acc", c.accent), ("acc-ink", c.onAccent), ("accent", c.accent), ("accent-ink", c.accent), ("on-accent", c.onAccent),
            ("ok", c.ok), ("warn", c.warn), ("crit", c.bad), ("sans", system),
        ]
        // NOW's popover sets its names again on the body, so both get them.
        let css = ":root,body{" + names.map { "--\($0.0):\($0.1)!important" }.joined(separator: ";") + "}"
            + (clear ? "body{background:transparent!important}" : "")
            // NOW's cards as the panel draws its own: no outline, one corner.
            + ".dt-card,.dt-app,.dt-notify{border-color:transparent;border-radius:16px}"
        return Self.sheet(css)
    }

    private func dressHabits() -> String {
        let look = colours.map { HabitLook(dark: $0) } ?? habits
        func block(_ c: Colours) -> String {
            let names: [(String, String)] = [
                ("color-paper", c.ground), ("color-card", clear ? "#FFFFFF12" : c.surface), ("color-sheet", c.raised), ("color-border", c.line),
                ("color-ink", c.ink), ("color-pencil", c.quiet), ("sky-pencil", c.quiet), ("color-violet", c.accent), ("color-on-violet", c.onAccent),
                ("color-attention", c.warn), ("color-on-attention", c.ground), ("color-amber-text", c.warn),
                ("color-amber-bg", "color-mix(in srgb,\(c.warn) 12%,\(c.surface))"), ("color-danger", c.bad),
                ("color-ok", c.ok), ("color-on-ok", c.ground),
            ]
            return ":root{" + names.map { "--\($0.0):\($0.1)!important" }.joined(separator: ";") + "}"
        }
        var css = ":root{--font-ui:\(look.font)!important;--radius-sm:\(look.radii[0])px!important;--radius-md:\(look.radii[1])px!important;--radius-lg:\(look.radii[2])px!important}"
        switch (look.light, look.dark) {
        case let (light?, dark?): css += block(light) + "@media (prefers-color-scheme:dark){" + block(dark) + "}"
        case let (one?, nil), let (nil, one?): css += block(one)
        case (nil, nil): break
        }
        if clear { css += "body{background:transparent!important}" }
        // The page's drawings have a light and a dark set too: they follow the theme, or the Mac where the theme does.
        let one = look.light == nil ? "dark" : look.dark == nil ? "light" : nil
        return Self.sheet(css) + (one.map { "document.documentElement.dataset.theme=document.documentElement.dataset.hostTheme='\($0)';" } ?? "")
    }

    /// A sheet made in script: the habits page's Content-Security-Policy refuses a <style> element.
    private static func sheet(_ css: String) -> String {
        "{const s=new CSSStyleSheet();s.replaceSync('\(css)');document.adoptedStyleSheets=[...document.adoptedStyleSheets,s]}"
    }

    static func of(theme: String?) -> PanelLayout {
        switch theme {
        case "smoke": PanelLayout(left: smokeRail + smokeGap + column, corner: smokeCorner, dark: true, colours: Colours(
            ground: "#2A3138", surface: "#343B42", raised: "#434A51", line: "#4A5158", ink: "#FFFFFF", quiet: "#D6DBE0",
            accent: "#F1F2F0", onAccent: "#16181B", ok: "#B0F2CB", warn: "#FFD684", bad: "#FFC4BC"), clear: true)
        case "graphite": PanelLayout(left: 56 + column, dark: true, colours: Colours(
            ground: "#1A1B1D", surface: "#242528", raised: "#303236", line: "#34363A", ink: "#ECEDEE", quiet: "#A9ADB3",
            accent: "#4CC3CB", onAccent: "#08191B", ok: "#6FD39A", warn: "#EDB45C", bad: "#FF8D82"))
        case "dial": PanelLayout(left: 56 + column, dark: true, colours: Colours(
            ground: "#0F1416", surface: "#1A2124", raised: "#2A3438", line: "#273034", ink: "#F0F3F3", quiet: "#A0ABB0",
            accent: "#F0F3F3", onAccent: "#0F1416", ok: "#7BD6A2", warn: "#EDB45C", bad: "#FF8D82"))
        case "paper": PanelLayout(left: 56 + column, habits: .paper)
        case "phosphor": PanelLayout(left: 56 + column, habits: .phosphor)
        default: PanelLayout(left: 56 + column)
        }
    }
    /// The column with the pages of a group, in every theme (index.html has the same 172px).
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
    private var prompted = false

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
    /// icon is left to the icon, which closes the panel itself; macOS's own prompts are not apps and leave it open, and so does
    /// everything while a popup is up (PopupRoom).
    private func watch(_ p: Window) {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { if let self, !PopupRoom.shared.busy, !self.onAnchor(NSEvent.mouseLocation) { self.close() } }
        }) { watching.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let w = e.window, w !== self.panel, w !== self.anchor?.window, w.sheetParent !== self.panel,
                      w.parent !== self.panel, !PopupRoom.shared.busy, NSApp.modalWindow == nil, w.level.rawValue < NSWindow.Level.popUpMenu.rawValue else { return }
                self.close()
            }
            return e
        }) { watching.append(m) }
        frontWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let app, app != NSRunningApplication.current else { return }
            let front = PanelFront.of(bundle: app.bundleIdentifier, regular: app.activationPolicy == .regular)
            MainActor.assumeIsolated { self?.changed(front) }
        }
    }
    /// After Touch ID macOS puts the app that was in front before back there, not Dev Buddy: that is no one leaving the
    /// panel, so it stays and takes the keyboard again.
    private func changed(_ front: PanelFront) {
        switch front {
        case .prompt: prompted = true
        case .helper: break
        case .app where prompted:
            prompted = false
            NSApp.activate(ignoringOtherApps: true)
            if !PopupRoom.shared.busy { panel?.makeKeyAndOrderFront(nil) }
        case .app: if !PopupRoom.shared.busy { close() }
        }
    }
    private func unwatch() {
        prompted = false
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
    static let cover: CGFloat = 0.9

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
