import AppKit

/// One Claude session that finished its turn and waits for the user (`work.waitingList` of /api/badge).
struct WaitingSession {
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
struct NowBadge {
    var quotaText = "—"
    var tip = "NOW: server not reachable"
    /// The server answered.
    var live = false
    /// The answer is still current. A stale number looks exactly like a fresh one, so it is drawn dimmed.
    var fresh = true
    /// `dot` (amber dot), `bang` (red disc with "!") or `flood` (red disc, red text). Nil = nothing to flag.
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

    /// Minutes since the last break, from NOW's character. nil while its game is off.
    var satMin: Int?

    var dim: Bool { !(live && fresh) }
}

/// Talks to the NOW server (now/server.js), which runs on its own under launchd.
enum NowClient {
    static var base: String { "http://localhost:\(AppSettings.gatewayPort)" }
    static let serviceLabel = "io.github.archi-ai-labs.now-dash"
    /// A download carries the server inside the app; a copy built from source runs the one in the repository.
    static let bundled = NowConfig.root.isEmpty
    static let root = bundled ? (Bundle.main.resourcePath ?? "") + "/now" : NowConfig.root
    static var agentPath: String { NSHomeDirectory() + "/Library/LaunchAgents/\(serviceLabel).plist" }
    /// Opened from the Downloads folder or a disk image, macOS may run the app from a temporary place that is gone after
    /// a restart: a service must not be pointed there.
    static var inTemporaryPlace: Bool {
        Bundle.main.bundlePath.contains("/AppTranslocation/") || Bundle.main.bundlePath.hasPrefix("/Volumes/")
    }
    /// True when the service is missing or still runs another copy (the app was moved, or was built from source before).
    static var agentOutdated: Bool {
        NSDictionary(contentsOfFile: agentPath)?["WorkingDirectory"] as? String != root
    }

    static func fetchBadge(_ done: @escaping (NowBadge) -> Void) {
        var req = URLRequest(url: URL(string: "\(base)/api/badge?lang=\(Lang.current.rawValue)")!)
        req.timeoutInterval = 4
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var b = NowBadge()
            if let data, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let q = root["quota"] as? [String: Any] {
                    b.live = true
                    b.quotaText = q["text"] as? String ?? "—"
                    if let waste = q["waste"] as? Int, let binding = q["binding"] as? String {
                        b.tip = L("Claude \(binding): \(waste)% projected waste", "Claude \(binding): bỏ phí dự phóng \(waste)%")
                    } else {
                        b.tip = L("Claude: usage rate not readable yet", "Claude: chưa đọc được nhịp tiêu")
                    }
                    if (q["stale"] as? Bool) == true { b.fresh = false; b.tip += L(" · stale numbers", " · số đã cũ") }
                    if let note = q["note"] as? String, !note.isEmpty { b.tip += "\n\(note)"; b.note = note }
                }
                if let q = root["quota"] as? [String: Any], let wk = q["week"] as? [String: Any] {
                    b.weekUsed = (wk["used"] as? NSNumber)?.doubleValue
                    b.weekExhaustMs = (wk["exhaustInMs"] as? NSNumber)?.doubleValue
                    b.weekKnown = (wk["known"] as? Bool) ?? false
                    b.weekElapsed = (wk["elapsed"] as? NSNumber)?.doubleValue
                }
                if let w = root["work"] as? [String: Any], let n = w["awake"] as? Int {
                    b.awake = n; b.waiting = w["waiting"] as? Int ?? 0
                    b.waitingList = (w["waitingList"] as? [[String: Any]] ?? []).compactMap { x in
                        guard let id = x["id"] as? String else { return nil }
                        return WaitingSession(id: id, title: x["title"] as? String ?? id, project: x["project"] as? String, ccdId: x["ccdId"] as? String, host: x["host"] as? String)
                    }
                }
                b.satMin = (root["rest"] as? [String: Any])?["satMin"] as? Int
                if let a = root["alert"] as? [String: Any], let level = a["level"] as? String {
                    b.alertLevel = level
                    if let say = a["say"] as? String, !say.isEmpty { b.tip += "\n\(say)"; b.alertSay = say }
                }
            }
            DispatchQueue.main.async { done(b) }
        }.resume()
    }

    /// `done` gets the body and the HTTP status (0: no answer), off the main thread.
    static func send(_ url: URL, _ method: String, body: Any?, timeout: Double, _ done: @escaping (Data?, Int) -> Void) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        URLSession.shared.dataTask(with: req) { data, response, _ in
            done(data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }.resume()
    }

    /// True when the server answers `/api/ping`.
    static func ping(_ done: @escaping (Bool) -> Void) {
        var req = URLRequest(url: URL(string: "\(base)/api/ping")!)
        req.timeoutInterval = 2
        URLSession.shared.dataTask(with: req) { _, res, _ in
            let ok = (res as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async { done(ok) }
        }.resume()
    }

    /// The running server's process, nil when it does not answer.
    static func serverPID(_ done: @escaping (Int?) -> Void) {
        var req = URLRequest(url: URL(string: "\(base)/api/ping")!)
        req.timeoutInterval = 2
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            DispatchQueue.main.async { done(json?["pid"] as? Int) }
        }.resume()
    }

    /// Asks launchd to start the server if it is down (`now-dash --no-open` bootstraps the LaunchAgent). A download
    /// installs the LaunchAgent itself the first time; from source, build.sh does that.
    static func ensureServer(then done: (() -> Void)? = nil) {
        // The scripts fall back to 4400 unless told the port this app was built for.
        let env = ["NOW_PORT": String(AppSettings.gatewayPort)]
        if bundled, agentOutdated, !inTemporaryPlace { return run("\(root)/bin/install-service", [], env: env, then: done) }
        run("\(root)/bin/now-dash", ["--no-open"], env: env, then: done)
    }

    /// Restarts the server. Its first scan takes 4–6 s, so `done` runs after it can answer.
    static func restartServer(then done: (() -> Void)? = nil) {
        run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/\(serviceLabel)"]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { done?() }
        }
    }

    /// Full dashboard in its own window: the Safari web app when installed, else the default browser.
    static func openDashboard(view: String? = nil) {
        let url = URL(string: view.map { "\(base)/#\($0)" } ?? base)!
        let webApp = NSHomeDirectory() + "/Applications/NOW.app"
        if FileManager.default.fileExists(atPath: webApp) {
            NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: webApp),
                                    configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private static func run(_ path: String, _ args: [String], env: [String: String] = [:], then done: (() -> Void)?) {
        DispatchQueue.global(qos: .utility).async {
            AppControl.exec(path, args, env: env)
            DispatchQueue.main.async { done?() }
        }
    }
}
