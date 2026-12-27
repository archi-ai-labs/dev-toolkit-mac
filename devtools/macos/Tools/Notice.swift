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

        /// For the usage log: the kind of place, never which session or alert.
        var name: String {
            switch self {
            case .health: "health"
            case .session(let id): id.hasPrefix("host:") ? "app" : "session"
            case .sessions: "sessions"
            case .ports: "ports"
            case .about: "about"
            case .update: "update"
            case .home: "home"
            }
        }
    }

    /// What it was about, in one word, for the usage log.
    static func kind(id: String, category: String = "") -> String {
        category == update ? "update" : category == link ? "link" : id.hasPrefix(health) ? "health" : id.hasPrefix(waiting) ? "waiting" : "other"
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

    /// The link that shows a session in Claude Desktop. This form goes straight to the session. `code/continue?session=` looks for
    /// it among those not archived, shows a general page when it is not there, and is ignored when some of Claude's settings are off.
    static func link(session id: String) -> URL? {
        guard id.hasPrefix("local_"), id.count > 6, id.count < 100,
              id.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "_" || $0 == "-") }) else { return nil }
        return URL(string: "claude://code/" + id)
    }

    /// macOS tells of a click twice: once as if the app was opened from the Dock, once with the notification, and not
    /// always in the same order. `heard`: when the last notification came in. The first is waited on for `wait` seconds.
    static let wait = 0.25
    static func isDock(at opened: TimeInterval, heard: TimeInterval?) -> Bool { heard.map { abs($0 - opened) > 1 } ?? true }
}
