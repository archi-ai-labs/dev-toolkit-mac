import AppKit
import UserNotifications

/// New versions of the downloaded app. A copy built from source is updated with git and never asks GitHub.
///
/// Once a day the list of releases is fetched from GitHub; nothing about this Mac is sent. A new version is announced once
/// and stays offered in the right-click menu and in Settings › About. Nothing is installed until the user presses Update.
enum Release {
    static let repo = "archi-ai-labs/dev-toolkit-mac"
    private static let checkedKey = "updateCheckedAt", latestKey = "updateLatest", summaryKey = "updateSummary", toldKey = "updateTold"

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
        checkDaily()
        announce()   // found earlier, while notifications were still off
    }

    static func checkDaily() {
        let defaults = UserDefaults.standard
        guard NowClient.bundled, !AppControl.isTestCopy,
              Date().timeIntervalSince1970 - defaults.double(forKey: checkedKey) > 86_400,
              Date().timeIntervalSince(lastTry) > 3_000,   // offline: again in an hour, not at every look at Settings
              let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=30") else { return }
        lastTry = Date()
        URLSession.shared.dataTask(with: url) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let found = ReleaseFeed.latest(in: data)
            DispatchQueue.main.async {
                defaults.set(Date().timeIntervalSince1970, forKey: checkedKey)
                guard let found else { return }
                defaults.set(found.version, forKey: latestKey)
                defaults.set(found.summary, forKey: summaryKey)
                announce()
                onChange()
            }
        }.resume()
    }

    // MARK: Telling

    static let category = "update", updateAction = "update.now"

    /// One notification for each version. Never asks for the permission: without it, the menu and Settings show the version.
    private static func announce() {
        guard let v = update, UserDefaults.standard.string(forKey: toldKey) != v else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized else { return }
            DispatchQueue.main.async {
                guard UserDefaults.standard.string(forKey: toldKey) != v else { return }
                UserDefaults.standard.set(v, forKey: toldKey)
                center.setNotificationCategories([UNNotificationCategory(identifier: category, actions: [
                    UNNotificationAction(identifier: updateAction, title: L("Update", "Cập nhật"), options: [.foreground]),
                    UNNotificationAction(identifier: "update.later", title: L("Later", "Để sau")),
                ], intentIdentifiers: [])])
                let c = UNMutableNotificationContent()
                c.title = L("Dev Buddy \(v) is out", "Đã có Dev Buddy \(v)")
                let summary = UserDefaults.standard.dictionary(forKey: summaryKey)?[Lang.current.rawValue] as? String
                c.body = summary ?? L("You have \(current).", "Máy này đang dùng \(current).")
                c.categoryIdentifier = category
                center.add(UNNotificationRequest(identifier: "update-\(v)", content: c, trigger: nil))
            }
        }
    }

    // MARK: Installing

    /// Runs on the main thread when there is something new to draw: a version was found, or an update failed.
    static var onChange: () -> Void = {}
    private(set) static var installing = false
    /// Why the last try failed: "network", "check" (checksum or signature), "folder" (no right to write there) or "other".
    private(set) static var problem: String?

    /// Runs the same installer as the first install, from inside this app. It downloads and checks before it touches
    /// anything, then closes this app, replaces it and opens the new one: on success this process never hears back.
    static func install(failed: @escaping () -> Void) {
        guard !installing else { return }
        problem = nil
        var env = ProcessInfo.processInfo.environment
        if !NowClient.inTemporaryPlace { env["DEVTOOLS_APP"] = Bundle.main.bundlePath }
        guard let script = Bundle.main.path(forResource: "get", ofType: "sh"),
              let pid = spawnDetached(["/bin/zsh", script], env: env) else { problem = "other"; return failed() }
        installing = true
        DispatchQueue.global(qos: .utility).async {
            var status: Int32 = 0
            while waitpid(pid, &status, 0) == -1, errno == EINTR {}
            let code = status & 0x7f == 0 ? (status >> 8) & 0xff : -1
            DispatchQueue.main.async {
                installing = false
                problem = switch code { case 3: "network"; case 4: "check"; case 5: "folder"; default: "other" }
                failed()
            }
        }
    }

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
