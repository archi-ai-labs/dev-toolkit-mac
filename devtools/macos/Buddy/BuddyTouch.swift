import AppKit

/// The person took the mouse or keyboard while the agent was in the middle of an action.
struct HandsOff: Error {}

/// Notices the person using the Mac during a task, so the agent lets go instead of fighting over the pointer.
/// A nudge of the mouse only makes it wait. A click, a key or a scroll may have changed something: then it stops and asks.
/// Keeps no record of what was pressed or where. Watches only while a task runs, and needs no permission of its own.
@MainActor final class UserTouch {
    /// Written on every event the agent posts, so it never mistakes itself for the person.
    nonisolated static let tag: Int64 = 0x4255_4444_59
    nonisolated static let calm = 1.5          // seconds without movement before the agent goes on
    nonisolated static let nudge = 12.0        // points; less is a bumped table

    private(set) var used = false
    private var travelled = 0.0, lastMove = -Double.infinity
    private var monitor: Any?
    private let clock: () -> Double

    init(clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) { self.clock = clock }

    var moving: Bool { travelled >= Self.nudge && clock() - lastMove < Self.calm }
    /// Reason enough to let go in the middle of an action.
    var any: Bool { used || moving }

    func clear() { used = false; travelled = 0; lastMove = -.infinity }

    func see(move distance: Double?) {
        guard let distance else { used = true; return }
        let now = clock()
        if now - lastMove >= Self.calm { travelled = 0 }
        travelled += distance; lastMove = now
    }

    func see(_ e: NSEvent) {
        if Self.isOurs(e) { return }
        see(move: e.type == .mouseMoved ? hypot(e.deltaX, e.deltaY) : nil)
    }

    nonisolated static func isOurs(_ e: NSEvent) -> Bool { e.cgEvent?.getIntegerValueField(.eventSourceUserData) == tag }

    /// Events in Dev Buddy' own windows are not reported here, so pressing Stop or Go on never counts as taking over.
    func watch() {
        guard monitor == nil else { return }
        clear()
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .scrollWheel, .keyDown]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] e in MainActor.assumeIsolated { self?.see(e) } }
    }

    func unwatch() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; clear()
    }
}
