import AppKit
import ServiceManagement
import UserNotifications
import WebKit

/// Settings › General: the permissions Dev Buddy needs, the NOW server's switch,
/// Open at Login, Quit, and "Turn off completely".
///
/// Quitting only closes the menu bar app: the NOW server (KeepAlive) and the Mac Health readings belong to launchd and
/// carry on, because other tools use NOW's port. Turning off stops those too and keeps them off across a restart of the
/// Mac, until Dev Buddy is opened again (`resume`).
enum AppControl {
    /// What "Turn off completely" switched off, so the next launch puts back exactly that. Absent when nothing is off.
    private static let offKey = "turnedOffServices"
    private static let loginMark = "login"
    private static let setupSeenKey = "setupShown"
    private static var services: [String] { [NowClient.serviceLabel, HealthCLI.label] }
    private static var domain: String { "gui/\(getuid())" }

    /// `--probe-missing` next to `--probe-tab set`: draw the page as on a Mac that has granted nothing yet.
    private static let probeMissing = CommandLine.arguments.contains("--probe-missing")
    static var isTestCopy: Bool {
        CommandLine.arguments.contains { $0 == "--selftest" || $0.hasPrefix("--probe-") }
    }

    // MARK: Launch

    /// True when someone opened the app (Spotlight, Finder, `open`), false when macOS started it at login or it was run
    /// as a bare binary. Only meaningful inside applicationDidFinishLaunching.
    static func openedByPerson() -> Bool {
        guard !isTestCopy, let e = NSAppleEventManager.shared().currentAppleEvent,
              e.eventID == AEEventID(kAEOpenApplication) else { return false }
        return e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue != OSType(keyAELaunchedAsLogInItem)
    }

    /// Undoes `turnOff`. Runs before the NOW server is asked for: a disabled launchd job cannot be started.
    static func resume(then done: @escaping () -> Void) {
        guard !isTestCopy, let off = UserDefaults.standard.stringArray(forKey: offKey) else { return done() }
        DispatchQueue.global(qos: .userInitiated).async {
            for label in off where services.contains(label) {
                launchctl(["enable", "\(domain)/\(label)"])
                launchctl(["bootstrap", domain, plist(label)])
            }
            DispatchQueue.main.async {
                if off.contains(loginMark) { try? SMAppService.mainApp.register() }
                UserDefaults.standard.removeObject(forKey: offKey)
                done()
            }
        }
    }

    // MARK: Turning off

    /// Stops and disables the background services, takes the app out of the login items, then quits.
    /// `failed` runs instead when a service is still there afterwards; what was switched off stays noted.
    /// `removing`: also takes the services, the mac-health command and the app itself away (see `remove`).
    static func turnOff(removing: Bool = false, failed: @escaping () -> Void) {
        let login = SMAppService.mainApp.status == .enabled
        DispatchQueue.global(qos: .userInitiated).async {
            let running = services.filter(isLoaded)
            // Noted first: if the app dies halfway, the next launch still turns everything back on.
            let earlier = UserDefaults.standard.stringArray(forKey: offKey) ?? []
            UserDefaults.standard.set(Array(Set(earlier + running + (login ? [loginMark] : []))), forKey: offKey)
            for label in running {
                launchctl(["disable", "\(domain)/\(label)"])
                launchctl(["bootout", "\(domain)/\(label)"])
            }
            var left = running
            for _ in 0..<32 {   // bootout returns before launchd has let go
                left = left.filter(isLoaded)
                if left.isEmpty { break }
                usleep(250_000)
            }
            let stopped = left.isEmpty
            DispatchQueue.main.async {
                guard stopped else { return failed() }
                if login { try? SMAppService.mainApp.unregister() }
                if removing { return remove(failed: failed) }
                (NSApp.delegate as? AppDelegate)?.quitting = .off
                NSApp.terminate(nil)
            }
        }
    }

    /// After everything stopped. Data, API keys and the Vault stay, so a new install picks up where this one left off;
    /// Settings › About lists where they are. The app goes to the Trash.
    private static func remove(failed: @escaping () -> Void) {
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, error in
            DispatchQueue.main.async {
                guard error == nil else { return failed() }
                for label in services {
                    try? FileManager.default.removeItem(atPath: plist(label))
                    launchctl(["enable", "\(domain)/\(label)"])   // no "off" note left behind for a later install
                }
                if let text = try? String(contentsOf: HealthCLI.commandURL, encoding: .utf8), text.contains("part of Dev Tools") {
                    try? FileManager.default.removeItem(at: HealthCLI.commandURL)
                }
                try? FileManager.default.removeItem(at: HealthCLI.launcherURL.deletingLastPathComponent())
                UserDefaults.standard.removeObject(forKey: offKey)
                UserDefaults.standard.removeObject(forKey: setupSeenKey)
                exec("/usr/bin/tccutil", ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "local.devtools.menubar"])
                exec("/usr/bin/tccutil", ["reset", "ScreenCapture", Bundle.main.bundleIdentifier ?? "local.devtools.menubar"])
                (NSApp.delegate as? AppDelegate)?.quitting = .off
                NSApp.terminate(nil)
            }
        }
    }

    private static func plist(_ label: String) -> String { NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist" }
    private static func isLoaded(_ label: String) -> Bool { launchctl(["print", "\(domain)/\(label)"]) == 0 }

    @discardableResult
    private static func launchctl(_ args: [String]) -> Int32 { exec("/bin/launchctl", args) }
    @discardableResult
    static func exec(_ path: String, _ args: [String], env: [String: String] = [:]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    // MARK: NOW server (port 4400)

    /// launchd holds the answer, not a copy here: on = its agent is installed and not disabled. A new install writes the
    /// agent disabled (`install-service --off`), so nothing listens until someone turns it on.
    private(set) static var serverOn = false
    /// Why the last switch-on was refused: "node" (Node.js missing or older than 18.10) or "move" (the app is not in
    /// Applications yet). Kept until the next try, so every page that offers the switch can say it.
    private(set) static var serverProblem: String?
    private static func findProblem() -> String? {
        if NowClient.bundled, NowClient.inTemporaryPlace { return "move" }
        // The same PATH launchd gives the server, so both find the same Node.
        let path = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return exec(NowClient.root + "/bin/now-dash-service", ["--check"], env: ["PATH": path]) == 0 ? nil : "node"
    }
    private static func readServer() -> Bool {
        guard FileManager.default.fileExists(atPath: plist(NowClient.serviceLabel)) else { return false }
        let list = HealthCollect.run("/bin/launchctl", ["print-disabled", domain]).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return !list.contains("\"\(NowClient.serviceLabel)\" => disabled")
    }
    static func refreshServer(_ done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let on = readServer()
            DispatchQueue.main.async { serverOn = on; done() }
        }
    }
    /// Turning on returns once the server answers (or gave up); turning off once launchd has let go of it.
    /// `done(false)` when it did not end up as asked.
    static func setServer(_ on: Bool, _ done: @escaping (Bool) -> Void) {
        let target = "\(domain)/\(NowClient.serviceLabel)"
        func finish() { refreshServer { NowClient.ping { up in done(up == on && serverOn == on) } } }
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = on ? findProblem() : nil
            DispatchQueue.main.async { serverProblem = problem }
            if problem != nil { return DispatchQueue.main.async { done(false) } }
            launchctl([on ? "enable" : "disable", target])
            if on { DispatchQueue.main.async { NowClient.ensureServer(then: finish) }; return }
            launchctl(["bootout", target])
            for _ in 0..<32 where isLoaded(NowClient.serviceLabel) { usleep(250_000) }
            DispatchQueue.main.async(execute: finish)
        }
    }

    // MARK: State and permissions

    /// Permissions still to grant, for the badge on the gear and in the right-click menu. Notifications count only while
    /// at least one kind is switched on.
    private(set) static var missing = 0

    /// Everything Dev Buddy has put on this Mac, for Settings › About: id → path, only what is there now.
    private static var parts: [String: String] {
        let home = NSHomeDirectory()
        return ["app": Bundle.main.bundlePath, "server": NowClient.agentPath, "health": HealthCLI.agentURL.path,
                "command": HealthCLI.commandURL.path, "data": HealthStore.directory.path, "nowData": home + "/.now-dashboard",
                "log": HealthCLI.logPath].filter { FileManager.default.fileExists(atPath: $0.value) }
    }
    static func reveal(_ id: String) {
        guard let path = parts[id] else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// `notifications`: "on" | "ask" (never asked) | "off" (declined). `login`: "on" | "off" | "approve" (macOS waits for
    /// the switch in System Settings).
    static func snapshot(_ done: @escaping ([String: Any]) -> Void) {
        Release.checkDaily()
        Permissions.refresh {
                let login = switch SMAppService.mainApp.status {
                case .enabled: "on"
                case .requiresApproval: "approve"
                default: "off"
                }
                let accessibility = !probeMissing && Permissions.granted(.accessibility)
                let notifications = probeMissing ? "ask" : Permissions.state(.notifications).rawValue
                var notices = Dictionary(uniqueKeysWithValues: NoticeKind.allCases.map { ($0.rawValue, $0.chosen()) })
                notices["all"] = NoticeKind.all()
                missing = probeMissing ? 2 : Permissions.missing
                var about: [String: Any] = ["version": Release.current, "commit": Release.commit, "built": Release.built, "packaged": NowClient.bundled, "parts": parts]
                if let v = Release.update { about["update"] = v }
                about["upd"] = Release.page
                about["updating"] = Release.installing
                about["checked"] = Release.checked
                if let p = Release.problem { about["updateProblem"] = p }
                if let p = serverProblem { about["problem"] = p }
                done(about.merging(["accessibility": accessibility, "notifications": notifications, "login": login, "missing": missing,
                      "notices": notices, "effects": EaseChoice.load().rawValue, "server": !probeMissing && serverOn, "port": AppSettings.gatewayPort,
                      "cast": SavedCharacter.page, "castAgents": MainActor.assumeIsolated { AgentApp.changes(.characters) }, "pet": MainActor.assumeIsolated { PointerPet.shared.page }, "buddy": BuddySettings.on, "buddyAgent": BuddySettings.agent, "buddyPicks": "\(BuddySettings.look.character) \(BuddySettings.look.tint) \(BuddySettings.provider)", "buddyExtras": BuddyCatalog.extras(), "screen": !probeMissing && Permissions.granted(.screen),
                      "healthReadings": FileManager.default.fileExists(atPath: HealthCLI.agentURL.path),
                      "perms": Permissions.page(), "lockedKeys": Permissions.lockedKeys.count]) { $1 })
        }
    }

    /// Returns an error text, nil when it worked.
    static func setLogin(_ on: Bool) -> String? {
        let service = SMAppService.mainApp
        if on, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return nil }
        do { if on { try service.register() } else { try service.unregister() } } catch { return error.localizedDescription }
        if on, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        return nil
    }
}

/// Page → app for Settings › General: `{read}`, `{grant: PermKind | "keys"}` (Tools/Permissions.swift), `{login: Bool}`,
/// `{notify: "waiting" | "health", on: Bool}`, `{server: Bool}`, `{quit: true}`, `{off: true}`,
/// `{pet: Bool}`, `{petKind: id}`, `{petSounds | petYields: Bool}`, `{petHear: true}` (PointerPet.swift), `{buddy: Bool}` and `{buddyAgent: Bool}` (Settings › Experimental), `{buddyInfo: Bool}`, `{buddyItems: [id]}`, `{buddyStyle: id}`, `{buddySize: id}`, `{buddyNews: Bool}`, `{buddyTopics: [id]}`, `{buddyTheme: id}`, `{buddyKnowsMac | buddyChanges | buddyKeepChat: Bool}`, `{buddyInstructions: String}`, `{buddyPresets: [String]}`, `{buddyPresetsReset: true}`, `{buddyForget | buddyRemember: String}`, `{looks: true}`, `{buddyLook: character, tint: Int}` and `{buddyModel: id}` (answer with BuddyCatalog.page), `{remove: true}`, `{show: part id}`, `{open: "source" | "node"}`, `{upd: "check" | "get" | "install" | "force" | "later" | "cancel" | "seen"}` (Tools/Release.swift). `{memory: true}` and
/// `{part: "panel" | "health", on: Bool}` (Settings › Usage) answer with the memory of each part instead. `{use: true}` and
/// `{tiles: true, faces?: look, weather?: true}` answer the Overview's own tiles (OwnTiles.swift), `{menubar: true, dark: Bool, set? | icon? | look?, part?: id, style?: id}` answers Personal › Menu bar. Every other reply is the fresh snapshot, plus `error` when something failed.
final class AppControlBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onStart: () -> Void = {}
    var onNotice: (NoticeKind?, Bool) -> Void = { _, _ in }
    var onNoticeOpen: (NoticeLog.Entry) -> Void = { _ in }
    var onServer: (Bool, @escaping (Bool) -> Void) -> Void = { $1(false) }
    var onBuddy: (Bool) -> Void = { _ in }
    var onBuddyAgent: (Bool) -> Void = { _ in }
    var onBuddyInfo: (Bool) -> Void = { _ in }
    var onBuddyItems: ([InfoItem]) -> Void = { _ in }
    var onBuddyWait: (Set<InfoItem>) -> Void = { _ in }
    var onBuddyStyle: (InfoStyle) -> Void = { _ in }
    var onBuddyDraw: (InfoDraw) -> Void = { _ in }
    var onBuddySize: (BuddySize) -> Void = { _ in }
    var onBuddyNews: (Bool) -> Void = { _ in }
    var onBuddyTopics: (Set<NewsTopic>) -> Void = { _ in }
    var onBuddyLook: (BuddyLook) -> Void = { _ in }
    var onBuddyModel: (String) -> Bool = { _ in false }
    /// `{buddyAI: act, id}` from a row of Settings › Experimental › AI.
    var onBuddyAI: (String, String) -> Bool = { _, _ in false }
    /// The look, what the chat knows and keeps, and the questions at hand: `BuddyController.set(mind:)` reads the keys.
    var onBuddyMind: ([String: Any]) -> Void = { _ in }
    /// The buddy's weather, for the Overview; nil while the buddy is off. `onWeather` switches it on.
    var outside: () -> BuddyOutside? = { nil }
    var onWeather: () -> Void = {}
    /// How much is drawn while the Mac is in trouble; nil turns everything back on for this time (Tools/EaseBridge.swift).
    var onEase: (EaseChoice?) -> Void = { _ in }
    var onMenuBar: ([String: Any]) -> [String: Any] = { _ in [:] }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        if body["use"] != nil { return OwnTiles.use { replyHandler($0, nil) } }
        if body["menubar"] != nil { return replyHandler(onMenuBar(body), nil) }
        if body["tiles"] != nil {
            if body["weather"] as? Bool == true { onWeather() }
            return OwnTiles.page(faces: body["faces"] as? String, outside: outside()) { replyHandler($0, nil) }
        }
        func reply(error: String? = nil) {
            AppControl.snapshot { s in
                var s = s
                if let error { s["error"] = error }
                replyHandler(s, nil)
            }
        }
        func replyMemory() {
            let keep = AppDelegate.keepPanel, minutes = AppDelegate.keepPanelMinutes, resting = AppDelegate.restingMB
            DispatchQueue.global(qos: .userInitiated).async {
                var out: [String: Any] = ["mb": AppMemory.read().mapValues { Double($0) / 1_048_576 }, "keepPanel": keep,
                                          "keepMinutes": minutes]
                if let resting { out["resting"] = resting }
                out["health"] = FileManager.default.fileExists(atPath: HealthCLI.agentURL.path)
                out["healthEvery"] = HealthStore.loadThresholds().intervalMinutes
                DispatchQueue.main.async { replyHandler(out, nil) }
            }
        }
        if body["memory"] != nil { return replyMemory() }
        if let part = body["part"] as? String, let on = body["on"] as? Bool {
            if part == "panel" { AppDelegate.keepPanel = on }
            guard part == "health" else { return replyMemory() }
            DispatchQueue.global(qos: .userInitiated).async {
                if on { _ = HealthCLI.install(); DispatchQueue.main.async { HealthBridge.askNotifications() } } else { _ = HealthCLI.uninstall() }
                DispatchQueue.main.async { replyMemory() }
            }
            return
        }
        if body["quit"] != nil { replyHandler([:] as [String: Any], nil); (NSApp.delegate as? AppDelegate)?.quitting = .settings; NSApp.terminate(nil); return }
        if body["off"] != nil { AppControl.turnOff { reply(error: "off") }; return }
        if body["remove"] != nil { AppControl.turnOff(removing: true) { reply(error: "off") }; return }
        if let id = body["show"] as? String { AppControl.reveal(id); return reply() }
        if let site = body["open"] as? String {
            if site == "privacy" || site == "localNetwork" { Permissions.openPrivacy(localNetwork: site == "localNetwork"); return reply() }
            let pages = ["source": "https://github.com/\(Release.repo)", "node": "https://nodejs.org/en/download"]
            if let url = pages[site].flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
            return reply()
        }
        if let act = body["upd"] as? String { Release.act(act); return act == "seen" ? replyHandler([:] as [String: Any], nil) : reply() }
        if let on = body["server"] as? Bool { return onServer(on) { reply(error: $0 ? nil : AppControl.serverProblem ?? "server") } }
        if let kind = body["notify"] as? String, let on = body["on"] as? Bool {
            guard kind == "all" || NoticeKind(rawValue: kind) != nil else { return reply() }
            onNotice(NoticeKind(rawValue: kind), on)
            // Switching one on is the moment to ask macOS, if it was never asked. Declined earlier: the row above says so.
            guard on else { return reply() }
            reply()
            return MainActor.assumeIsolated { PermissionCard.shared.need(.notices) { _ in } }
        }
        if body["noticeList"] != nil {
            let kinds = NoticeLog.rows(NoticeLog.shared.entries()).map { r -> [String: Any] in
                ["at": r.entry.at * 1000, "id": r.entry.id, "kind": Notice.kind(id: r.entry.id, category: r.entry.category),
                 "title": r.entry.title, "detail": r.entry.detail, "count": r.count]
            }
            return replyHandler(["rows": kinds], nil)
        }
        if let id = body["noticeOpen"] as? String, let at = body["at"] as? Double {
            if let e = NoticeLog.shared.entries().last(where: { $0.id == id && abs($0.at * 1000 - at) < 1 }) { onNoticeOpen(e) }
            return replyHandler([:] as [String: Any], nil)
        }
        if body["noticeClear"] != nil { NoticeLog.shared.clear(); return replyHandler(["rows": [Any]()], nil) }
        if SavedCharacter.take(body) { return reply() }
        if let id = body["agentUndo"] as? String { AgentApp.undo(id); return reply() }
        if let on = body["pet"] as? Bool { if !AppControl.isTestCopy { MainActor.assumeIsolated { PointerPet.shared.set(on: on) } }; return reply() }
        if MainActor.assumeIsolated({ PointerPet.shared.take(body) }) { return reply() }
        if body["effectsBack"] != nil { onEase(nil); return reply() }
        if let c = (body["effects"] as? String).flatMap(EaseChoice.init) { onEase(c); return reply() }
        if let on = body["buddy"] as? Bool { onBuddy(on); return reply() }
        if let on = body["buddyAgent"] as? Bool { onBuddyAgent(on); return reply() }
        if let on = body["buddyInfo"] as? Bool { onBuddyInfo(on); return reply() }
        if let names = body["buddyItems"] as? [String] { let items = InfoItem.read(names); if !items.isEmpty { onBuddyItems(items) }; return reply() }
        if let names = body["buddyWait"] as? [String] { onBuddyWait(Set(names.compactMap(InfoItem.init))); return reply() }
        if let style = (body["buddyStyle"] as? String).flatMap(InfoStyle.init) { onBuddyStyle(style); return reply() }
        if let draw = (body["buddyDraw"] as? String).flatMap(InfoDraw.init) { onBuddyDraw(draw); return reply() }
        if let size = (body["buddySize"] as? String).flatMap(BuddySize.init) { onBuddySize(size); return reply() }
        if let on = body["buddyNews"] as? Bool { onBuddyNews(on); return reply() }
        if !Set(body.keys).isDisjoint(with: BuddyController.mindKeys) { onBuddyMind(body); return reply() }
        if let names = body["buddyTopics"] as? [String] { onBuddyTopics(NewsTopic.read(names)); return reply() }
        if body["looks"] != nil { Task { await LocalAI.shared.checkAll(); replyHandler(BuddyCatalog.page(), nil) }; return }
        if let who = (body["buddyLook"] as? String).flatMap(BuddyCharacter.init), let tint = body["tint"] as? Int, BuddyArt.tints.contains(tint) {
            onBuddyLook(BuddyLook(character: who, tint: tint))
            return replyHandler(BuddyCatalog.page(), nil)
        }
        if let act = body["buddyAI"] as? String, let id = body["id"] as? String {
            let done = onBuddyAI(act, id)
            return replyHandler(BuddyCatalog.page().merging(["busy": !done]) { $1 }, nil)
        }
        if body["aiCheck"] != nil { Task { await ToolCheck.run(); replyHandler(BuddyCatalog.page(), nil) }; return }
        if let pick = body["buddyModel"] as? String {
            let done = onBuddyModel(pick)
            return replyHandler(BuddyCatalog.page().merging(["busy": !done]) { $1 }, nil)
        }
        if let on = body["login"] as? Bool { return reply(error: AppControl.setLogin(on)) }
        if let start = body["start"] as? [String: Any] { FirstRun.take(start); onStart(); return reply() }
        // Every "Grant…" button of every page lands here, and goes to the one place that asks.
        if body["grant"] as? String == "keys" { Permissions.unlockKeys(); return reply() }
        if let kind = (body["grant"] as? String).flatMap(PermKind.init) {
            if Permissions.how(kind) == .stale { return Permissions.startOver { reply() } }
            return PermissionCard.shared.grant(kind) { reply() }
        }
        reply()
    }
}
