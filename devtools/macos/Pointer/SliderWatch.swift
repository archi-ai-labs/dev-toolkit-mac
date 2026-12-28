import AppKit
import ApplicationServices

/// Whether a place on the screen is the knob of a slider or a scroll bar, and where that knob is while it is dragged. Asks macOS only what
/// kind of control it is, its place and how far it is set. Needs the permission Dev Buddy has for pasting; without it the answer is
/// no, and nothing is asked of the person.
enum SliderWatch {
    static let bars: Set<String> = [kAXSliderRole, kAXScrollBarRole]
    /// A slider or a scroll bar, and its knob when the app names it. Used on `queue` only.
    struct Handle: @unchecked Sendable { let bar: AXUIElement, thumb: AXUIElement?, upright: Bool, scrolls: Bool }
    private static let queue = DispatchQueue(label: "slider-watch", qos: .userInteractive)

    /// `at`: as NSEvent.mouseLocation. Asked beside the main thread, for an app may be slow to answer.
    static func look(at: CGPoint, _ answer: @escaping @MainActor (Handle?) -> Void) {
        guard AXIsProcessTrusted(), let top = NSScreen.screens.first?.frame.maxY else { return }
        queue.async { let found = handle(CGPoint(x: at.x, y: top - at.y)); DispatchQueue.main.async { MainActor.assumeIsolated { answer(found) } } }
    }
    /// The middle of the knob, as NSEvent.mouseLocation.
    static func knob(of h: Handle, _ answer: @escaping @MainActor (CGPoint?) -> Void) {
        guard let top = NSScreen.screens.first?.frame.maxY else { return }
        queue.async { let p = middle(h).map { CGPoint(x: $0.x, y: top - $0.y) }; DispatchQueue.main.async { MainActor.assumeIsolated { answer(p) } } }
    }

    private static func role(_ e: AXUIElement) -> String { AX.get(e, kAXRoleAttribute) ?? "" }
    private static func inside(_ e: AXUIElement) -> [AXUIElement] { AX.get(e, kAXChildrenAttribute) ?? [] }

    /// Places from here on are as macOS gives them: from the upper left corner of the first screen.
    static func handle(_ p: CGPoint) -> Handle? {
        let system = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(system, 0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, let hit else { return nil }
        var e = hit
        for _ in 0..<3 {   // the knob itself, or what it belongs to
            if bars.contains(role(e)) { return handle(of: e) }
            guard let up: AXUIElement = AX.get(e, kAXParentAttribute) else { break }
            e = up
        }
        // Many apps only name the group round it: looks for one in there that is at this place.
        var next = [hit], seen = 0
        while !next.isEmpty, seen < 80 {
            let e = next.removeFirst(); seen += 1
            for c in inside(e).prefix(40) where AX.frame(c)?.insetBy(dx: -4, dy: -4).contains(p) == true {
                if bars.contains(role(c)) { return handle(of: c) }
                next.append(c)
            }
        }
        return nil
    }
    private static func handle(of bar: AXUIElement) -> Handle {
        let f = AX.frame(bar) ?? .zero, way: String? = AX.get(bar, kAXOrientationAttribute)
        let thumb = inside(bar).first { role($0) == kAXValueIndicatorRole }
        return Handle(bar: bar, thumb: thumb, upright: way.map { $0 == kAXVerticalOrientationValue } ?? (f.height > f.width), scrolls: role(bar) == kAXScrollBarRole)
    }
    static func middle(_ h: Handle) -> CGPoint? {
        guard let f = AX.frame(h.bar), f.width > 0, f.height > 0 else { return nil }
        if let t = h.thumb.flatMap(AX.frame), t.width > 2, t.height > 2, h.upright ? t.height < f.height : t.width < f.width { return CGPoint(x: t.midX, y: t.midY) }
        guard let v: NSNumber = AX.get(h.bar, kAXValueAttribute) else { return nil }
        let low: NSNumber? = AX.get(h.bar, kAXMinValueAttribute), high: NSNumber? = AX.get(h.bar, kAXMaxValueAttribute)
        let a = low?.doubleValue ?? 0, b = high?.doubleValue ?? 1; guard b > a else { return nil }
        let u = min(max((v.doubleValue - a) / (b - a), 0), 1), r = min(f.width, f.height) / 2
        return h.upright ? CGPoint(x: f.midX, y: h.scrolls ? f.minY + r + (f.height - 2 * r) * u : f.maxY - r - (f.height - 2 * r) * u) : CGPoint(x: f.minX + r + (f.width - 2 * r) * u, y: f.midY)
    }
}
