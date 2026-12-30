import AppKit
import Carbon.HIToolbox

/// Listens for the code ⌥⌘ (FlickCode), shows the names around the pointer and says which one was flicked at.
///
/// No permission: macOS tells any app which modifier keys are down, how many keys were pressed (not which) and where the pointer
/// is. Nothing is held back from the app in front. Arrows and Esc are taken only while the names wait for a flick.
@MainActor final class FlickSign {
    nonisolated static let key = "dt.flick"
    /// Off until switched on in Settings › Shortcuts.
    nonisolated static var isOn: Bool { get { UserDefaults.standard.bool(forKey: key) } set { UserDefaults.standard.set(newValue, forKey: key) } }

    var onPick: (FlickCode.Way) -> Void = { _ in }
    /// The code belongs to somebody else now: another Mac's screen is in front, and that Mac shows its own names.
    var elsewhere: () -> Bool = { false }
    /// Something of ours is in front that down can leave.
    var hasBack: () -> Bool = { false }
    nonisolated static func name(_ way: FlickCode.Way) -> String {
        switch way {
        case .up: "Terminal"
        case .left: L("History", "Lịch sử")
        case .right: "Dev Buddy"
        case .down: L("Back", "Quay lại")
        }
    }

    private var code = FlickCode(), timer: Timer?, fast = false
    private var mods: CGEventFlags = [], presses: UInt32 = 0, pressedAt: Double?, keys: [HotKey] = []
    private let rose = FlickRose()
    private static let watched: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
    private static let pressKinds: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]

    /// Starts or stops listening, as the switch says now.
    func apply(on: Bool = FlickSign.isOn) {
        if on { if timer == nil { look(fast: false) } } else { stop() }
    }
    func stop() {
        timer?.invalidate(); timer = nil
        code = FlickCode(); keys = []; pressedAt = nil; rose.hide()
    }

    /// 30 looks a second for the keys alone (a touch lasts longer than that), 60 while a code is under way.
    private func look(fast: Bool) {
        timer?.invalidate(); self.fast = fast
        let t = Timer(timeInterval: fast ? 1.0 / 60 : 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = fast ? 0.002 : 0.006
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private static func pressed() -> UInt32 { pressKinds.reduce(0) { $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1) } }

    private func look() {
        let now = ProcessInfo.processInfo.systemUptime
        let flags = CGEventSource.flagsState(.combinedSessionState).intersection(Self.watched)
        if code.isIdle {
            guard flags != mods else { return }
            mods = flags
            // Password fields are left alone, and so is a window onto another Mac.
            if flags.isEmpty || IsSecureEventInputEnabled() || elsewhere() { return }
            presses = Self.pressed(); code.hasBack = hasBack()
            feed(Self.event(flags), now)
        } else {
            let count = Self.pressed()
            if count != presses { presses = count; if pressedAt == nil { pressedAt = now } }
            // The arrows are counted too, and their own answer comes a moment later: wait for it.
            if let at = pressedAt, !code.isWaiting || now - at > 0.06 { pressedAt = nil; feed(.press, now) }
            if flags != mods { mods = flags; feed(Self.event(flags), now) }
            feed(.at(NSEvent.mouseLocation), now)
            feed(.tick, now)
        }
        if fast == code.isIdle { look(fast: !code.isIdle) }
        if code.isIdle { pressedAt = nil }
    }
    nonisolated static func event(_ f: CGEventFlags) -> FlickCode.Event {
        .mods(command: f.contains(.maskCommand), option: f.contains(.maskAlternate), other: f.contains(.maskShift) || f.contains(.maskControl))
    }

    private func feed(_ event: FlickCode.Event, _ now: Double) {
        let result = code.feed(event, at: now)
        switch result {
        case .show: rose.show(at: NSEvent.mouseLocation, back: code.hasBack)
        case .hide: rose.hide()
        case .pick(let way):
            rose.show(at: NSEvent.mouseLocation, only: way)
            onPick(way)
        case nil: break
        }
        if code.isWaiting == keys.isEmpty { takeKeys(code.isWaiting) }
    }

    private func takeKeys(_ take: Bool) {
        guard take else { keys = []; return }
        let all: [(Int, FlickCode.Event)] = [(kVK_UpArrow, .arrow(.up)), (kVK_LeftArrow, .arrow(.left)), (kVK_RightArrow, .arrow(.right)),
                                             (kVK_DownArrow, .arrow(.down)), (kVK_Escape, .close)]
        keys = all.enumerated().compactMap { i, k in
            HotKey(id: UInt32(60 + i), keyCode: UInt32(k.0), modifiers: 0) { [weak self] in
                // Not inside the handler: the pick lets go of this very key.
                DispatchQueue.main.async { self?.pressedAt = nil; self?.feed(k.1, ProcessInfo.processInfo.systemUptime) }
            }
        }
    }
}

/// A disc of dark glass around the pointer with the names in it. Clicks and the pointer go through; it never takes the keyboard.
@MainActor final class FlickRose {
    private final class Panel: NSPanel { override var canBecomeKey: Bool { false } }
    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var place: NSPoint = .zero, leaving: Timer?
    /// What is behind shows through, blurred. Always dark, so that the names read the same over any app.
    private let glass: NSVisualEffectView = {
        let v = NSVisualEffectView(frame: NSRect(origin: .zero, size: FlickRose.size))
        v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        v.maskImage = NSImage(size: FlickRose.size, flipped: false) { NSBezierPath(ovalIn: $0).fill(); return true }
        return v
    }()
    nonisolated static let size = NSSize(width: 248, height: 248)
    /// Where the pointer is inside the view.
    nonisolated static let middle = NSPoint(x: 124, y: 124)

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = glass
    }

    /// The bottom left corner, so that the whole disc is on the screen the pointer is on.
    nonisolated static func origin(_ pointer: NSPoint, in area: NSRect) -> NSPoint {
        NSPoint(x: max(area.minX, min(pointer.x - middle.x, area.maxX - size.width)), y: max(area.minY, min(pointer.y - middle.y, area.maxY - size.height)))
    }

    func show(at pointer: NSPoint, only way: FlickCode.Way? = nil, back: Bool = false) {
        leaving?.invalidate(); leaving = nil
        let view = FlickRoseView(frame: NSRect(origin: .zero, size: Self.size))
        view.only = way; view.back = back
        if !panel.isVisible || way == nil {   // a pick stays where the names were
            let area = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            place = Self.origin(pointer, in: area)
        }
        glass.subviews.forEach { $0.removeFromSuperview() }
        glass.addSubview(view)
        panel.setFrame(NSRect(origin: place, size: Self.size), display: true)
        panel.invalidateShadow()
        if way == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 0; panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.1; panel.animator().alphaValue = 1 }
        } else {
            panel.animator().alphaValue = 1; panel.alphaValue = 1; panel.orderFrontRegardless()
        }
        if let way {
            leaving = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } }
            say(FlickSign.name(way))
        } else {
            say(L("Arrow up Terminal, left History, right Dev Buddy", "Mũi tên lên Terminal, trái Lịch sử, phải Dev Buddy") + (back ? L(", down Back", ", xuống Quay lại") : ""))
        }
    }
    func hide() { leaving?.invalidate(); leaving = nil; panel.orderOut(nil) }
    private func say(_ words: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

final class FlickRoseView: NSView {
    var only: FlickCode.Way?, back = false
    /// From the middle to a name, and how near the pointer a lit part begins.
    static let out: CGFloat = 78, inner: CGFloat = 34

    static func icon(_ way: FlickCode.Way) -> String {
        switch way {
        case .up: "terminal"
        case .left: "clock.arrow.circlepath"
        case .right: "macwindow"
        case .down: "arrow.uturn.backward"
        }
    }
    static func words(_ way: FlickCode.Way, _ ink: NSColor = .white) -> NSAttributedString {
        NSAttributedString(string: FlickSign.name(way), attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: ink])
    }
    /// Room for the icon with its name under it.
    static func box(_ way: FlickCode.Way) -> NSRect {
        let m = FlickRose.middle, w = ceil(words(way).size().width), h: CGFloat = 46
        let c = switch way {
        case .up: NSPoint(x: m.x, y: m.y + out)
        case .down: NSPoint(x: m.x, y: m.y - out)
        case .left: NSPoint(x: m.x - out, y: m.y)
        case .right: NSPoint(x: m.x + out, y: m.y)
        }
        return NSRect(x: (c.x - w / 2).rounded(), y: c.y - h / 2, width: w, height: h)
    }
    /// A quarter of the disc, with straight gaps to its neighbours.
    static func part(_ way: FlickCode.Way) -> NSBezierPath {
        let middle: CGFloat = switch way { case .right: 0; case .up: 90; case .left: 180; case .down: 270 }
        let far = FlickRose.size.width / 2 - 6, gap: CGFloat = 2.5, p = NSBezierPath()
        let a = 45 - asin(gap / far) * 180 / .pi, b = 45 - asin(gap / inner) * 180 / .pi
        p.appendArc(withCenter: FlickRose.middle, radius: far, startAngle: middle - a, endAngle: middle + a)
        p.appendArc(withCenter: FlickRose.middle, radius: inner, startAngle: middle + b, endAngle: middle - b, clockwise: true)
        p.close()
        return p
    }

    override func draw(_ dirtyRect: NSRect) {
        func grey(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
        let disc = NSBezierPath(ovalIn: bounds)
        NSGradient(starting: grey(0.20, 0.23, 0.27, 0.66), ending: grey(0.08, 0.09, 0.115, 0.80))?.draw(in: disc, angle: -45)
        // Light from above along the edge.
        NSGraphicsContext.saveGraphicsState()
        let rim = NSBezierPath(ovalIn: bounds); rim.append(NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))); rim.windingRule = .evenOdd; rim.addClip()
        NSGradient(starting: .white.withAlphaComponent(0.30), ending: .white.withAlphaComponent(0.06))?.draw(in: bounds, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        if let only { NSGradient(starting: grey(0.62, 0.70, 0.76, 0.50), ending: grey(0.50, 0.57, 0.64, 0.30))?.draw(in: Self.part(only), angle: -90) }

        for way in FlickCode.Way.allCases {
            // Back stays in its place while there is nothing to go back from, only faint.
            let ink = NSColor.white.withAlphaComponent(only == way ? 1 : only != nil ? 0.45 : way == .down && !back ? 0.32 : 0.95)
            let box = Self.box(way), text = Self.words(way, ink), size = text.size()
            text.draw(at: NSPoint(x: box.midX - size.width / 2, y: box.minY))
            guard let image = NSImage(systemSymbolName: Self.icon(way), accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 20, weight: .regular).applying(.init(paletteColors: [ink]))) else { continue }
            let room = NSRect(x: box.midX - 14, y: box.maxY - 24, width: 28, height: 24)
            image.draw(in: NSRect(x: (room.midX - image.size.width / 2).rounded(), y: (room.midY - image.size.height / 2).rounded(), width: image.size.width, height: image.size.height))
        }
        // Where a flick starts.
        let m = FlickRose.middle
        NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: m.x - 3.5, y: m.y - 3.5, width: 7, height: 7)).fill()
    }
}
