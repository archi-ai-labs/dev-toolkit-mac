import AppKit

// No popup of the app is ever covered by the app's own windows.
//
// The panel floats at `.statusBar` (25) in both of its looks and the buddy's menus at `.popUpMenu` (101), while an alert,
// a save panel or any other modal window comes up at `.modalPanel` (8), and a file picker that is not modal at 0, under
// even the chat. So while a popup is up, whatever of ours is above it steps down, still in front of other apps, and goes
// back when the last popup is gone.

/// Which level a window takes while a popup is up. Pure, tested.
enum PopupLevels {
    /// Above the windows of other apps, below a popup.
    static let aside = NSWindow.Level.floating.rawValue
    static let popup = NSWindow.Level.modalPanel.rawValue

    /// The level one of our windows steps down to; nil when it is already out of the way.
    static func stepDown(_ level: Int) -> Int? { level > aside ? aside : nil }
    /// The level a popup is raised to; nil when it is high enough.
    static func raise(_ level: Int) -> Int? { level < popup ? popup : nil }
}

/// What came to the front while the panel is open. Pure, tested.
enum PanelFront {
    /// Another app the person went to; macOS asking for Touch ID or a password; anything else without a Dock icon.
    case app, prompt, helper

    static func of(bundle: String?, regular: Bool) -> PanelFront {
        if let bundle, ["com.apple.LocalAuthentication.UIAgent", "com.apple.SecurityAgent"].contains(bundle) { return .prompt }
        return regular ? .app : .helper
    }
}

/// A window of the app that is a popup itself, known as one from the moment it shows (the fill-in form).
protocol PopupWindow: NSWindow {}

/// Watches for popups anywhere in the app, so no caller has to think of it.
@MainActor
final class PopupRoom {
    static let shared = PopupRoom()

    /// Windows of a system class that must step down too: the plain look's popover.
    var also: () -> [NSWindow?] = { [] }
    /// Fired when the first popup comes up (true) and when the last one is gone (false).
    var onChange: (Bool) -> Void = { _ in }

    private struct Aside { weak var window: NSWindow?; let level: NSWindow.Level }
    private var aside: [Aside] = []
    private let popups = NSHashTable<NSWindow>.weakObjects()
    private var watching: [NSObjectProtocol] = []
    /// A popup is up: a click in it, or in a prompt of macOS, is no reason to close the panel.
    private(set) var busy = false

    func start() {
        guard watching.isEmpty else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            // Without a queue the check runs inside the change itself: before the popup's first picture, and before the
            // panel takes the keyboard back.
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] n in
                let window = n.object as? NSWindow, closing = n.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated { self?.look(at: window, closing: closing) }
            })
        }
    }

    private func look(at window: NSWindow?, closing: Bool) {
        if let window {
            if closing { popups.remove(window) }
            else if window.isVisible, window === NSApp.modalWindow || window is NSSavePanel || window is PopupWindow { popups.add(window) }
        }
        let up = popups.allObjects.filter(\.isVisible)
        guard !up.isEmpty else { return leave() }
        for p in up { if let l = PopupLevels.raise(p.level.rawValue) { p.level = NSWindow.Level(l) } }
        for w in NSApp.windows + also().compactMap({ $0 }) where w.isVisible && isOurs(w) && !popups.contains(w) && !belongs(w, to: up) {
            guard let l = PopupLevels.stepDown(w.level.rawValue) else { continue }
            if !aside.contains(where: { $0.window === w }) { aside.append(Aside(window: w, level: w.level)) }
            w.level = NSWindow.Level(l)
        }
        if !busy { busy = true; onChange(true) }
    }

    private func leave() {
        popups.removeAllObjects()
        guard busy else { return }
        busy = false
        let back = aside
        aside = []
        for a in back { a.window?.level = a.level }
        onChange(false)
    }

    /// The menu bar icon, menus and tooltips live in windows of this app too: only its own windows step down.
    private func isOurs(_ w: NSWindow) -> Bool {
        Bundle(for: type(of: w)) == .main || type(of: w) == NSPanel.self || also().contains { $0 === w }
    }
    private func belongs(_ w: NSWindow, to up: [NSWindow]) -> Bool {
        up.contains { $0 === w.parent || $0 === w.sheetParent }
    }
}
