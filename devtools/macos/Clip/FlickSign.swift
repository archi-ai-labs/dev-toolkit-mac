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
        case .left: L("History", "Lịch sử chép")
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

/// The names around the pointer. Clicks and the pointer go through; it never takes the keyboard.
@MainActor final class FlickRose {
    private final class Panel: NSPanel { override var canBecomeKey: Bool { false } }
    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var place: NSPoint = .zero, leaving: Timer?
    nonisolated static let size = NSSize(width: 460, height: 230)
    /// Where the pointer is inside the view.
    nonisolated static let middle = NSPoint(x: 230, y: 100)

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    /// The bottom left corner, so that every name is on the screen the pointer is on.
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
        panel.contentView = view
        panel.setFrame(NSRect(origin: place, size: Self.size), display: true)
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
            say(L("Arrow up Terminal, left History, right Dev Buddy", "Mũi tên lên Terminal, trái Lịch sử chép, phải Dev Buddy") + (back ? L(", down Back", ", xuống Quay lại") : ""))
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
    static let gap: CGFloat = 34, high: CGFloat = 44

    /// The pill of one name, for its text size.
    static func pill(_ way: FlickCode.Way, text: NSSize) -> NSRect {
        let w = ceil(text.width) + 36, m = FlickRose.middle
        return switch way {
        case .up: NSRect(x: (m.x - w / 2).rounded(), y: m.y + gap, width: w, height: high)
        case .left: NSRect(x: m.x - gap - w, y: m.y - high / 2, width: w, height: high)
        case .right: NSRect(x: m.x + gap, y: m.y - high / 2, width: w, height: high)
        case .down: NSRect(x: (m.x - w / 2).rounded(), y: m.y - gap - high, width: w, height: high)
        }
    }
    static let font = NSFont.systemFont(ofSize: 17, weight: .medium)

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let paper = dark ? NSColor(srgbRed: 0.13, green: 0.14, blue: 0.16, alpha: 1) : .white
        let ink = dark ? NSColor(srgbRed: 0.89, green: 0.91, blue: 0.92, alpha: 1) : NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1)
        let m = FlickRose.middle
        for way in FlickCode.Way.allCases where only == way || only == nil && (way != .down || back) {
            let hit = only == way
            let text = NSAttributedString(string: FlickSign.name(way), attributes: [.font: Self.font, .foregroundColor: hit ? paper : ink])
            let size = text.size(), box = Self.pill(way, text: size), shape = NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(dark ? 0.5 : 0.2); shadow.shadowBlurRadius = 12; shadow.shadowOffset = NSSize(width: 0, height: -3); shadow.set()
            (hit ? ink : paper).setFill(); shape.fill()
            NSGraphicsContext.restoreGraphicsState()
            ink.withAlphaComponent(0.16).setStroke(); shape.lineWidth = 1; shape.stroke()
            text.draw(at: NSPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
        }
        // The dot is where a flick starts: seen on white and on black.
        let dot = NSBezierPath(ovalIn: NSRect(x: m.x - 5, y: m.y - 5, width: 10, height: 10))
        ink.setFill(); dot.fill(); paper.setStroke(); dot.lineWidth = 1.5; dot.stroke()
    }
}
