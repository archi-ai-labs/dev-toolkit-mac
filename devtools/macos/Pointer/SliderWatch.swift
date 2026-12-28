import AppKit
import ApplicationServices

/// Whether a place on the screen is the handle of a slider or a scroll bar. Asks macOS only what kind of control it is, never what is in
/// it. Needs the permission Dev Buddy has for pasting; without it the answer is no, and nothing is asked of the person.
enum SliderWatch {
    static let roles: Set<String> = [kAXSliderRole, kAXScrollBarRole, kAXValueIndicatorRole]
    private static let queue = DispatchQueue(label: "slider-watch", qos: .userInitiated)

    /// `at`: as NSEvent.mouseLocation. Asked beside the main thread, for an app may be slow to answer.
    static func look(at: CGPoint, _ answer: @escaping @MainActor (Bool) -> Void) {
        guard AXIsProcessTrusted(), let top = NSScreen.screens.first?.frame.maxY else { return }
        queue.async {
            let found = slider(CGPoint(x: at.x, y: top - at.y))
            DispatchQueue.main.async { MainActor.assumeIsolated { answer(found) } }
        }
    }
    static func slider(_ p: CGPoint) -> Bool {
        let system = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(system, 0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, var e = hit else { return false }
        for _ in 0..<2 {   // the knob itself, or what it belongs to
            if let role: String = AX.get(e, kAXRoleAttribute), roles.contains(role) { return true }
            guard let up: AXUIElement = AX.get(e, kAXParentAttribute) else { break }
            e = up
        }
        // Many apps only name the group round it: looks for one in there that is at this place.
        var next = [hit!], seen = 0
        while !next.isEmpty, seen < 80 {
            let e = next.removeFirst(); seen += 1
            guard let inside: [AXUIElement] = AX.get(e, kAXChildrenAttribute) else { continue }
            for c in inside.prefix(40) where AX.frame(c)?.insetBy(dx: -4, dy: -4).contains(p) == true {
                if let role: String = AX.get(c, kAXRoleAttribute), roles.contains(role) { return true }
                next.append(c)
            }
        }
        return false
    }
}
