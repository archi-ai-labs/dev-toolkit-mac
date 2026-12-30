import AppKit
import Carbon.HIToolbox

/// Optional auto-paste: sends ⌘V to the frontmost app.
/// Needs the permission macOS has under three names (`AxPane`), for every app: a few chosen ones do not let it press keys.
/// Without it the app still works: the chosen clip is put on the clipboard and you press ⌘V.
enum Paster {
    /// Read live on every call. `CGPreflightPostEventAccess()` alone is cached for the life of
    /// the process, so a permission granted while the app runs was only seen after a restart.
    static var hasPermission: Bool {
        if let pretend = Permissions.pretend { return pretend(.accessibility) == .on }
        return Permissions.hands == .all || CGPreflightPostEventAccess()
    }

    /// Shows the system prompt (only once per app identity; afterwards use Settings).
    @discardableResult
    static func requestPermission() -> Bool { CGRequestPostEventAccess() }

    static func sendCommandV() {
        sendCommand(CGKeyCode(kVK_ANSI_V))
    }

    /// Sends ⌘ + key (⌘V to paste, ⌘C to copy the selection) to the frontmost app. macOS then drops what is typed on the keyboard
    /// for a quarter of a second, so that it does not mix with it; `overTyping`: it does not, for a press that nobody asked for.
    static func sendCommand(_ key: CGKeyCode, overTyping: Bool = false) {
        guard hasPermission else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            overTyping ? [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents] : [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval)

        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgSessionEventTap)
        up?.post(tap: .cgSessionEventTap)
    }
}
