import Foundation

/// What a click on one of Dev Buddy's notifications opens. The senders take their names from here, so a new one is
/// written where its click is decided.
enum Notice {
    static let update = "update", updateNow = "update.now", updateLater = "update.later", link = "tunnel.open"
    static let health = "mac-health.", waiting = "claude-waiting-"
    /// Several sessions in one notification: `waiting` with this in place of the session.
    static let several = "several"
    /// The button that switches off the kind of the notification it is on.
    static let off = "kind.off"
    /// In `userInfo`: the Claude session to open.
    static let session = "ccdId"

    enum Target: Equatable {
        /// The Health page, at the alert with that key.
        case health(String)
        case session(String), sessions, ports, about, update
        /// That kind is switched off, and Personal › Notifications shows it.
        case mute(NoticeKind)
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
            case .mute: "off"
            }
        }
    }

    /// What it was about, in one word, for the usage log.
    static func kind(id: String, category: String = "") -> String {
        NoticeKind.of(id: id, category: category)?.rawValue ?? "other"
    }

    /// `action`: the button that was pressed, nil for the notification itself. nil: there is nothing to open.
    static func target(id: String, category: String = "", session: String? = nil, action: String? = nil) -> Target? {
        if action == off { return NoticeKind.of(id: id, category: category).map { .mute($0) } }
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

/// The kinds of notification, each with its own switch in Personal › Notifications. Off means that none is sent, by the app or by
/// the readings that launchd runs: both read the same defaults.
enum NoticeKind: String, CaseIterable {
    case waiting, health, link, update

    static let allKey = "notifyAll"
    /// The first two are from before there was a page for this, so what was chosen stays.
    var key: String {
        switch self { case .waiting: "notifyWaitingSessions"; case .health: "notifyHealthAlerts"; case .link: "notifySharedLink"; case .update: "notifyUpdate" }
    }
    /// Its category at macOS, which holds its buttons.
    var category: String {
        switch self { case .waiting: "claude.waiting"; case .health: "mac.health"; case .link: Notice.link; case .update: Notice.update }
    }

    static func of(id: String, category: String = "") -> NoticeKind? {
        allCases.first { $0.category == category } ?? (id.hasPrefix(Notice.health) ? .health : id.hasPrefix(Notice.waiting) ? .waiting : nil)
    }

    static func all(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: allKey) as? Bool ?? true }
    /// Its own switch, whatever the one for all says. Sessions have to be asked for; the others are on until switched off.
    func chosen(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: key) as? Bool ?? (self != .waiting) }
    /// Whether one is sent.
    func on(_ d: UserDefaults = .standard) -> Bool { Self.all(d) && chosen(d) }
}

/// When a waiting Claude session rings: each one at most once in 15 minutes, and all of them together at most once in 5. One that
/// has to wait for that rings as soon as it may, together with the others, and only if it is still waiting then.
struct WaitRing {
    static let same = 900.0, any = 300.0
    private var known: Set<String>?          // waiting at the last reading
    private var due: Set<String> = []        // started waiting, not told yet
    private var told: [String: Double] = [:], last = -Double.infinity

    /// The sessions to tell about now, in the order given. `on` false: take note in silence, so switching it on is not a flood.
    mutating func next(_ waiting: [String], on: Bool = true, now: Double) -> [String] {
        let ids = Set(waiting)
        defer { known = ids }
        told = told.filter { now - $0.value < Self.same && $0.value <= now }
        if last > now { last = -.infinity }   // the clock was set back
        guard on, let known else { due = []; return [] }
        due = due.intersection(ids).union(ids.subtracting(known))
        guard now - last >= Self.any else { return [] }
        let ready = waiting.filter { due.contains($0) && told[$0] == nil }
        guard !ready.isEmpty else { return [] }
        due.subtract(ready); last = now
        for id in ready { told[id] = now }
        return ready
    }
    /// The server stopped answering: the next reading is a first look again.
    mutating func forget() { known = nil; due = [] }
}
