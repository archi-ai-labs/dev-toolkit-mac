import AppKit

/// Why Dev Buddy ends. Nothing on screen says that it is off, so an app that is gone must be traceable: one line per ending in `quit.log`.
enum QuitReason: Equatable {
    case menu, settings, off, signal
    /// macOS asked: the Dock, a log out, or another app, by name when it is known.
    case asked(String?)
    case other

    var text: String {
        switch self {
        case .menu: "menu"
        case .settings: "settings"
        case .off: "turned off"
        case .signal: "SIGTERM (an update or kill)"
        case .asked(let who): "quit event" + (who.map { " from " + $0 } ?? "")
        case .other: "other"
        }
    }
}

enum QuitLog {
    static let most = 50
    /// The log with one more line; only the newest stay.
    static func adding(_ reason: QuitReason, version: String, at now: Date, to old: String) -> String {
        let clean = reason.text.map { $0.isNewline ? " " : String($0) }.joined()
        let lines = old.split(whereSeparator: \.isNewline).map(String.init) + ["\(now.ISO8601Format()) \(version) \(clean)"]
        return lines.suffix(most).joined(separator: "\n") + "\n"
    }
    static func write(_ reason: QuitReason, version: String, in folder: URL = SupportFolder.url) {
        let file = folder.appendingPathComponent("quit.log")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(adding(reason, version: version, at: Date(), to: old).utf8).write(to: file, options: .atomic)
    }
}

/// ⌘Q shuts what is in front and leaves the app running: its menu is never seen, so nothing would tell that ⌘Q ends all of it.
enum QuitKey {
    enum Act: Equatable { case nothing, panel, close, escape }
    /// `panel`: the menu bar's panel is in front. `closable`: a window with a close button. The rest shut with Esc.
    static func act(front: Bool, panel: Bool, closable: Bool) -> Act { !front ? .nothing : panel ? .panel : closable ? .close : .escape }

    @MainActor static func press(panel: NSWindow?, shut: () -> Void) {
        let w = NSApp.keyWindow
        switch act(front: w != nil, panel: w != nil && w === panel, closable: w?.styleMask.contains(.closable) == true) {
        case .nothing: break
        case .panel: shut()
        case .close: w?.performClose(nil)
        case .escape:
            guard let w, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                  isARepeat: false, keyCode: 53) else { return }
            w.sendEvent(e)
        }
    }
}
