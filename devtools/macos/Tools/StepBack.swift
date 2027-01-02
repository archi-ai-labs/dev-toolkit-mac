import AppKit

// A window onto another Mac is in front (Screen Sharing, Remote Desktop), and that Mac has a Dev Buddy of its own: this one
// steps back until the window leaves the front. Its buddy and its words hide, the pointer is the plain one again, and its
// shortcuts are let go of, so that they reach the other Mac. Which app is in front is all it asks; nothing is paired for it.

/// A window of the buddy that hides meanwhile. One that is shown meanwhile comes out afterwards, unless it was closed.
@MainActor protocol StepsBack: NSWindow {
    /// False: it stays. Cards that wait for an answer (a file, a call) are never hidden.
    var steps: Bool { get }
    func reallyOrderFront()
}

@MainActor final class StepBack {
    static let shared = StepBack()
    private static let key = "stepBack"
    private static var viewers: Set<String> = []
    /// On unless switched off: Settings › Sync.
    static var wanted: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    private(set) static var on = false

    /// Told after it stepped back (true) or returned.
    var changed: [(Bool) -> Void] = []
    /// Windows that hide too although they may be shown meanwhile: the chat, the day.
    var others: () -> [NSWindow] = { [] }
    private struct Held { weak var window: NSWindow? }
    private var held: [Held] = [], eyes: [NSObjectProtocol] = [], turn = 0
    /// The app in front. Tests put their own here.
    static var front: () -> String? = {
        guard let a = NSWorkspace.shared.frontmostApplication, !a.isTerminated, !a.isHidden else { return nil }
        return a.bundleIdentifier
    }
    /// How often it makes sure, while stepped back, that the other Mac's window is still there.
    static var sure = 3.0

    /// `viewers`: the apps that show another Mac.
    func begin(_ viewers: Set<String>) {
        guard eyes.isEmpty else { return }
        Self.viewers = viewers
        // That app may also crash, quit or hide, and the Mac may sleep or be locked meanwhile.
        eyes = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification].map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        }
        look()
    }
    func set(wanted: Bool) { UserDefaults.standard.set(wanted, forKey: Self.key); look() }

    /// Passing by that window with ⌘Tab changes nothing: it has to stay in front for a moment. Coming back is at once.
    func look() {
        guard Self.now() != Self.on else { if !Self.on { turn += 1 }; return }
        turn += 1
        let mine = turn
        if Self.on { return go(false) }
        let t = Timer(timeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.turn == mine, Self.now(), !Self.on { self.go(true) } }
        }
        RunLoop.main.add(t, forMode: .common)
    }
    private static func now() -> Bool {
        wanted && viewers.contains(front()?.lowercased() ?? "")
    }
    private func go(_ on: Bool) {
        Self.on = on
        if on {
            let away = NSApp.windows.filter { ($0 as? StepsBack)?.steps == true && $0.isVisible } + others().filter(\.isVisible)
            away.forEach { $0.orderOut(nil) }
            held = away.map { Held(window: $0) }
        } else {
            let back = held.compactMap(\.window)
            held = []
            back.forEach { ($0 as? StepsBack)?.reallyOrderFront() ?? $0.orderFrontRegardless() }
        }
        changed.forEach { $0(on) }
        // Whatever news of that app was missed, the buddy and the shortcuts come back. Not looked at while nothing is stepped back.
        if on { KeyLoop.shared.join(self, every: Self.sure, slack: Self.sure / 3) { [weak self] in self?.look() } } else { KeyLoop.shared.leave(self) }
    }

    /// True: not now, it is shown when the other Mac's window leaves the front.
    func holds(_ w: NSWindow) -> Bool {
        guard Self.on else { return false }
        if !held.contains(where: { $0.window === w }) { held.append(Held(window: w)) }
        return true
    }
    func forget(_ w: NSWindow) { held.removeAll { $0.window === w || $0.window == nil } }
}
