import AppKit
import UserNotifications

/// New versions. Settings › About shows how it stands in one line with one button; the page draws it from `page`.
///
/// GitHub is asked for the list of releases when the user presses Check for updates, and once a day by a downloaded copy (one
/// built from source is updated with git and asks only when told to); nothing about this Mac is sent. A new version is
/// announced once and stays offered in the right-click menu and in Settings › About. Nothing is downloaded or installed until
/// the user says so. Main thread only.
enum Release {
    static let repo = "archi-ai-labs/dev-toolkit-mac"
    private static let checkedKey = "updateCheckedAt", latestKey = "updateLatest", summaryKey = "updateSummary", toldKey = "updateTold"
    private static let sizeKey = "updateSize", openedKey = "versionOpened", landedKey = "updateLanded", backKey = "updateTakenBack"
    /// The harness of Tests/UpdateTrial asks its own list.
    static var list = "https://api.github.com/repos/\(repo)/releases?per_page=30"
    static var feed = "https://github.com/\(repo)/releases.atom"

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Which source this copy was built from and when, so two builds of one version can be told apart.
    static var commit: String { Bundle.main.object(forInfoDictionaryKey: "DevToolsCommit") as? String ?? "" }
    static var built: String { Bundle.main.object(forInfoDictionaryKey: "DevToolsBuilt") as? String ?? "" }

    /// The version to offer, nil when this one is the newest known.
    static var update: String? {
        guard NowClient.bundled, let v = UserDefaults.standard.string(forKey: latestKey), ReleaseFeed.isNewer(v, than: current) else { return nil }
        return v
    }

    /// GitHub answered within the last three days, so "newest" is known and not only assumed.
    static var checked: Bool { Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: checkedKey) < 3 * 86_400 }

    // MARK: How it stands

    enum Step: String { case idle, checking, downloading, verifying, ready, restarting }
    private(set) static var step = Step.idle
    /// From the press on Download and install until it is in, stopped or failed.
    static var installing: Bool { step != .idle && step != .checking }
    /// Why GitHub could not be asked (ReleaseFeed.Answer), and why the last try to install failed (updWhy in index.html).
    private static var fail: String?, until: Date?
    private(set) static var problem: String?
    private static var got = 0, waits = false, held: [[String: String]] = []
    /// What this launch has to say once about the update before it: it came in, or it was taken back. Kept until the panel it was read on is shut.
    private static var landed = false, back: (version: String, why: String)?, seen = false

    /// What would stop with the app: `kind` program, server, copy or port, and `name`.
    static var holds: () -> [[String: String]] = { [] }
    /// The whole state changed / only this part of it.
    static var onChange: () -> Void = {}, onStep: () -> Void = {}

    private static var defaults: UserDefaults { .standard }
    private static func summary() -> String? { (defaults.dictionary(forKey: summaryKey)?[Lang.current.rawValue] as? String) }

    static var page: [String: Any] {
        var p: [String: Any] = ["step": step.rawValue, "got": got, "size": defaults.integer(forKey: sizeKey), "later": waits, "holds": held, "source": !NowClient.bundled, "seen": seen]
        // For the command that the page offers when the button did not work: where this copy is built from, or where it is when not in
        // the place the installer takes by itself.
        if !NowClient.bundled { p["root"] = (NowClient.root as NSString).deletingLastPathComponent }
        else if !NowClient.inTemporaryPlace, Bundle.main.bundlePath != NSHomeDirectory() + "/Applications/Dev Buddy.app" { p["app"] = Bundle.main.bundlePath }
        if let v = defaults.string(forKey: latestKey) {
            p["latest"] = v; p["newer"] = ReleaseFeed.isNewer(v, than: current)
            if let s = summary() { p["summary"] = s }
        }
        let at = defaults.double(forKey: checkedKey)
        if at > 0 { p["at"] = at * 1000; p["stale"] = !checked }
        if let fail { p["fail"] = fail }
        if let until { p["until"] = until.timeIntervalSince1970 * 1000 }
        if let problem { p["problem"] = problem }
        if landed { p["landed"] = ["summary": defaults.string(forKey: latestKey) == current ? summary() ?? "" : ""] }
        if let b = back { p["back"] = ["version": b.version, "why": b.why] }
        return p
    }

    /// One line of the right-click menu, and whether a press starts the check (else it opens About, or downloads what is offered).
    static var menu: (title: String, checks: Bool) {
        let v = defaults.string(forKey: latestKey) ?? ""
        return switch step {
        case .checking: (L("Checking for Updates…", "Đang kiểm tra cập nhật…"), false)
        case .downloading, .verifying: (L("Downloading \(v)…", "Đang tải \(v)…"), false)
        case .ready: (L("\(v) Is Ready to Install…", "\(v) đã tải xong, chờ cài…"), false)
        case .restarting: (L("Installing \(v)…", "Đang cài \(v)…"), false)
        case .idle: update.map { (L("Download and Install \($0)", "Tải và cài \($0)"), false) } ?? (L("Check for Updates", "Kiểm tra cập nhật"), true)
        }
    }

    /// A press on the button of Settings › About.
    static func act(_ what: String) {
        switch what {
        case "check": check()
        case "get": get()
        case "install": waits = false; look(); if held.isEmpty { go() } else { onStep() }
        case "force": let known = held; look(); if held.allSatisfy(known.contains) { go() } else { onStep() }   // something started since
        case "later": waits = true; onStep()
        case "cancel": cancel()
        case "seen": seen = true; defaults.removeObject(forKey: landedKey); defaults.removeObject(forKey: backKey)
        default: break
        }
    }

    // MARK: Launch

    /// True when there is something to say about an update that just happened: the panel that opens then opens on About.
    static func opened() -> Bool {
        guard NowClient.bundled, !AppControl.isTestCopy else { return false }
        if ReleaseFeed.landed(on: current, last: defaults.string(forKey: openedKey), checkedBefore: defaults.double(forKey: checkedKey) > 0) { defaults.set(current, forKey: landedKey) }
        defaults.set(current, forKey: openedKey)
        let note = SupportFolder.url.appendingPathComponent("update-failed")
        if let text = try? String(contentsOf: note, encoding: .utf8), let b = ReleaseFeed.takenBack(text) {
            defaults.set("\(b.version) \(b.why)", forKey: backKey)
            try? FileManager.default.removeItem(at: note)
        }
        landed = defaults.string(forKey: landedKey) == current
        back = defaults.string(forKey: backKey).flatMap(ReleaseFeed.takenBack)
        return landed || back != nil
    }

    // MARK: Checking

    private static var timer: Timer?
    private static var lastTry = Date.distantPast

    /// Looks every hour whether a day has passed: the app can stay open for weeks, and the Mac sleeps in between.
    static func startChecking() {
        guard NowClient.bundled, !AppControl.isTestCopy else { return }
        let t = Timer(timeInterval: 3_600, repeats: true) { _ in checkDaily() }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Just updated by a copy that did not keep the line that says what is new: asked for now.
        if landed, defaults.string(forKey: latestKey) != current { ask { if case .list(let l) = $0 { found(l) } } }
        checkDaily()
        announce()   // found earlier, while notifications were still off
    }

    static func checkDaily() {
        guard NowClient.bundled, !AppControl.isTestCopy, step == .idle,
              Date().timeIntervalSince1970 - defaults.double(forKey: checkedKey) > 86_400,
              Date().timeIntervalSince(lastTry) > 3_000 else { return }   // offline: again in an hour, not at every look at Settings
        ask { if case .list(let l) = $0 { found(l); announce() } }
    }

    /// The button. Always asks now, and always ends in an answer.
    static func check() {
        guard step == .idle, !AppControl.isTestCopy else { return }
        step = .checking; fail = nil; until = nil; problem = nil
        said()
        onStep()
        ask { answer in
            step = .idle
            switch answer {
            case .list(let l):
                found(l)
                if let v = update { defaults.set(v, forKey: toldKey) }   // it was just read: no notification on top
            case .failed(let why, let end): fail = why; until = end; onChange()
            }
        }
    }

    private static func ask(_ done: @escaping (ReleaseFeed.Answer) -> Void) {
        guard let url = URL(string: list) else { return done(.failed("network")) }
        lastTry = Date()
        // GitHub's answer may be kept for a minute, which would be an old answer to a new press.
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let r = response as? HTTPURLResponse
            let a = ReleaseFeed.answer(data, status: r?.statusCode ?? 0, remaining: r?.value(forHTTPHeaderField: "x-ratelimit-remaining"), reset: r?.value(forHTTPHeaderField: "x-ratelimit-reset"))
            // The list answers only 60 questions an hour from one network, shared by everybody on it; the website does not count.
            guard case .failed(let why, _) = a, why == "limit" || why == "refused", let url = URL(string: feed) else { return DispatchQueue.main.async { done(a) } }
            let second = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
            URLSession.shared.dataTask(with: second) { data, response, _ in
                let found = (response as? HTTPURLResponse)?.statusCode == 200 ? data.map(ReleaseFeed.website) ?? [] : []
                DispatchQueue.main.async { done(found.isEmpty ? a : .list(found)) }
            }.resume()
        }.resume()
    }

    private static func found(_ items: [ReleaseFeed.Item]) {
        guard var new = ReleaseFeed.newest(items) else { return }
        if new.version == defaults.string(forKey: latestKey) {
            new = ReleaseFeed.filled(new, summary: defaults.dictionary(forKey: summaryKey) as? [String: String] ?? [:], size: defaults.integer(forKey: sizeKey))
        }
        fail = nil; until = nil
        defaults.set(Date().timeIntervalSince1970, forKey: checkedKey)
        if !installing {   // what is being downloaded keeps its name
            defaults.set(new.version, forKey: latestKey)
            defaults.set(new.summary, forKey: summaryKey)
            defaults.set(new.size, forKey: sizeKey)
        }
        onChange()
    }

    // MARK: Telling

    /// One notification for each version. Never asks for the permission: without it, the menu and Settings show the version.
    private static func announce() {
        guard NoticeKind.update.on(), let v = update, UserDefaults.standard.string(forKey: toldKey) != v else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized else { return }
            DispatchQueue.main.async {
                guard UserDefaults.standard.string(forKey: toldKey) != v else { return }
                UserDefaults.standard.set(v, forKey: toldKey)
                let c = UNMutableNotificationContent()
                c.title = L("Dev Buddy \(v) is out", "Đã có Dev Buddy \(v)")
                let summary = UserDefaults.standard.dictionary(forKey: summaryKey)?[Lang.current.rawValue] as? String
                c.body = summary ?? L("You have \(current).", "Máy này đang dùng \(current).")
                NoticeSend.send(.update, id: "update-\(v)", c)
            }
        }
    }

    /// Notifications of this kind were switched on.
    static func tell() { if timer != nil { announce() } }

    // MARK: Installing

    private static var pid: pid_t = 0, talk: URL?, watch: Timer?, cancelled = false

    /// Runs the same installer as the first install, from inside this app. It downloads and checks, then waits for `go`: only
    /// then it closes this app, replaces it and opens the new one, and this process never hears back.
    private static func get() {
        guard step == .idle, let v = update, !AppControl.isTestCopy else { return }
        problem = nil; got = 0; waits = false; held = []; cancelled = false
        said()
        var env = ProcessInfo.processInfo.environment
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dev-buddy-update-\(UUID().uuidString)")
        if !NowClient.inTemporaryPlace { env["DEVTOOLS_APP"] = Bundle.main.bundlePath }
        env.merge(["DEVTOOLS_RELEASES": list, "DEVTOOLS_VERSION": v, "DEVTOOLS_TALK": dir.path, "DEVTOOLS_PID": String(getpid()),
                   "DEVTOOLS_SUPPORT": SupportFolder.url.path]) { $1 }
        guard let script = Bundle.main.path(forResource: "get", ofType: "sh"),
              (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let p = spawnDetached(["/bin/zsh", script], env: env) else { problem = "other"; return onChange() }
        pid = p; talk = dir; step = .downloading
        let t = Timer(timeInterval: 0.25, repeats: true) { _ in listen() }
        RunLoop.main.add(t, forMode: .common)
        watch = t
        onChange()
        DispatchQueue.global(qos: .utility).async {
            var status: Int32 = 0
            while waitpid(p, &status, 0) == -1, errno == EINTR {}
            let code = status & 0x7f == 0 ? (status >> 8) & 0xff : -1
            DispatchQueue.main.async { ended(code) }
        }
    }

    private static func ended(_ code: Int32) {
        watch?.invalidate(); watch = nil; pid = 0
        if let talk { try? FileManager.default.removeItem(at: talk) }
        talk = nil; step = .idle; held = []; waits = false
        if !cancelled, code != 0 {
            problem = switch code { case 3: "network"; case 4: "check"; case 5: "folder"; case 6: "gone"; case 7: "refused"; case 8: "space"; default: "other" }
        }
        onChange()
    }

    /// Reads how far the installer is.
    private static func listen() {
        guard let talk, !cancelled, step != .restarting, let said = try? String(contentsOf: talk.appendingPathComponent("step"), encoding: .utf8) else { return }
        let words = said.trimmingCharacters(in: .newlines).split(separator: " ", maxSplits: 1).map(String.init)
        switch words.first {
        case "download":
            let now = (try? FileManager.default.attributesOfItem(atPath: words.last ?? "")[.size] as? Int) ?? 0
            if now != got { got = now; onStep() }
        case "verify": if step != .verifying { step = .verifying; onStep() }
        case "ready":
            let before = held, first = step != .ready
            look()
            if first, held.isEmpty { return go() }
            step = .ready
            if first || held != before { onStep() }
        default: break
        }
    }
    private static func look() { held = holds() }

    private static func go() {
        guard let talk, FileManager.default.createFile(atPath: talk.appendingPathComponent("go").path, contents: nil) else { return }
        step = .restarting; onStep()
    }

    /// Stops the installer and what it started; until `go` it has changed nothing. Also when the app quits.
    static func cancel() {
        guard pid > 0, step != .restarting else { return }
        cancelled = true
        kill(-pid, SIGTERM)
    }
    /// The panel was shut: what was said once is not said again.
    static func panelClosed() { if seen { said() } }
    private static func said() { act("seen"); landed = false; back = nil; seen = false }

    /// In a session of its own and with no pipe back, so it outlives this app.
    private static func spawnDetached(_ args: [String], env: [String: String]) -> pid_t? {
        var attr: posix_spawnattr_t?, files: posix_spawn_file_actions_t?
        posix_spawnattr_init(&attr); posix_spawn_file_actions_init(&files)
        defer { posix_spawnattr_destroy(&attr); posix_spawn_file_actions_destroy(&files) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("dev-tools-update.log").path
        posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&files, 1, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&files, 1, 2)
        let argv = args.map { strdup($0) } + [nil], envp = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        return posix_spawn(&pid, args[0], &files, &attr, argv, envp) == 0 ? pid : nil
    }
}
