import Foundation

/// What a click on one of Dev Buddy's notifications opens. The senders take their names from here, so a new one is
/// written where its click is decided.
enum Notice {
    static let update = "update", updateNow = "update.now", updateLater = "update.later", link = "tunnel.open"
    static let health = "mac-health.", waiting = "claude-waiting-"
    /// In `userInfo`: the Claude session to open.
    static let session = "ccdId"

    enum Target: Equatable {
        /// The Health page, at the alert with that key.
        case health(String)
        case session(String), sessions, ports, about, update
        /// Of a kind not known here: the panel as it opens by itself.
        case home
    }

    /// `action`: the button that was pressed, nil for the notification itself. nil: there is nothing to open.
    static func target(id: String, category: String = "", session: String? = nil, action: String? = nil) -> Target? {
        if category == update {
            switch action {
            case nil: return .about
            case updateNow: return .update
            default: return nil
            }
        }
        guard action == nil else { return nil }
        if category == link { return .ports }
        if id.hasPrefix(health) { return .health(String(id.dropFirst(health.count))) }
        if let s = session, s.hasPrefix("local_") || s.hasPrefix("host:") { return .session(s) }
        return id.hasPrefix(waiting) ? .sessions : .home
    }

    /// macOS tells of a click twice: once as if the app was opened from the Dock, once with the notification, and not
    /// always in the same order. `heard`: when the last notification came in. The first is waited on for `wait` seconds.
    static let wait = 0.25
    static func isDock(at opened: TimeInterval, heard: TimeInterval?) -> Bool { heard.map { abs($0 - opened) > 1 } ?? true }
}
