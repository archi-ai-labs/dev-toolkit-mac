import AppKit

/// One Claude session that finished its turn and waits for the user (`work.waitingList` of /api/badge).
struct WaitingSession: Equatable {
    let id: String
    let title: String
    let project: String?
    let ccdId: String?
    /// The app the session runs in, as NOW reads the process tree: "claude-desktop", "openmausbot", "cursor"…
    let host: String?

    /// Where a click goes: the app around the session when it is not Claude Desktop, else the session in Claude Desktop.
    var open: String? { HostApp.file(host) != nil ? "host:" + host! : ccdId }
}

/// The apps a Claude session can live in, besides Claude Desktop and the terminals (which one of those is not known).
enum HostApp {
    static func file(_ key: String?) -> String? {
        ["openmausbot": "OpenMausBot.app", "cursor": "Cursor.app", "vscode": "Visual Studio Code.app",
         "windsurf": "Windsurf.app", "antigravity": "Antigravity.app"][key ?? ""]
    }

    /// Brings that app forward, started if it is not running. False: not on this Mac.
    @discardableResult static func open(_ key: String) -> Bool {
        guard let file = file(key) else { return false }
        if let a = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.lastPathComponent == file }) { return a.activate() }
        let url = ["/Applications", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: $0).appendingPathComponent(file) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
        guard let url else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}

/// What the menu bar shows for NOW, taken as-is from the server's `/api/badge`.
///
/// The app knows no quota rule: text, tone and alert level are all decided by the server
/// (now/src/badge.js), so the menu bar and the dashboard can never disagree.
struct NowBadge: Equatable {
    var quotaText = "—"
    var tip = "NOW: server not reachable"
    /// The server answered.
    var live = false
    /// The answer is still current. A stale number looks exactly like a fresh one, so it is drawn dimmed.
    var fresh = true
    /// `dot` (amber dot), `bang` or `flood` (red disc with "!"). Nil = nothing to flag. It is about sitting for too long,
    /// not about the quota, so it never colours the quota.
    var alertLevel: String?
    /// Tooltip line for the alert, and NOW's note when it cannot read the data (fix included). For the rail badge.
    var alertSay: String?
    var note: String?
    /// Claude sessions awake right now, for the count on the AI column's "Phiên" link.
    var awake = 0
    /// Awake sessions that finished their turn and wait for the user (the Phiên page's "chờ bạn").
    var waiting = 0
    /// Those waiting sessions, so the app can notify for the ones that just started waiting.
    var waitingList: [WaitingSession] = []
    /// The 7-day window from /api/badge `quota.week`, for the AI page header: percent used, ms until it runs out
    /// at the current pace (nil when it will not), and whether there is enough data to project.
    var weekUsed: Double?
    var weekExhaustMs: Double?
    var weekKnown = false
    /// How much of that window has passed, 0 to 1, for the pace mark on the Overview.
    var weekElapsed: Double?
    /// Percent used at the reset at the current pace, over 100 when it runs out early. nil: NOW cannot tell.
    var weekProjected: Double?

    /// Minutes since the last break, from NOW's character. nil while its game is off.
    var satMin: Int?

    var dim: Bool { !(live && fresh) }
    /// How the week is going, for the colour of the quota wherever the app draws it.
    var weekLevel: Level { live ? Level.quota(used: weekUsed, exhaustMs: weekExhaustMs, known: weekKnown, elapsed: weekElapsed) : .normal }
}
