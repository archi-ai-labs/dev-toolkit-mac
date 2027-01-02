// Dev Buddy menu bar app: shows index.html in a popover under a menu bar icon, plus the NOW tab and Claude quota.
// No browser needed. Global hotkey: Control+Option+T.
// Also shows CPU/RAM next to the icon (merged from MiniStats), a System tab in the panel (CPU, memory,
// network, disk) and a CPU/RAM dashboard on right-click.
import AppKit
import SystemConfiguration
import WebKit
import Carbon.HIToolbox
import ServiceManagement
import UserNotifications

final class ClipBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let pb = NSPasteboard.general
        if let body = m.body as? [String: Any], let text = body["write"] as? String {
            pb.clearContents(); pb.setString(text, forType: .string); replyHandler(true, nil)
        } else {
            replyHandler(pb.string(forType: .string) ?? "", nil)
        }
    }
}

/// Page → app messages from the AI tabs: {open: "overview" | "sessions"} → show that screen of the NOW view if the
/// server answers (replies whether it did), "close" → hide it, "restart" → restart the server, then reply whether it
/// answers. Each AI tab is a screen of the NOW page shown in place, never a link out to the full dashboard.
final class NowBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onOpen: (String, @escaping (Bool) -> Void) -> Void = { $1(false) }
    var onClose: () -> Void = {}
    static let views: Set<String> = ["overview", "sessions"]
    private static func relay(_ url: URL, _ method: String, body: Any?, timeout: Double, _ replyHandler: @escaping (Any?, String?) -> Void) {
        NowClient.send(url, method, body: body, timeout: timeout) { data, _ in
            let obj: Any = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? ["down": true]
            DispatchQueue.main.async { replyHandler(obj, nil) }
        }
    }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        if let d = m.body as? [String: Any] {
            if let view = d["open"] as? String {
                guard Self.views.contains(view) else { return replyHandler(nil, "unknown view") }
                return onOpen(view) { replyHandler($0, nil) }
            }
            // file:// cannot call the port. Only /api/ai, so the page cannot aim this at another host.
            if (d["aiVault"] as? Bool) == true {
                let provider = d["provider"] as? String ?? ""
                let name = d["name"] as? String ?? ""
                AiVaultPush.push(provider: provider, name: name) { ok in
                    replyHandler(ok ? ["ok": true] : ["error": "vault"], nil)
                }
                return
            }
            // Voice: the same relay, for /api/tts and its few routes only.
            if (d["tts"] as? Bool) == true {
                let method = (d["method"] as? String) ?? "GET"
                let path = (d["path"] as? String) ?? "/api/tts"
                guard ["GET", "POST"].contains(method),
                      path.range(of: "^/api/tts(/(install|cancel|remove|voices|voice))?$", options: .regularExpression) != nil,
                      let url = URL(string: NowClient.base + path) else {
                    return replyHandler(["down": true], nil)
                }
                return Self.relay(url, method, body: d["body"], timeout: 20, replyHandler)
            }
            // The Settings test sentence: played by the app, so the page needs no audio of its own.
            if let text = d["say"] as? String {
                let voice = d["voice"] as? String
                let kitOnly = (d["kitOnly"] as? Bool) ?? false
                Task { @MainActor in
                    NowSpeaker.shared.speak(String(text.prefix(1000)), owner: "settings", voice: voice, language: "vi", kitOnly: kitOnly) { r in
                        switch r {
                        case .success(let via): replyHandler(["ok": true, "via": via.rawValue], nil)
                        case .failure(let f): replyHandler(["error": f.message], nil)
                        }
                    }
                }
                return
            }
            if (d["ai"] as? Bool) == true {
                let method = (d["method"] as? String) ?? "GET"
                let path = (d["path"] as? String) ?? "/api/ai"
                guard ["GET", "POST", "DELETE"].contains(method),
                      path.range(of: "^/api/ai(/[A-Za-z0-9._~%-]+)*$", options: .regularExpression) != nil,
                      let url = URL(string: NowClient.base + path) else {
                    return replyHandler(["down": true], nil)
                }
                return Self.relay(url, method, body: d["body"], timeout: 5, replyHandler)
            }
        }
        switch m.body as? String {
        case "open": onOpen("overview") { replyHandler($0, nil) }
        case "close": onClose(); replyHandler(true, nil)
        case "restart": NowClient.restartServer { NowClient.ping { replyHandler($0, nil) } }
        case "ai":
            // The page is a file:// document, so it cannot fetch the port itself (no CORS, and a
            // wildcard would let any site spend the key). The app asks localhost and returns the JSON.
            var req = URLRequest(url: URL(string: "\(NowClient.base)/api/ai")!)
            req.timeoutInterval = 3
            URLSession.shared.dataTask(with: req) { data, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                let obj: Any = (code == 200 ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) } : nil) ?? ["down": true]
                DispatchQueue.main.async { replyHandler(obj, nil) }
            }.resume()
        default: replyHandler(nil, "unknown message")
        }
    }
}

/// The page names a Vault item. This process reads the Keychain once per name, keeps the value
/// in memory, and posts it to NOW. The reply never contains the secret. A later read of the
/// same name does not ask again: choosing the name was the confirmation, and VaultMemory
/// holds the value for this run.
enum AiVaultPush {
    static func push(provider: String, name: String, done: @escaping @MainActor (Bool) -> Void) {
        let idOk = provider.range(of: "^[a-z][a-z0-9-]{0,31}$", options: .regularExpression) != nil
        let nameOk = name.isEmpty || VaultName.isValid(name)
        guard idOk, nameOk else { DispatchQueue.main.async { done(false) }; return }
        if provider == AiProxyAPI.claudeProvider { VaultKeyChoice.save(name.isEmpty ? nil : name, for: .haiku) }
        if provider == AiProxyAPI.openRouterProvider { VaultKeyChoice.save(name.isEmpty ? nil : name, for: .openrouter) }
        if name.isEmpty {
            send(method: "DELETE", path: "/api/ai/keys/\(provider)", body: nil, done: done)
            return
        }
        VaultMemory.secret(name) { value in
            guard let value else { done(false); return }
            send(method: "POST", path: "/api/ai/keys", body: ["provider": provider, "apiKey": value], done: done)
        }
    }

    /// Clip picked a name. Store it on the node so the next launch uses the same item.
    /// Launch itself does not call this, so an implicit match is not written until someone chooses it.
    static func remember(provider: String, name: String) {
        let enc = provider.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? provider
        send(method: "POST", path: "/api/ai/nodes/\(enc)", body: ["vault": name]) { _ in }
    }

    /// Once, after the Vault list is in memory, for keys NOW does not hold yet. A stored name wins. An empty name means
    /// the environment variable. No name at all uses the Vault item that matches the
    /// variable, when that item exists.
    /// `quiet` (at launch, when the server restarts): keys that would need Touch ID or the Keychain dialog are not read
    /// but listed in `Permissions.lockedKeys`, so Settings › Permissions can offer one "Unlock…" click for them.
    static func pushSaved(quiet: Bool = true) {
        var req = URLRequest(url: URL(string: "\(NowClient.base)/api/ai")!)
        req.timeoutInterval = 3
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let providers = json["providers"] as? [[String: Any]] else { return }
            let known = Set(VaultStore.catalogSnapshot().map(\.name))
            var pairs: [(String, String)] = []
            for item in providers {
                guard (item["mode"] as? String) == "key", let id = item["id"] as? String else { continue }
                // NOW outlives an app rebuild and still holds this key: reading it again would only
                // bring up the Keychain dialog for the new build.
                if (item["keyFrom"] as? String) == "memory" { continue }
                let stored = item["vault"] as? String
                if stored == "" { continue }
                if let stored, !stored.isEmpty { pairs.append((id, stored)); continue }
                if let envName = item["apiKeyEnv"] as? String, known.contains(envName) {
                    pairs.append((id, envName))
                }
            }
            DispatchQueue.main.async { step(pairs, 0, quiet: quiet) }
        }.resume()
    }

    private static func step(_ pairs: [(String, String)], _ index: Int, quiet: Bool) {
        guard index < pairs.count else { return }
        let (id, name) = pairs[index]
        guard quiet else {
            push(provider: id, name: name) { ok in
                if ok { Permissions.lockedKeys.remove(name) }
                step(pairs, index + 1, quiet: quiet)
            }
            return
        }
        VaultMemory.quietSecret(name) { value in
            guard value != nil else {
                // A stale name (item gone or empty) is not locked, only missing.
                if VaultStore.catalogSnapshot().contains(where: { $0.name == name }) { Permissions.lockedKeys.insert(name) }
                step(pairs, index + 1, quiet: quiet); return
            }
            Permissions.lockedKeys.remove(name)
            push(provider: id, name: name) { _ in step(pairs, index + 1, quiet: quiet) }
        }
    }

    private static func send(method: String, path: String, body: [String: String]?, done: @escaping @MainActor (Bool) -> Void) {
        guard let url = URL(string: NowClient.base + path) else { DispatchQueue.main.async { done(false) }; return }
        NowClient.send(url, method, body: body, timeout: 5) { data, status in
            let ok = (200...299).contains(status)
            DispatchQueue.main.async { done(ok && data != nil) }
        }
    }
}

/// Page → app: a shortcut edit from Settings. Body is `{id, keyCode, mods, code, label, symbol}` or `{reset: id}`.
/// Replies `{ok, reason?, hotkeys}`.
final class PrefsBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onHotkey: ([String: Any]) -> [String: Any] = { _ in ["ok": false, "reason": "bad"] }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        replyHandler(onHotkey(body), nil)
    }
}

/// Page → app for Settings › Usage and the popover's tab trail.
/// `{tab}` and `{palette}` (no reply needed), `{summary: days}` → numbers for the dashboard, `{export: true}` → writes a CSV to
/// Downloads and shows it in Finder, `{clear: true}` → deletes the log. The raw log never crosses into the page.
final class UsageBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onTab: (String) -> Void = { _ in }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        if body["palette"] != nil {   // ⌘K, pressed on the page
            UsageLog.shared.log("hotkey.palette")
            return replyHandler(["ok": true], nil)
        }
        if let tab = body["tab"] as? String {
            MainActor.assumeIsolated { onTab(tab) }
            return replyHandler(["ok": true], nil)
        }
        if body["clear"] != nil {
            UsageLog.shared.clear()
            return replyHandler(["ok": true], nil)
        }
        if body["export"] != nil {
            DispatchQueue.global(qos: .userInitiated).async {
                let csv = UsageLog.shared.csv()
                let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd-HHmm"
                let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("dev-tools-usage-\(fmt.string(from: Date())).csv")
                let ok = (try? csv.write(to: url, atomically: true, encoding: .utf8)) != nil
                DispatchQueue.main.async {
                    if ok { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    replyHandler(ok ? ["ok": true, "file": url.lastPathComponent] : ["ok": false], nil)
                }
            }
            return
        }
        let days = min(max(body["summary"] as? Int ?? 30, 1), 3650)
        DispatchQueue.global(qos: .userInitiated).async {
            let end = Date()
            let since = Calendar.current.date(byAdding: .day, value: -(days - 1), to: Calendar.current.startOfDay(for: end)) ?? end
            let events = UsageLog.shared.events(since: since)
            var summary = UsageSummary.make(events, days: days, end: end)
            summary["since"] = UsageLog.shared.firstEventTime() ?? 0
            DispatchQueue.main.async { replyHandler(summary, nil) }
        }
    }
}

/// Page → app: cổng AI, cổng MCP, theme. Trả lời `{ok, …}`.
final class CfgBridge: NSObject, WKScriptMessageHandlerWithReply {
    var onMessage: ([String: Any]) -> [String: Any] = { _ in ["ok": false] }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "bad") }
        replyHandler(onMessage(body), nil)
    }
}

/// Page → app: `"en"` or `"vi"` from Settings.
final class LangBridge: NSObject, WKScriptMessageHandler {
    var onPick: (Lang) -> Void = { _ in }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        if let l = (m.body as? String).flatMap(Lang.init(rawValue:)) { onPick(l) }
    }
}

/// Page → app messages from the System tab.
final class SysBridge: NSObject, WKScriptMessageHandler {
    var onOpen: () -> Void = {}
    var onPublicIP: () -> Void = {}
    var onTerminal: () -> Void = {}
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        switch m.body as? String {
        case "activityMonitor": onOpen()
        case "publicIP": onPublicIP()
        case "terminal": onTerminal()
        default: break
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, WKNavigationDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    let selfTest = CommandLine.arguments.contains("--selftest")
    var item: NSStatusItem!
    var popover = NSPopover()   // a new one after each sleep: a closed popover keeps 10 MB or more of its last picture
    var web: PanelWebView!
    var hotKey: EventHotKeyRef?
    let clip = ClipBridge()
    let clipController = ClipController()   // ⌘⇧V clipboard stack + ⌃⇧T T translate (Clip/)
    let buddy = BuddyController()           // the experimental floating character (Buddy/), off by default
    let sys = SysBridge()
    let nowBridge = NowBridge()
    let twoMacsBridge = TwoMacsBridge()
    let portsBridge = PortsBridge()
    let youtubeBridge = YouTubeBridge()
    let langBridge = LangBridge()
    let cfgBridge = CfgBridge()
    let prefsBridge = PrefsBridge()
    var ucc: WKUserContentController!
    var nowUcc = WKUserContentController()

    /// Off by default: a macOS notification when a Claude session finishes its turn and waits for you.
    /// Switched in Personal › Notifications, and on the Phiên page (`now://notify?on=1|0`).
    var notifyWaiting: Bool { NoticeKind.waiting.on() }
    /// Sessions that were already waiting when the app started (or when the switch went on) do not ring.
    var waitRing = WaitRing()

    /// Claude quota from the NOW server, polled every 30 s (the server's own scan rhythm; asking more often
    /// only returns the same numbers). Personal › Menu bar says whether the item shows it.
    var nowBadge = NowBadge()
    var nowTimer: Timer?
    /// The NOW tab: now/public/popover.html in its own web view, laid over the content area right of the rail.
    /// Created on first use, emptied (about:blank) whenever it is hidden so nothing polls while unseen.
    var nowWeb: WKWebView?
    /// The Habits tab (Habits/HabitTab.swift): the habit screens over the content area, beside the rail and the column.
    lazy var habitTab = HabitTab()
    let habitViewBridge = HabitViewBridge()
    let habitTodayBridge = HabitTodayBridge()
    /// Where the content area starts in the theme in use (Tools/GlassPanel.swift).
    var layout: PanelLayout { .of(theme: AppSettings.load().theme) }
    var wantsGlass: Bool { AppSettings.load().theme == "smoke" }
    /// Height of the page header in index.html (`--hero-h`); the NOW view sits below it.
    static let heroHeight: CGFloat = 52

    // CPU/RAM (Stats/*.swift). Sampled every `statsInterval` (1/2/5 s, Scan Speed menu, default 2 s);
    // the timer runs in .common mode so the dashboard keeps updating while the right-click menu is open.
    static let statsIntervalKey = "statsInterval"
    static let statsIntervals: [TimeInterval] = [1, 2, 5]
    var statsInterval: TimeInterval {
        get { let v = UserDefaults.standard.double(forKey: Self.statsIntervalKey); return Self.statsIntervals.contains(v) ? v : 2 }
        set { UserDefaults.standard.set(newValue, forKey: Self.statsIntervalKey) }
    }
    // Network, Wi-Fi, disk and per-core loads only feed the panel and the right-click menu. While the panel is
    // closed they are read every `closedEvery` seconds instead (0 = every refresh, -1 = not at all; default 10 s),
    // and read fresh the moment the panel or the menu opens.
    static let closedEveryKey = "closedNetDiskEvery"
    static let closedChoices: [(TimeInterval, () -> String)] = [(0, { L("Every Refresh", "Mỗi lần làm mới") }), (10, { L("Every 10 s", "Mỗi 10 giây") }),
                                                                 (30, { L("Every 30 s", "Mỗi 30 giây") }), (-1, { L("Only When Open", "Chỉ khi mở bảng") })]
    var closedEvery: TimeInterval {
        get { (UserDefaults.standard.object(forKey: Self.closedEveryKey) as? Double).flatMap { v in Self.closedChoices.contains { $0.0 == v } ? v : nil } ?? 10 }
        set { UserDefaults.standard.set(newValue, forKey: Self.closedEveryKey) }
    }
    /// What the item in the menu bar shows, set in Personal › Menu bar.
    var barLook = MenuBarLook.load()
    private var barFace: (key: String, image: NSImage?)?
    var statsTimer: Timer?
    var lastTicks: CPUTicks?
    var cpu: CPUUsage?
    var memory: MemoryInfo?
    var cpuHistory = History(capacity: 60) // 2 minutes at 2 s
    let dashboard = DashboardView()
    /// Draws less while the Mac is in trouble (Stats/EaseOff.swift, Tools/EaseBridge.swift).
    var easing = EaseOff(), easeChoice = EaseChoice.load(), pushedAt = -Double.infinity, nowHeld = false
    // GPU load, temperatures and power (Stats/Sensors.swift): read off the main thread at every tick, panel open or
    // not: about 1% of one core in all, and the charts already have their two minutes when the panel opens.
    lazy var sensors = SensorSampler()
    let sensorQueue = DispatchQueue(label: "devtools.sensors", qos: .utility)
    var sensorsNow: SensorReading?, sensorsAt = -Double.infinity
    var sensorHist: [String: [Double]] = [:], sensorHistAt = -Double.infinity   // the last 60 of each, for the charts

    func sampleSensors(watched: Bool = true) {
        sensorQueue.async { [weak self] in
            guard let self else { return }
            let r = self.sensors.read(watched: watched)
            DispatchQueue.main.async {
                let now = ProcessInfo.processInfo.systemUptime
                self.sensorsNow = r; self.sensorsAt = now
                if now - self.sensorHistAt > self.statsInterval * 0.6 {   // an extra reading when the panel opens is not a step in time
                    if now - self.sensorHistAt > 30 { self.sensorHist = [:] }
                    self.sensorHistAt = now
                    func mean(_ a: [Double]) -> Double? { a.isEmpty ? nil : a.reduce(0, +) / Double(a.count) }
                    for (k, v) in ["e": mean(r.eCores), "p": mean(r.pCores), "gpu": r.gpu, "w": r.watts, "cpuW": r.cpuW, "gpuW": r.gpuW, "aneW": r.aneW, "cpuC": r.chipC,
                                   "ram": self.memory?.usedPercent] {
                        if let v { self.sensorHist[k] = ((self.sensorHist[k] ?? []) + [v]).suffix(60) }
                    }
                }
                self.dashboard.sensors = r
            }
        }
    }

    // Network + disk (Stats/SystemSampler.swift), sampled on the same timer (see closedEvery).
    var net: NetInfo?
    var disk: DiskInfo?
    var smart: String?
    var netAt = -Double.infinity, diskAt = -Double.infinity
    var barShown: StatusImage.Shown?, barShownAt = -Double.infinity
    var lastSampleTime: TimeInterval = 0
    var lastNetBytes: (iface: String, rx: UInt64, tx: UInt64)?
    var lastDiskBytes: (read: UInt64, written: UInt64)?
    var rxRate = 0.0, txRate = 0.0, readRate = 0.0, writeRate = 0.0
    var rxHist: [Double] = [], txHist: [Double] = [], readHist: [Double] = [], writeHist: [Double] = []
    var lastSmartCheck: TimeInterval = -.infinity
    var lastCoreTicks: [(busy: UInt64, total: UInt64)]?
    var coreLoads: [Double] = []
    lazy var dashboardItem: NSMenuItem = {
        let i = NSMenuItem(); i.view = dashboard; i.isEnabled = false; return i
    }()

    func applicationWillFinishLaunching(_ n: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NoticeSend.register()
        NSApp.servicesProvider = BuddyService(buddy: buddy)
        NSUpdateDynamicServices()
        AppSettings.seedDefaults()
        let unknown = UserDefaults.standard.object(forKey: "start.simple") == nil
        FirstRun.look()
        if unknown, FirstRun.simple { HotkeyPrefs.startQuiet() }   // somebody new: ⌘C C and ⌘⇧V are enough to remember
        if !AppControl.isTestCopy { AISpend.shared.begin() }   // counting starts today, not with the first question
        buildMainMenu()
        if !AppControl.isTestCopy {
            AgentApp.start()   // agents on this Mac, through the NOW server (Agent/AgentCore.swift)
            if let core = AgentApp.core { AgentHost.connect(core) { [weak self] in self?.buddy.outside } }
            AgentApp.core?.onChange = { [weak self] area in self?.agentChanged(area) }
        }
        if !NowClient.inTemporaryPlace { HealthCLI.followApp() }   // after the rename to Dev Buddy.app, or any move

        // Replace navigator.clipboard with a native bridge (file:// pages have limited clipboard access in WebKit).
        ucc = WKUserContentController()
        ucc.addScriptMessageHandler(clip, contentWorld: .page, name: "clip")
        HealthStore.refreshLive()
        HealthBridge.onLimits = { [weak self] in self?.takeLimits() }
        langBridge.onPick = { [weak self] in self?.setLanguage($0) }
        ucc.add(langBridge, name: "lang")
        cfgBridge.onMessage = { [weak self] in self?.handleCfg($0) ?? ["ok": false] }
        ucc.addScriptMessageHandler(cfgBridge, contentWorld: .page, name: "cfg")
        prefsBridge.onHotkey = { [weak self] in self?.applyHotkey($0) ?? ["ok": false, "reason": "bad"] }
        ucc.addScriptMessageHandler(prefsBridge, contentWorld: .page, name: "prefs")
        sys.onOpen = { [weak self] in self?.closePopover(reason: "activityMonitor"); self?.openActivityMonitor() }
        sys.onPublicIP = { [weak self] in self?.lookUpPublicIP() }
        sys.onTerminal = { [weak self] in self?.closePopover(reason: "terminal"); TermWindow.open() }
        ucc.add(sys, name: "sys")
        ucc.addScriptMessageHandler(twoMacsBridge, contentWorld: .page, name: "macs")
        ucc.addScriptMessageHandler(nowBridge, contentWorld: .page, name: "now")
        ucc.addScriptMessageHandler(habitViewBridge, contentWorld: .page, name: "habitview")
        ucc.addScriptMessageHandler(habitTodayBridge, contentWorld: .page, name: "habits")
        ucc.addScriptMessageHandler(portsBridge, contentWorld: .page, name: "ports")
        ucc.addScriptMessageHandler(youtubeBridge, contentWorld: .page, name: "youtube")
        ucc.addScriptMessageHandler(CommandBridge(), contentWorld: .page, name: "cmd")
        ucc.addScriptMessageHandler(HealthBridge(), contentWorld: .page, name: "health")
        ucc.addScriptMessageHandler(RegexBridge(), contentWorld: .page, name: "rx")
        let appBridge = AppControlBridge()
        Permissions.onGranted = { [weak self] _ in if !PermissionCard.shared.saysSo { self?.openPermissions(via: "granted") } }
        PermissionCard.shared.onWait = { [weak self] in self?.closePopover(reason: "permission") }
        Permissions.noteGrant()
        Permissions.onChange = { [weak self] in self?.web?.evaluateJavaScript("window.appLoad && appLoad()") }
        Permissions.unlockKeys = { AiVaultPush.pushSaved(quiet: false) }   // one click: Touch ID once for all of them
        appBridge.onStart = { [weak self] in self?.installPageScripts(now: false) }   // a page made again starts from what is kept now
        clipController.onShortcut = { [weak self] in self?.holdStart() }
        clipController.onDid = { [weak self] in self?.did($0.rawValue) }
        appBridge.onNotice = { [weak self] in self?.setNotice($0, $1) }
        appBridge.onNoticeOpen = { [weak self] e in self?.openNotice(id: e.id, category: e.category, session: e.session, via: "history") }
        appBridge.onServer = { [weak self] on, done in self?.setServer(on, done) ?? done(false) }
        appBridge.onBuddy = { [weak self] on in self?.buddy.set(on: on) }
        appBridge.onBuddyAgent = { [weak self] on in self?.buddy.set(agent: on) }
        appBridge.onBuddyInfo = { [weak self] in self?.buddy.set(info: $0) }
        appBridge.onBuddyItems = { [weak self] in self?.buddy.set(infoItems: $0) }
        appBridge.onBuddyWait = { [weak self] in self?.buddy.set(infoWait: $0) }
        appBridge.onBuddyStyle = { [weak self] in self?.buddy.set(infoStyle: $0) }
        appBridge.onBuddyDraw = { [weak self] in self?.buddy.set(infoDraw: $0) }
        appBridge.onBuddySize = { [weak self] in self?.buddy.set(size: $0) }
        appBridge.onBuddyMind = { [weak self] in self?.buddy.set(mind: $0) }
        appBridge.onBuddyNews = { [weak self] in self?.buddy.set(news: $0) }
        appBridge.onBuddyTopics = { [weak self] in self?.buddy.set(topics: $0) }
        appBridge.outside = { [weak self] in self?.buddy.outside }
        appBridge.onEase = { [weak self] in self?.setEase($0) }
        appBridge.onMenuBar = { [weak self] in self?.menuBarPage($0) ?? [:] }
        appBridge.onWeather = { [weak self] in self?.buddy.set(outside: .weather, true) }
        appBridge.onBuddyLook = { [weak self] look in self?.buddy.set(look: look) }
        appBridge.onBuddyModel = { [weak self] pick in self?.buddy.set(model: pick) ?? false }
        PortProvider.port = AppSettings.gatewayPort
        PortProvider.listed = BuddySettings.models("port")
        appBridge.onBuddyAI = { [weak self] act, id in self?.buddy.settings(ai: act, id) ?? false }
        ucc.addScriptMessageHandler(appBridge, contentWorld: .page, name: "app")
        ucc.addScriptMessageHandler(WorkModeBridge(), contentWorld: .page, name: "work")
        WorkMode.shared.onChange = { [weak self] in self?.web?.evaluateJavaScript("window.workLoad && workLoad(true)") }
        WorkMode.shared.start()
        let usageBridge = UsageBridge()
        usageBridge.onTab = { [weak self] tab in self?.usageTab(tab) }
        ucc.addScriptMessageHandler(usageBridge, contentWorld: .page, name: "usage")
        ucc.addScriptMessageHandler(ClipHistoryBridge(clipController), contentWorld: .page, name: "cliphist")
        ucc.addScriptMessageHandler(TypingBridge(), contentWorld: .page, name: "typing")
        // Vault: names only cross into the page; values go from the keychain to the pasteboard.
        let vault = VaultController(clip: clipController)
        vault.onChange = { [weak self] in self?.web.evaluateJavaScript("window.vaultLoad && vaultLoad()") }
        vault.onNotice = { [weak self] text in
            guard let json = jsLiteral([text]) else { return }
            self?.web.evaluateJavaScript("window.toast && toast(\(json)[0])")
        }
        vault.onKept = { [weak self] name in
            guard let json = jsLiteral([name]) else { return }
            self?.web.evaluateJavaScript("window.clipSaved && clipSaved(\(json)[0])")
        }
        ucc.addScriptMessageHandler(VaultBridge(vault), contentWorld: .page, name: "vault")
        clipController.onVaultUse = { [weak vault] name, paste in vault?.copy(name, paste: paste, source: "bezel") }
        clipController.onVaultValue = { [weak vault] name, done in
            guard let vault else { done(nil); return }
            vault.readForApp(name, done: done)
        }
        LocalAI.shared.omlxKey = {
            guard let name = BuddySettings.keyName(LocalEngine.omlx.rawValue) else { return nil }
            return await withCheckedContinuation { c in VaultMemory.quietSecret(name) { c.resume(returning: $0) } }
        }
        buddy.readKey = { [weak vault] name, done in if let vault { vault.readForApp(name, done: done) } else { done(nil) } }
        buddy.addKey = { [weak vault] in vault?.handle(["add": true]) }
        buddy.openSettings = { [weak self] in self?.runInPage("setSec = 'lab'; goTab('set')"); self?.show(via: "buddy") }
        buddy.openTerminal = { TermWindow.open() }
        BuddyPlan.shared.openHabits = { [weak self] in self?.runInPage("goTab('habits')"); self?.show(via: "buddy") }
        buddy.openInfo = { [weak self] in self?.openFromBuddy($0) }
        buddy.openNotice = { [weak self] in self?.openNotice($0) }
        buddy.wantFeed = { [weak self] in
            guard let self else { return }
            if BuddyCompany.wantsNetAndDisk { self.sampleNetAndDiskIfStale() }
            self.feedBuddy()
        }
        buddy.onChange = { [weak self] in self?.web.evaluateJavaScript("window.appLoad && appLoad()") }
        clipController.onCopied = { [weak self] text in MainActor.assumeIsolated { self?.buddy.copied(text) } }
        buddy.decodedKind = { [weak self] in self?.clipController.decodedKind($0) }
        buddy.openDecoded = { [weak self] in self?.clipController.openDecoded($0) }
        buddy.translate = { [weak self] in self?.clipController.translateText($0) }
        clipController.canSend = { [weak self] in self?.buddy.canSendFiles ?? false }
        clipController.onSend = { [weak self] in _ = self?.buddy.sendFromService($0) }
        clipController.onOpenVault = { [weak self] in
            guard let self else { return }
            self.switchTab("vault")
            self.show(via: "vault")
        }
        VaultStore.onCatalog = { [weak self] in
            self?.web.evaluateJavaScript("window.vaultLoad && vaultLoad(); window.clipLoad && clipLoad()")
            self?.pushVaultOnce()
            self?.buddy.refresh()
        }
        installPageScripts()
        web = makePanelWeb(NSRect(x: 0, y: 0, width: 1040, height: 600))
        loadPanel()

        // A popup is never under the panel, and a click in it does not close the panel.
        PopupRoom.shared.also = { [weak self] in
            guard let self, !(self.popover is GlassPopover) else { return [] }
            return [self.popover.contentViewController?.view.window]
        }
        PopupRoom.shared.onChange = { [weak self] up in self?.popover.behavior = up ? .applicationDefined : .transient }
        PopupRoom.shared.start()
        FormSheet.theme = { AppSettings.load().theme }
        TermWindow.theme = { AppSettings.load().theme }
        // After an update the keychain does not let this build read what the last one kept: one Touch ID opens the sealed copies.
        TermSafe.second = .init(seal: { SealedKeys.seal("terminal|" + $0, $1, stamp: $2) }, open: { id, stamp in
            if case .value(let v) = SealedKeys.open("terminal|" + id, stamp: stamp, for: L("use the server passwords you saved", "dùng mật khẩu server bạn đã lưu")) { v } else { nil }
        }, forget: { SealedKeys.forget("terminal|" + $0) })
        TermNamer.look = { m in
            guard let who = BuddyAsk.Light(rawValue: m.rawValue) else { return TermNamingModel() }
            let l = await BuddyAsk.light(who); return TermNamingModel(usable: l.usable, name: l.name)
        }
        TermNamer.ask = { m, system, ask in
            guard let who = BuddyAsk.Light(rawValue: m.rawValue) else { return nil }
            return await BuddyAsk.brief(who, ask, system: system, shape: TermNaming.shape)
        }

        // The panel holds the main page plus, above it, the NOW view (shown only on the NOW tab).
        if wantsGlass { popover = GlassPopover() }
        fillPopover()
        nowBridge.onOpen = { [weak self] view, done in self?.openNowView(view: view, done) ?? done(false) }
        nowBridge.onClose = { [weak self] in self?.closeNowView() }
        habitViewBridge.onOpen = { [weak self] in self?.openHabitTab() ?? false }
        habitViewBridge.onClose = { [weak self] in self?.habitTab.close() }
        let askBuddy: (String) -> Bool = { [weak self] words in
            guard let self, self.buddy.openChat(with: words) else { return false }
            self.closePopover(reason: "buddy")
            return true
        }
        habitTodayBridge.onAsk = askBuddy
        habitTab.onAsk = askBuddy

        item = NSStatusBar.system.statusItem(withLength: StatusImage.glyphWidth + 6)
        if let b = item.button {
            b.imagePosition = .imageOnly
            b.target = self
            b.action = #selector(clicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        // --selftest / --probe-now run as a second copy next to the real app: no second icon in the menu bar.
        // macOS saves isVisible under the item's autosave name, so a test copy hides its own name, never the real one's.
        if selfTest || CommandLine.arguments.contains("--probe-now") || CommandLine.arguments.contains("--probe-tab") || CommandLine.arguments.contains("--probe-lang") {
            item.autosaveName = "devtools.test"
            item.isVisible = false
        } else {
            item.isVisible = true   // undo a hidden state an older test build saved under the real name
        }
        registerHotKey()
        clipController.start()
        LanguageKeeper.shared.start(watching: item.isVisible)
        LanguageKeeper.shared.onChange = { [weak self] in self?.web?.evaluateJavaScript("window.typingLoad && typingLoad()") }
        // The Clip tab repaints itself when a new clip arrives; picking a clip closes the panel and hands focus back for the paste.
        clipController.onChange = { [weak self] in self?.web.evaluateJavaScript("window.clipLoad && clipLoad()") }
        clipController.onPickFromPage = { [weak self] in
            self?.closePopover(reason: "pick")
            if self?.openedOverTerminal == true { TermWindow.open() } else { NSApp.hide(nil) }   // the paste goes where the person was
        }
        // ⌃⇧T panel › Open in Dev Buddy: open the panel on the tool that fits, with the value filled in.
        clipController.onOpenTool = { [weak self] tool, value in self?.openTool(tool, value) }
        startStats()
        AppControl.resume { [weak self] in self?.startNow() }
        AgentGuard.ownShortcuts = {
            HotkeyPrefs.ids.filter { $0 != HotkeyPrefs.palette && HotkeyPrefs.isOn($0) }.map { id in   // ⌘K works only inside the panel
                let b = HotkeyPrefs.binding(id), m = b.nsMods
                let pairs: [(NSEvent.ModifierFlags, KeyChord.Mod)] = [(.command, .command), (.shift, .shift), (.option, .option), (.control, .control)]
                return (UInt16(b.keyCode), Set(pairs.filter { m.contains($0.0) }.map(\.1)))
            }
        }
        if !AppControl.isTestCopy { Tunnel.stopLeftover(); quitOnTerm() }
        Tunnel.shared.onOpen = { [weak self] in self?.sharedLinkOpened($0) }
        Tunnel.shared.ownPort = { AppSettings.gatewayPort }
        if !AppControl.isTestCopy { startFlick() }
        if !AppControl.isTestCopy { startTwoMacs(); startStepBack() }   // before the buddy, which brings the connection
        if !AppControl.isTestCopy { buddy.apply() }   // off unless switched on in Settings › Experimental
        if !AppControl.isTestCopy {   // off unless switched on there too
            PointerPet.shared.onChange = { [weak self] in self?.web.evaluateJavaScript("window.appLoad && appLoad()") }
            PointerPet.shared.begin()
        }
        AppSettings.watch { [weak self] stored in self?.applyLive(stored); TwoMacs.shared.touched() }
        Release.onChange = { [weak self] in self?.web.evaluateJavaScript("window.appLoad && appLoad()") }
        Release.onStep = { [weak self] in
            guard let self, let state = jsLiteral(Release.page) else { return }
            self.web.evaluateJavaScript("window.updSet && updSet(\(state))")
        }
        Release.holds = { MainActor.assumeIsolated {
            TermWindow.holds() + (Tunnel.shared.isOpen ? [["kind": "port", "name": Tunnel.shared.port.map(String.init) ?? "?"]] : [])
        } }
        let news = Release.opened()   // before the first check of the day, which marks that a copy was here
        Release.startChecking()
        // Someone opened the app: show the panel, or a launch looks like nothing happened. Silent at login.
        if AppControl.openedByPerson() {
            showWhenLoaded = true
            if news { pendingJS = "setSec = 'about'; goTab('set')" }   // says so once, there
        }
    }

    private var termSource: DispatchSourceSignal?
    /// `kill` and an update end the app with SIGTERM, which skips applicationWillTerminate: a shared port would stay open.
    /// A handler that does nothing, not SIG_IGN, which the programs this app starts would inherit.
    private func quitOnTerm() {
        signal(SIGTERM) { _ in }
        let s = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        s.setEventHandler { [weak self] in self?.quitting = .signal; NSApp.terminate(nil) }
        s.resume(); termSource = s
    }

    /// Set by whoever ends the app from inside; nil: macOS or something unknown did.
    var quitting: QuitReason?
    /// "Quit Dev Buddy" in the menu.
    @objc func quitFromMenu() { quitting = .menu; NSApp.terminate(nil) }
    /// ⌘Q: shuts what is in front, the app stays.
    @objc func quitKey() { QuitKey.press(panel: popover.contentViewController?.view.window) { closePopover(reason: "cmdQ") } }
    private func whyQuitting() -> QuitReason {
        if let quitting { return quitting }
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEQuitApplication) else { return .other }
        let pid = e.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value ?? 0
        return .asked(pid > 0 ? NSRunningApplication(processIdentifier: pid)?.localizedName : nil)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !AppControl.isTestCopy { QuitLog.write(whyQuitting(), version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") }
        return .terminateNow
    }

    func applicationWillTerminate(_ n: Notification) { Release.cancel(); PointerPet.shared.stop(); TermWindow.hangUp(); buddy.stop(); clipController.stop(); Tunnel.shared.stop(); UsageLog.shared.flush(); AgentApp.stop() }

    // MARK: Language

    /// Scripts that run before each page's own code: the clipboard bridge and the display language.
    /// Re-installed on a language change, then the pages reload and pick the new value up.
    func installPageScripts(now: Bool = true) {
        let lang = Lang.current.rawValue
        let theme = AppSettings.load().theme
        let themeJS = (theme != nil && AppSettings.themes.contains(theme!)) ? "window.APP_THEME = '\(theme!)';" : ""
        ucc.removeAllUserScripts()
        ucc.addUserScript(WKUserScript(source: """
          Object.defineProperty(navigator, 'clipboard', { configurable: true, value: {
            writeText: t => window.webkit.messageHandlers.clip.postMessage({ write: String(t) }),
            readText: () => window.webkit.messageHandlers.clip.postMessage({ read: true })
          }});
          window.APP_LANG = '\(lang)'; document.documentElement.lang = '\(lang)';
          \(themeJS)
          window.APP_START = \(FirstRun.js);
          window.APP_HOTKEYS = \(Self.hotkeyJSON());
          window.APP_FLICK = \(FlickSign.isOn);
          """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // The NOW page's own are put in when it opens (openNowView): drawing the buddy for them takes memory and time.
        if nowWeb != nil { installNowScripts(force: now) } else if now { nowArtLook = nil }
    }

    /// The buddy the NOW overview shows, as drawn for its last install (nil: not drawn yet).
    private var nowArtLook: BuddyLook?
    /// The NOW page's own scripts: its language, and the chosen buddy in the four moods its overview uses, drawn
    /// here because the page cannot draw the characters itself. Redrawn only when the buddy changed.
    func installNowScripts(force: Bool = false) {
        let look = BuddySettings.look
        guard force || look != nowArtLook else { return }
        nowArtLook = look
        let lang = Lang.current.rawValue
        // The NOW page keeps its own language in localStorage; set it before its modules read it.
        nowUcc.removeAllUserScripts()
        nowUcc.addUserScript(WKUserScript(source: "try { localStorage.setItem('now-lang', '\(lang)') } catch {}",
                                          injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let js = layout.dress(.now) {
            nowUcc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        var art: [String: String] = [:]
        for mood in [Mood.happy, .curious, .worried, .sleepy] {
            if let p = BuddyArt.portrait(look, mood, scale: 2),
               let png = NSBitmapImageRep(cgImage: p).representation(using: .png, properties: [:]) {
                art[mood.rawValue] = "data:image/png;base64," + png.base64EncodedString()
            }
        }
        if let json = jsLiteral(["name": look.character.name, "moods": art]) {
            nowUcc.addUserScript(WKUserScript(source: "window.BUDDY_ART = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        if let json = jsLiteral(Self.makerIcons()) {
            nowUcc.addUserScript(WKUserScript(source: "window.APP_ICONS = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
    }

    /// The icons of the AI makers' own apps on this Mac, for the quota card (now/public/lib/provider-pic.js). Read here, so
    /// that no logo is in the repository; an app that is not installed gets a picture the page draws itself.
    static func makerIcons() -> [String: String] {
        let ids = ["Claude": "com.anthropic.claudefordesktop", "Antigravity": "com.google.antigravity",
                   "Cursor": "com.todesktop.230313mzl4w4u92", "Codex": "com.openai.codex"]
        return ids.compactMapValues { id in
            guard let at = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 48, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSWorkspace.shared.icon(forFile: at.path).draw(in: NSRect(x: 0, y: 0, width: 48, height: 48))
            return rep.representation(using: .png, properties: [:]).map { "data:image/png;base64," + $0.base64EncodedString() }
        }
    }

    func setLanguage(_ l: Lang) {
        guard l != Lang.current else { return }
        Lang.current = l
        AppSettings.setLanguage(l.rawValue)
        relang()
    }

    /// Everything on screen again, in `Lang.current`.
    private func relang() {
        installPageScripts()
        loaded = false
        web.reload()   // the hash keeps the open tab
        if let v = nowWeb, !v.isHidden { v.reload() }
        habitTab.relang()
        TermWindow.restyle()
        NoticeSend.register()
        refreshNowBadge()   // the tooltip and the AI header text come from NOW in the asked language
    }

    @objc func pickLanguage(_ sender: NSMenuItem) {
        if let l = (sender.representedObject as? String).flatMap(Lang.init(rawValue:)) { setLanguage(l) }
    }

    func signalLabel(_ q: Signal) -> String {
        switch q {
        case .excellent: L("Excellent", "Rất tốt")
        case .good: L("Good", "Tốt")
        case .fair: L("Fair", "Khá")
        case .weak: L("Weak", "Yếu")
        case .poor: L("Poor", "Kém")
        }
    }

    func languageItem() -> NSMenuItem {
        let item = NSMenuItem(title: L("Language", "Ngôn ngữ"), action: nil, keyEquivalent: ""), sub = NSMenu()
        for l in Lang.allCases {
            let i = sub.addItem(withTitle: l.label, action: #selector(pickLanguage(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = l.rawValue; i.state = l == Lang.current ? .on : .off
        }
        item.submenu = sub
        return item
    }

    // MARK: NOW (Claude quota)

    func startNow() {
        AppControl.refreshServer { [weak self] in
            self?.updateStatusImage()
            self?.web.evaluateJavaScript("window.appLoad && appLoad()")
            if AppControl.serverOn { NowClient.ensureServer { self?.refreshNowBadge() } }
        }
        AppControl.snapshot { _ in }   // the permission count for the right-click menu
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refreshNowBadge() }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        nowTimer = t
    }

    /// Runs even when the menu bar hides the quota: the AI page header and rail badge use the same reading.
    func refreshNowBadge() {
        guard AppControl.serverOn else {
            nowBadge = NowBadge(); waitRing.forget()
            updateStatusImage(); pushNowAlertToPage()
            return
        }
        NowClient.fetchBadge { [weak self] b in
            self?.nowBadge = b; self?.updateStatusImage(); self?.pushNowAlertToPage(); self?.notifyNewlyWaiting(b)
            if b.live { self?.sendKeys() }
        }
    }

    /// The AI section's rail badge and the awake-session count on its "Sessions" link (window.setAiAlert in index.html).
    func pushNowAlertToPage() {
        guard loaded else { return }
        let b = nowBadge
        let week: Any = b.live && b.weekUsed != nil
            ? ["used": b.weekUsed!, "exhaustInMs": b.weekExhaustMs as Any? ?? NSNull(), "known": b.weekKnown, "elapsed": b.weekElapsed as Any? ?? NSNull()] as [String: Any] : NSNull()
        let a: [String: Any] = ["level": b.alertLevel ?? "", "say": b.alertSay ?? "", "note": b.note ?? "", "awake": b.live ? b.awake : 0, "waiting": b.live ? b.waiting : 0, "live": b.live, "week": week, "sat": b.live ? b.satMin as Any? ?? NSNull() : NSNull()]
        guard let json = jsLiteral(a) else { return }
        web.evaluateJavaScript("window.setAiAlert && setAiAlert(\(json))")
    }

    /// Rings for sessions that started waiting, as often as `WaitRing` allows. In the history each session has its own row.
    func notifyNewlyWaiting(_ b: NowBadge) {
        guard b.live else { return }
        let tell = Set(waitRing.next(b.waitingList.map(\.id), on: notifyWaiting, now: Date().timeIntervalSince1970))
        let new = b.waitingList.filter { tell.contains($0.id) }
        guard let first = new.first else { return }
        let c = UNMutableNotificationContent()
        c.sound = .default
        c.threadIdentifier = "claude-waiting"
        if new.count == 1 {
            c.title = L("A Claude session is waiting for you", "Phiên Claude chờ bạn duyệt")
            c.body = first.project.map { "\(first.title) · \($0)" } ?? first.title
            if let open = first.open { c.userInfo = [Notice.session: open] }
        } else {
            c.title = L("\(new.count) Claude sessions are waiting for you", "\(new.count) phiên Claude chờ bạn duyệt")
            c.body = new.prefix(3).map(\.title).joined(separator: ", ") + (new.count > 3 ? "…" : "")
        }
        NoticeSend.send(.waiting, id: Notice.waiting + (new.count == 1 ? first.id : Notice.several), c,
                        log: new.map { NoticeSend.entry(.waiting, id: Notice.waiting + $0.id, session: $0.open, title: $0.title, detail: $0.project ?? "") })
    }

    /// The link of a shared port can take minutes to open. On the Ports page the page itself says so and copies it;
    /// anywhere else a notification does, or a toast in the open panel when notifications are off. Never the clipboard.
    func sharedLinkOpened(_ port: Int) {
        func tell(panelOpen: Bool) {
            UNUserNotificationCenter.current().getNotificationSettings { [weak self] s in
                let allowed = s.authorizationStatus == .authorized && NoticeKind.link.on()
                DispatchQueue.main.async {
                    let title = L("The link to port \(port) is open", "Link cổng \(port) đã mở được")
                    if allowed {
                        let c = UNMutableNotificationContent()
                        c.title = title
                        c.body = L("Click to copy it from the Ports page.", "Bấm để vào trang Cổng và chép link.")
                        c.sound = .default
                        NoticeSend.send(.link, id: "tunnel-open", c)
                    } else if panelOpen { self?.web.evaluateJavaScript("toast('\(title)')") }
                }
            }
        }
        guard popover.isShown, loaded else { return tell(panelOpen: false) }
        web.evaluateJavaScript("document.body.dataset.tab") { tab, _ in if tab as? String != "ports" { tell(panelOpen: true) } }
    }

    /// `kind` nil: the switch for all of them.
    func setNotice(_ kind: NoticeKind?, _ on: Bool) {
        // Only sessions that start waiting from now on: until then the ring only takes note.
        if on { _ = waitRing.next(nowBadge.waitingList.map(\.id), on: false, now: Date().timeIntervalSince1970) }
        UserDefaults.standard.set(on, forKey: kind?.key ?? NoticeKind.allKey)
        Release.tell()   // a version found while its kind was off
        web.evaluateJavaScript("window.appLoad && appLoad()")
    }

    // Show the banner even while Dev Buddy is in front, and open what a notification is about when it is clicked.
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        defer { done() }
        let q = r.notification.request
        noticeAt = ProcessInfo.processInfo.systemUptime
        let action = r.actionIdentifier == UNNotificationDefaultActionIdentifier ? nil : r.actionIdentifier
        openNotice(id: q.identifier, category: q.content.categoryIdentifier, session: q.content.userInfo[Notice.session] as? String, action: action)
    }
    /// A click on a notification, or on its row in the history.
    func openNotice(id: String, category: String, session: String?, action: String? = nil, via: String = "notification") {
        let kind = Notice.kind(id: id, category: category)
        // Sent before NOW knew which session of Claude Desktop it is: it may know by now.
        let session = session ?? nowBadge.waitingList.first { Notice.waiting + $0.id == id }?.open
        guard let t = Notice.target(id: id, category: category, session: session, action: action) else {
            return UsageLog.shared.log("notice.click", ["kind": kind, "opened": "none", "via": via])
        }
        open(t, kind: kind, via: via)
    }
    /// When the last click on a notification came in.
    private var noticeAt: TimeInterval?
    /// The one place that opens what a notification, or a word of the buddy, is about. `kind`: for the usage log.
    func open(_ t: Notice.Target, kind: String, via: String = "notification") {
        // The click has made Dev Buddy the app in front, and its terminal with it: that goes back to where it was.
        // From the panel itself nothing has moved.
        let behind = via != "history" && TermWindow.stepBack()
        var opened = t.name
        switch t {
        case .health(let key):
            if let args = jsLiteral([key]) { runInPage("openHealthAlert(\(args)[0])") }
            show(via: via)
        case .session(let id):
            if openClaudeSession(id) { closePopover(reason: "link") } else { opened = "sessions"; switchTab("nowsess"); show(via: via) }
        case .sessions: switchTab("nowsess"); show(via: via)
        case .ports: switchTab("ports"); show(via: via)
        case .about: openAbout(via: "update")
        case .update: updateFromMenu()
        case .home: show(via: via, home: true)
        case .mute(let k): setNotice(k, false); openNotices(via: via)
        }
        UsageLog.shared.log("notice.click", ["kind": kind, "opened": opened, "via": via])
        if behind { openedOverTerminal = false }
    }

    @objc func openNowTab() { switchTab("now"); show(via: "menu") }
    @objc func openNowWindow() { NowClient.openDashboard() }
    @objc func toggleNowServer() {
        let on = !AppControl.serverOn
        setServer(on) { [weak self] ok in
            self?.web.evaluateJavaScript("window.appLoad && appLoad()")
            guard !ok else { return }
            if on, AppControl.serverProblem != nil { self?.openGeneral(via: "menu"); return }   // the page says what is missing, with the fix
            let a = NSAlert()
            a.messageText = on ? L("The NOW server didn't start", "Server NOW chưa chạy được") : L("The NOW server didn't stop", "Server NOW chưa dừng")
            a.informativeText = L("The log is in ~/.now-dashboard/service.err.log.", "Log nằm ở ~/.now-dashboard/service.err.log.")
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }
    func setServer(_ on: Bool, _ done: @escaping (Bool) -> Void) {
        if !on { closeNowView() }
        AppControl.setServer(on) { [weak self] ok in self?.refreshNowBadge(); done(ok) }
    }
    @objc func restartNowServer() { NowClient.restartServer { [weak self] in self?.refreshNowBadge() } }

    /// The NOW tab holds a live connection that keeps the server scanning; drop it while the panel is closed.
    func popoverWillClose(_ n: Notification) { popoverClosingAt = ProcessInfo.processInfo.systemUptime }
    func popoverDidClose(_ n: Notification) {
        logPopoverClose()
        TermWindow.panelShut()
        closeNowView()
        habitTab.close()
        web.evaluateJavaScript("window.nowPanelShown && nowPanelShown(false)")
        Release.panelClosed()
        sleepPanelSoon()
    }

    /// Bumped on every open and close of the NOW view, so a fade that ends late never undoes a newer open or close.
    var nowGen = 0
    /// The page's 'open' reply, held until the NOW page has loaded and starts fading in.
    var nowOpenDone: ((Bool) -> Void)?

    /// The view comes up transparent and fades in once its page has loaded (revealNowView), so the panel never
    /// shows it half drawn and then snaps.
    func openNowView(view: String = "overview", _ done: @escaping (Bool) -> Void) {
        // Bumped now, not after the ping: of two opens in a row the later one wins, and the earlier one never
        // shows its page over whatever tab is on screen by then.
        nowGen += 1
        let asked = nowGen
        NowClient.ping { [weak self] up in
            guard let self, up, asked == self.nowGen else { return done(false) }   // closed or opened again while pinging
            let v = self.nowWeb ?? self.makeNowWeb()
            let gen = self.nowGen
            self.nowOpenDone?(false)
            self.nowOpenDone = done
            v.alphaValue = 0
            v.isHidden = false
            let notify = self.notifyWaiting ? "&notify=1" : ""
            let page = view == "overview" ? "popover.html?header=0\(notify)" : "popover.html?view=\(view)&header=0\(notify)"
            self.installNowScripts()   // a buddy picked since the last open
            v.load(URLRequest(url: URL(string: "\(NowClient.base)/\(page)")!))
            // A page that never reports back is shown anyway after 4 s.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self, gen == self.nowGen else { return }
                self.revealNowView()
            }
        }
    }

    func revealNowView() {
        guard let v = nowWeb, !v.isHidden, let done = nowOpenDone else { return }
        nowOpenDone = nil
        fade(v, to: 1, duration: 0.2) {}
        done(true)
    }

    func closeNowView() {
        nowGen += 1   // also cancels an open still pinging or loading
        nowOpenDone?(false); nowOpenDone = nil
        guard let v = nowWeb else { return }
        dropNowSoon(v)   // also when it is hidden already: the new nowGen has just cancelled the earlier drop
        guard !v.isHidden else { return }
        let gen = nowGen
        fade(v, to: 0, duration: 0.1) { [weak self] in
            guard let self, gen == self.nowGen else { return }
            v.isHidden = true
            v.load(URLRequest(url: URL(string: "about:blank")!))
        }
    }

    /// Kept for a moment so switching tabs back stays quick; a blank page still holds about 45 MB.
    private func dropNowSoon(_ v: WKWebView) {
        let gen = nowGen
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.panelRest) { [weak self] in
            guard let self, gen == self.nowGen, self.nowWeb === v else { return }
            v.removeFromSuperview()
            self.nowWeb = nil
        }
    }

    // MARK: The panel's page

    static let keepPanelKey = "keepPanelReady"
    /// Keep the page in memory for a while after the panel closes, so it opens at once. Off (the default): it is dropped
    /// a few seconds after closing, and what was typed comes back with it. Loading it again takes about 0.15 s.
    static var keepPanel: Bool {
        get { UserDefaults.standard.object(forKey: keepPanelKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: keepPanelKey) }
    }
    /// How long a kept page stays after the panel closes. Kept for ever, it held about 130 MB all day for a panel
    /// opened a few times. `defaults write local.devtools.menubar keepPanelMinutes -int 1` shortens it for a measurement.
    static var keepPanelMinutes: Int {
        let m = UserDefaults.standard.integer(forKey: "keepPanelMinutes")
        return m > 0 ? m : 10
    }
    private var panelURL: URL?   // with the hash of the tab that was open
    private var panelTyped: String?   // window.panelKeep() of the page that was dropped; only ever in memory
    private static let panelRest: TimeInterval = 15
    /// Memory of everything, in MB, measured after the panel was last freed (Settings › Usage shows it).
    static var restingMB: Double?
    private var panelSleep: DispatchWorkItem?
    private var viaWhenLoaded = "launch"

    func makePanelWeb(_ frame: NSRect) -> PanelWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController = ucc
        cfg.websiteDataStore = .default()
        let v = PanelWebView(frame: frame, configuration: cfg)
        v.navigationDelegate = self
        v.autoresizingMask = [.width, .height]
        if wantsGlass { v.setValue(false, forKey: "drawsBackground") }
        return v
    }

    func loadPanel() {
        let html = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(panelURL ?? html, allowingReadAccessTo: html.deletingLastPathComponent())
    }

    func sleepPanelSoon() {
        panelSleep?.cancel()
        let rest = Self.keepPanel ? TimeInterval(Self.keepPanelMinutes * 60) : Self.panelRest
        // What was typed, read now while the page still runs: a page hidden for a minute or more may be suspended by
        // macOS, and then it never answers sleepPanel's question.
        closingTyped = nil
        if loaded && !popover.isShown {
            web.evaluateJavaScript("window.panelKeep ? panelKeep() : null") { [weak self] typed, _ in
                MainActor.assumeIsolated { self?.closingTyped = typed as? String }
            }
        }
        let w = DispatchWorkItem { [weak self] in self?.sleepPanel() }
        panelSleep = w
        DispatchQueue.main.asyncAfter(deadline: .now() + rest, execute: w)
    }
    private var closingTyped: String?

    /// A web view gives its process back only when it is gone, so an unloaded one takes its place.
    /// Asks the page for what was typed; a page that does not answer within a second (suspended) is dropped with what
    /// it said when the panel closed. dropPanel does nothing the second time: `loaded` is false by then.
    private func sleepPanel() {
        let page = web
        web.evaluateJavaScript("window.panelKeep ? panelKeep() : null") { [weak self] typed, _ in
            MainActor.assumeIsolated { if self?.web === page { self?.dropPanel(typed: typed as? String) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.web === page else { return }
            self.dropPanel(typed: self.closingTyped)
        }
    }

    private func dropPanel(typed: String?) {
        guard !popover.isShown, loaded, !showWhenLoaded, let old = web else { return }
        panelTyped = typed
        panelURL = old.url
        let fresh = makePanelWeb(old.frame)
        fresh.asleep = true
        old.navigationDelegate = nil
        nowGen += 1
        nowWeb?.removeFromSuperview(); nowWeb = nil
        habitTab.close()
        popover.delegate = nil
        popover.contentViewController = nil
        popover = wantsGlass ? GlassPopover() : NSPopover()
        web = fresh
        fillPopover()
        loaded = false
        // Once the old page's process has ended.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.web.asleep, self.nowWeb == nil else { return }
            DispatchQueue.global(qos: .utility).async {
                AppMemory.giveBack()
                Thread.sleep(forTimeInterval: 1)
                let mb = Double(AppMemory.read().values.reduce(0, +)) / 1_048_576
                DispatchQueue.main.async { if self.web.asleep { Self.restingMB = mb } }
            }
        }
    }

    /// Clicks in an open panel that does not run go nowhere (PanelPulse says why). Once for each opening: a new page in
    /// place of the dead one, on the same tab, with what was typed when the old one can still tell.
    private func checkPulse() {
        guard let page = web else { return }
        PanelPulse.check(page) { [weak self] frames in
            guard let self, self.web === page, self.loaded, self.popover.isShown else { return }
            PanelPulse.ask(page, "window.panelKeep ? panelKeep() : null", within: 0.5) { typed in
                guard self.web === page, self.popover.isShown, let box = page.superview else { return }
                UsageLog.shared.log("popover.revived", ["frames": frames])
                self.panelTyped = typed as? String
                self.panelURL = page.url
                let fresh = self.makePanelWeb(page.frame)
                page.navigationDelegate = nil
                box.replaceSubview(page, with: fresh)
                self.web = fresh
                self.loaded = false
                self.loadPanel()
                fresh.window?.makeFirstResponder(fresh)
            }
        }
    }
    private func fillPopover() {
        let box = NSView(frame: NSRect(origin: .zero, size: web.frame.size))
        web.frame = box.bounds
        box.addSubview(web)
        let vc = NSViewController(); vc.view = box
        dress(vc)
    }

    private var dressedFor: String?
    /// Puts the panel's page into the popover in use, set up for the theme.
    private func dress(_ vc: NSViewController) {
        dressedFor = AppSettings.load().theme
        // A theme that is dark on any Mac makes the pages laid over it dark too.
        vc.view.appearance = layout.dark ? NSAppearance(named: .darkAqua) : nil
        web.setValue(!wantsGlass, forKey: "drawsBackground")
        popover.contentViewController = vc
        popover.contentSize = vc.view.frame.size
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = true   // popover-origin-scale: the system fade out of the menu bar icon, honours Reduce Motion
    }

    /// The theme changed: the other kind of window when it needs one, and the views over the page moved to where the
    /// content area now is. An open panel stays open.
    func restylePanel() {
        guard AppSettings.load().theme != dressedFor else { return }
        installPageScripts()   // a page loaded later starts in the new theme
        TermWindow.restyle()
        guard let vc = popover.contentViewController else { return }
        if wantsGlass != (popover is GlassPopover) {
            let old = popover, shown = old.isShown
            old.delegate = nil
            old.animates = false
            old.close()
            old.contentViewController = nil
            vc.view.removeFromSuperview()
            popover = wantsGlass ? GlassPopover() : NSPopover()
            dress(vc)
            if shown, let b = item.button {
                popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
                vc.view.window?.makeKey()
                web.window?.makeFirstResponder(web)
            }
        } else { dress(vc) }
        if let v = nowWeb { place(v, header: Self.heroHeight); v.reload() }   // it reads the scripts above as it loads
        habitTab.look = layout.dress(.habits)
        if let v = habitTab.web { place(v); habitTab.fit(v.frame); v.reload() }
    }

    /// A view laid over the content area: its frame, and the sheet's round corners where the window has none of its own.
    private func place(_ v: NSView, header: CGFloat = 0) {
        guard let box = popover.contentViewController?.view else { return }
        v.frame = layout.frame(in: box.bounds, header: header)
        v.wantsLayer = true
        v.layer?.cornerRadius = layout.corner
        v.layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        v.layer?.masksToBounds = layout.corner > 0
    }

    /// Same motion tokens as index.html: enter 0.2 s decelerating, exit 0.1 s accelerating; none with Reduce Motion.
    func fade(_ v: NSView, to alpha: CGFloat, duration: TimeInterval, then: @escaping () -> Void) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = still ? 0 : duration
            c.timingFunction = alpha > 0 ? CAMediaTimingFunction(controlPoints: 0.05, 0.7, 0.1, 1)
                                         : CAMediaTimingFunction(controlPoints: 0.3, 0, 0.8, 0.15)
            v.animator().alphaValue = alpha
        }, completionHandler: then)
    }

    /// The Habits tab covers the content area right of the rail and the column, header included: the habit screens draw their own.
    func openHabitTab() -> Bool {
        guard let box = popover.contentViewController?.view else { return false }
        if habitTab.web == nil { habitTab.look = layout.dress(.habits) }
        guard habitTab.open(in: box, frame: layout.frame(in: box.bounds), above: web) else { return false }
        if let v = habitTab.web { place(v); habitTab.fit(v.frame) }
        return true
    }

    func makeNowWeb() -> WKWebView {
        let box = popover.contentViewController!.view
        // The page header (index.html, .hero.pg, fixed height) stays visible above the NOW view.
        let v = WKWebView(frame: layout.frame(in: box.bounds, header: Self.heroHeight),
                          configuration: { let c = WKWebViewConfiguration(); c.userContentController = nowUcc; return c }())
        v.autoresizingMask = [.width, .height]
        v.navigationDelegate = self
        v.setValue(false, forKey: "drawsBackground")
        v.isHidden = true
        box.addSubview(v, positioned: .above, relativeTo: web)
        place(v, header: Self.heroHeight)
        nowWeb = v
        return v
    }

    /// Links in the NOW view: `now://copy?text=…` copies, `now://app?name=claude|antigravity` opens that app,
    /// `now://open?view=…` opens that screen of the full dashboard, `claude://code/…` opens a Claude Code session.
    func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard w === nowWeb, let url = action.request.url, url.scheme == "now" || url.scheme == "claude" else {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        // Only the NOW page itself may use these doors, never a page it navigated to.
        guard let page = w.url, page.host == "localhost", page.port.map(String.init) == String(AppSettings.gatewayPort) else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func param(_ name: String) -> String? { items.first { $0.name == name }?.value }

        switch (url.scheme, url.host) {
        case ("now", "copy"):
            // The page runs on localhost and cannot reach the clipboard itself. The popover stays open.
            guard let text = param("text"), !text.isEmpty else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case ("now", "notify"):
            // The Phiên page's switch. The popover stays open.
            let on = param("on") == "1"
            if on, !NoticeKind.all() { setNotice(nil, true) }   // that page has only this one switch
            setNotice(.waiting, on)
            if on { PermissionCard.shared.need(.notices) { _ in } }
        case ("now", "claude-login"):
            // The quota note's button when the Claude Code token expired: open Terminal running `claude`,
            // which refreshes the token. Only this fixed command; the page cannot pass one in.
            let script = FileManager.default.temporaryDirectory.appendingPathComponent("devtools-claude-login.command")
            // Run in a folder of its own, not ~: Claude Code remembers "trust" for a normal folder but
            // asks again every session for the home folder.
            let body = "#!/bin/zsh -l\nmkdir -p ~/.now-dashboard/claude-login && cd ~/.now-dashboard/claude-login\nclear\nclaude\nexec zsh -l\n"
            guard (try? body.write(to: script, atomically: true, encoding: .utf8)) != nil,
                  (try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)) != nil,
                  let term = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
            NSWorkspace.shared.open([script], withApplicationAt: term, configuration: NSWorkspace.OpenConfiguration())
            popover.performClose(nil)
        case ("now", "app"):
            // The Phiên page's app buttons: bring Claude or Antigravity to the front. Only these two.
            let apps = ["claude": "com.anthropic.claudefordesktop", "antigravity": "com.google.antigravity"]
            guard let id = param("name").flatMap({ apps[$0] }),
                  let at = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            NSWorkspace.shared.openApplication(at: at, configuration: NSWorkspace.OpenConfiguration())
            closePopover(reason: "link")
        case ("now", _):
            NowClient.openDashboard(view: param("view"))
            closePopover(reason: "link")
        case ("claude", "code"):
            // Claude Code links: `code/new` opens a DRAFT session (the user still presses send),
            // `code/continue?session=local_…` opens an existing one. Nothing runs from here.
            guard ["/new", "/continue"].contains(url.path) else { return }
            NSWorkspace.shared.open(url)
            closePopover(reason: "link")
        default:
            return
        }
    }

    // MARK: CPU / RAM

    func startStats() {
        Ease.now = easing.shown(easeChoice)
        lastTicks = Sampler.cpuTicks()
        refreshStats()
        restartStatsTimer()
        sampleSensors()   // finds the sensors in the background, so the panel has temperatures the moment it opens
    }

    func restartStatsTimer() {
        statsTimer?.invalidate()
        let t = Timer(timeInterval: statsInterval, repeats: true) { [weak self] _ in self?.refreshStats() }
        t.tolerance = statsInterval / 4
        RunLoop.main.add(t, forMode: .common)
        statsTimer = t
    }

    /// Network/disk are due on this tick: always while the panel is open, else per the Scan Speed setting.
    func netDiskDue() -> Bool {
        if popover.isShown || lastSampleTime == 0 { return true }
        // The buddy or the menu bar may be showing these: then they are read even when nothing else needs them.
        let every = BuddyCompany.wantsNetAndDisk || barLook.has(.net, .disk) ? (closedEvery < 0 ? 10 : min(closedEvery, 10)) : closedEvery
        if every < 0 { return false }
        return ProcessInfo.processInfo.systemUptime - lastSampleTime >= max(every, statsInterval) - 0.6
    }

    /// Fresh network/disk reading before the panel or the menu shows it, when the last one is older than a tick.
    func sampleNetAndDiskIfStale() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastSampleTime > statsInterval { sampleNetAndDisk(watched: true) } else if now - netAt > statsInterval { readNet(now) }
    }

    /// Health › Limits changed, on the page or by hand in the file: every colour follows at once, on the page too.
    func takeLimits() {
        guard HealthStore.refreshLive() else { return }
        updateStatusImage()
        dashboard.needsDisplay = true
        buddy.company?.limitsChanged()
        feedBuddy()
        guard loaded, let json = jsLiteral([HealthBridge.json(HealthStore.loadThresholds())]) else { return }
        web.evaluateJavaScript("window.hlShare && hlShare(\(json)[0])")
    }

    func refreshStats() {
        takeLimits()
        if let now = Sampler.cpuTicks() {
            if let last = lastTicks, let usage = CPUUsage.between(last, now) {
                cpu = usage
                cpuHistory.append(usage.total)
            }
            lastTicks = now
        }
        memory = Sampler.memory()
        if netDiskDue() { sampleNetAndDisk() }
        dashboard.cpu = cpu
        dashboard.cpuHistory = cpuHistory.values
        dashboard.memory = memory
        sampleSensors(watched: numbersShown)
        readEase()
        updateStatusImage()
        feedBuddy()
        // Drawing the charts again costs too: every 5 s is enough while the Mac is in trouble.
        if popover.isShown, Ease.now == .full || ProcessInfo.processInfo.systemUptime - pushedAt >= 5 - statsInterval / 2 { pushStatsToPage() }
    }

    /// The panel is open, or the right-click menu with its dashboard.
    var numbersShown: Bool { popover.isShown || dashboard.window?.isVisible == true }

    /// Wi-Fi, addresses and DNS.
    private func readNet(_ now: TimeInterval) { net = SystemSampler.net(); netAt = now }

    /// `watched`: the panel or the menu shows it. Otherwise only the speeds are read each time; the rest is slow to read and
    /// hardly changes, so it waits a minute, or until the Mac moves to another network.
    func sampleNetAndDisk(watched: Bool? = nil) {
        let watched = watched ?? numbersShown
        let now = ProcessInfo.processInfo.systemUptime
        let dt = lastSampleTime > 0 ? now - lastSampleTime : 0
        lastSampleTime = now
        func push(_ hist: inout [Double], _ v: Double) { hist.append(v); if hist.count > 60 { hist.removeFirst(hist.count - 60) } }

        if let t = CoreSampler.ticks() {
            if let last = lastCoreTicks, last.count == t.count { coreLoads = CoreSampler.loads(last, t) }
            lastCoreTicks = t
        }

        if watched || net == nil || now - netAt >= 60 || SystemSampler.primary() != net?.primary { readNet(now) }
        if let iface = net?.primary, let b = SystemSampler.netBytes(iface: iface) {
            if let last = lastNetBytes, last.iface == iface, dt > 0 {
                rxRate = Rate.perSecond(from: last.rx, to: b.rx, seconds: dt)
                txRate = Rate.perSecond(from: last.tx, to: b.tx, seconds: dt)
                push(&rxHist, rxRate); push(&txHist, txRate)
            }
            lastNetBytes = (iface, b.rx, b.tx)
        } else { rxRate = 0; txRate = 0; lastNetBytes = nil }

        if disk == nil || now - diskAt >= (watched ? 10 : 60) { disk = SystemSampler.disk(); diskAt = now }
        if let b = SystemSampler.diskBytes() {
            if let last = lastDiskBytes, dt > 0 {
                readRate = Rate.perSecond(from: last.read, to: b.read, seconds: dt)
                writeRate = Rate.perSecond(from: last.written, to: b.written, seconds: dt)
                push(&readHist, readRate); push(&writeHist, writeRate)
            }
            lastDiskBytes = b
        }
        // SMART spawns `diskutil`: every 30 min, off the main thread.
        if now - lastSmartCheck > 1800 {
            lastSmartCheck = now
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let status = SystemSampler.smartStatus()
                DispatchQueue.main.async { self?.smart = status }
            }
        }
    }

    /// Public IP: only on the user's click in the System tab. One HTTPS GET to api.ipify.org;
    /// the answer is checked to be a bare IP before use.
    func lookUpPublicIP() {
        var req = URLRequest(url: URL(string: "https://api.ipify.org")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        req.httpShouldHandleCookies = false
        URLSession(configuration: .ephemeral).dataTask(with: req) { [weak self] data, _, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let ok = !text.isEmpty && text.count <= 45 && text.allSatisfy { $0.isHexDigit || $0 == "." || $0 == ":" }
            DispatchQueue.main.async {
                self?.web.evaluateJavaScript("window.setPublicIP && setPublicIP(\(ok ? "'\(text)'" : "null"))")
            }
        }.resume()
    }

    static let osName: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }()

    static func bootUptime() -> Double? {
        var tv = timeval(), len = MemoryLayout<timeval>.size, mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &len, nil, 0) == 0, tv.tv_sec > 0 else { return nil }
        return Date().timeIntervalSince1970 - Double(tv.tv_sec)
    }

    /// Sends the latest reading to the page (window.setStats in index.html): System tab + sidebar summary.
    func pushStatsToPage() {
        guard loaded, let cpu, let memory else { return }
        var load = [Double](repeating: 0, count: 3)
        let hasLoad = getloadavg(&load, 3) == 3
        var payload: [String: Any] = [
            "host": (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "",
            "os": Self.osName,
            "cores": ProcessInfo.processInfo.activeProcessorCount,
            "chip": CoreSampler.chipName,
            "machine": ["name": Machine.productName, "model": Machine.model, "kind": Machine.kind],
            "coreLoads": coreLoads,
            "cpu": ["total": cpu.total, "user": cpu.user, "system": cpu.system, "history": cpuHistory.values],
            "ram": ["percent": memory.usedPercent, "used": memory.used, "total": memory.total,
                    "segments": memory.segments,
                    "parts": [memory.app, memory.wired, memory.compressed, memory.cached]],
        ]
        if hasLoad { payload["load"] = load }
        // macOS's own verdict, the same one behind Activity Monitor's Memory Pressure graph: 1 normal, 2 warning, 4 critical.
        if let p = Sampler.pressure() { payload["pressure"] = p }
        payload["thermal"] = Sampler.thermal()
        var freeLevel: Int32 = 0, fLen = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_level", &freeLevel, &fLen, nil, 0) == 0 { payload["memFree"] = Int(freeLevel) }
        var swap = xsw_usage(), swapLen = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapLen, nil, 0) == 0 {
            payload["swap"] = ["used": swap.xsu_used, "total": swap.xsu_total]
        }
        if let up = Self.bootUptime() { payload["uptime"] = up }
        if let n = net {
            var netDict: [String: Any] = [
                "kind": n.kind, "router": n.router ?? NSNull(), "dns": n.dns,
                "addrs": n.addresses.map { ["label": $0.label, "iface": $0.iface, "ip": $0.ip] },
                "rx": rxRate, "tx": txRate, "rxHist": rxHist, "txHist": txHist,
            ]
            if let w = n.wifi {
                let q = Signal.of(rssi: w.rssi)
                netDict["wifi"] = ["rssi": w.rssi, "noise": w.noise, "tx": w.txRate, "channel": w.channel,
                                   "band": w.band, "quality": q.rawValue, "bars": q.bars]
            }
            payload["net"] = netDict
        }
        if let r = sensorsNow {
            var sd: [String: Any] = ["hist": sensorHist, "fans": r.fans, "eCores": r.eCores, "pCores": r.pCores]
            for (k, v) in ["gpu": r.gpu, "gpuMHz": r.gpuMHz, "eMHz": r.eMHz, "pMHz": r.pMHz, "chipC": r.chipC, "gpuC": r.gpuC, "ssdC": r.ssdC,
                           "watts": r.watts, "cpuW": r.cpuW, "gpuW": r.gpuW, "aneW": r.aneW, "ramW": r.ramW] { if let v { sd[k] = v } }
            payload["sensors"] = sd
        }
        if let b = BatterySampler.read() {
            var bd: [String: Any] = ["percent": b.percent, "charging": b.charging, "onAC": b.onAC, "full": b.full]
            if let v = b.minutesLeft { bd["minutes"] = v }
            if let v = b.health { bd["health"] = v }
            if let v = b.cycles { bd["cycles"] = v }
            if let v = b.temperature { bd["temp"] = v }
            payload["battery"] = bd
        }
        if let d = disk {
            payload["disk"] = [
                "name": d.name, "total": d.total, "free": d.free, "percent": d.usedPercent, "smart": smart ?? NSNull(),
                "read": readRate, "write": writeRate, "readHist": readHist, "writeHist": writeHist,
                "totalRead": lastDiskBytes?.read ?? 0, "totalWritten": lastDiskBytes?.written ?? 0,
            ]
        }
        payload["ease"] = easePage
        guard let json = jsLiteral(payload) else { return }
        pushedAt = ProcessInfo.processInfo.systemUptime
        web.evaluateJavaScript("window.setStats && setStats(\(json))")
    }

    func updateStatusImage() {
        let cpuText = cpu.map { Fmt.percent($0.total) } ?? "–"
        let ramText = memory.map { Fmt.percent($0.usedPercent) } ?? "–"
        var r = barReading
        let openKey = HotkeyPrefs.isOn(HotkeyPrefs.open) ? "  (\(HotkeyPrefs.binding(HotkeyPrefs.open).label))" : "", look = BuddySettings.look
        // Drawn again only when it would look different, and for the numbers alone not at every reading.
        let shown = StatusImage.Shown(barLook, r, more: [look.character.rawValue, "\(look.tint)", openKey, "\(Lang.current)"]), now = ProcessInfo.processInfo.systemUptime
        guard StatusImage.isDue(shown, was: barShown, ago: now - barShownAt, every: statsInterval) else { return }
        barShown = shown; barShownAt = now
        (r.cpu, r.ram) = (shown.cpu, shown.ram)
        let image = StatusImage.make(barLook, r, face: barPortrait())
        let quota = barLook.has(.claude) ? r.badge : nil
        if item.length != image.size.width + 6 { item.length = image.size.width + 6 }   // else the bar is laid out again for nothing
        item.button?.image = image
        item.button?.toolTip = "Dev Buddy\(openKey) · CPU \(cpuText) · RAM \(ramText)" + (quota.map { "\n\($0.tip)" } ?? "") + StatusImage.words(barLook, r).map { "\n\($0)" }.joined()
    }

    private var barReading: StatusImage.Reading {
        let heat = ProcessInfo.processInfo.systemUptime - sensorsAt < 15 ? sensorsNow?.chipC : nil   // an old reading says nothing about now
        return StatusImage.Reading(cpu: cpu?.total, ram: memory?.usedPercent, cpuLevel: Level.cpu(queue: Sampler.queue(), celsius: heat, thermal: Sampler.thermal()), ramLevel: Level.memory(used: memory?.usedPercent, pressure: Sampler.pressure()),
                            badge: AppControl.serverOn ? nowBadge : nil, down: net == nil ? nil : rxRate, up: net == nil ? nil : txRate,
                            free: disk.map { Double($0.free) }, full: disk?.usedPercent)
    }

    /// The user's buddy at the height of the menu bar, drawn once per look.
    private func barPortrait() -> NSImage? {
        let look = BuddySettings.look, key = "\(look.character.rawValue) \(look.tint)"
        if barFace?.key != key {
            barFace = (key, BuddyArt.portrait(look, .happy, scale: 1).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) })
        }
        return barFace?.image
    }

    /// Personal › Menu bar: takes the change (`set`: a ready-made one, `icon`, `part` with `style` or without one to hide it, `numbers`, or
    /// `look`: all of it), then answers with the item as it is now on a light and a dark bar and a picture of every
    /// choice, all drawn by StatusImage from the current readings.
    func menuBarPage(_ body: [String: Any]) -> [String: Any] {
        typealias Look = MenuBarLook
        var look = barLook
        let word = { (k: String) in body[k] as? String }
        if let s = word("set"), let ready = Look.sets.first(where: { $0.id == s }) { look = ready.look; look.numbers = barLook.numbers }
        if let i = word("icon").flatMap(Look.Icon.init) { look.icon = i }
        if let p = word("part").flatMap(Look.Part.init) { look.set(p, word("style").flatMap(Look.Style.init)) }
        if let all = body["look"] as? [String: Any] {
            look = Look([:], (all["icon"] as? String).flatMap(Look.Icon.init) ?? .hug)
            look.numbers = barLook.numbers
            for (k, v) in all["parts"] as? [String: String] ?? [:] { if let p = Look.Part(rawValue: k), let s = Look.Style(rawValue: v) { look.set(p, s) } }
        }
        if let on = body["numbers"] as? Bool { look.numbers = on }
        if look != barLook {
            barLook = look; look.save()
            if netDiskDue() { sampleNetAndDisk() }
            updateStatusImage()
        }
        let r = barReading, face = barPortrait(), dark = body["dark"] as? Bool ?? false
        func picture(_ l: Look, _ r: StatusImage.Reading, _ dark: Bool, iconOnly: Bool = false, scale: CGFloat = 3) -> [String: Any] {
            ["w": Double(StatusImage.make(l, r, face: face, iconOnly: iconOnly).size.width), "img": "data:image/png;base64," + (StatusImage.png(l, r, face: face, dark: dark, scale: scale, iconOnly: iconOnly) ?? Data()).base64EncodedString()]
        }
        // A choice has to look like itself while NOW is off or nothing waits: then its picture uses made-up numbers.
        var shown = r, b = r.badge ?? NowBadge()
        if !b.live || b.weekUsed == nil { b.live = true; b.fresh = true; b.quotaText = "12%·41%"; b.weekUsed = 41; b.weekElapsed = 0.6; b.weekKnown = true; b.weekExhaustMs = nil }
        if !(1...6).contains(b.waiting) { b.waiting = 3 }
        b.alertLevel = nil; shown.badge = b
        func choice(_ l: Look) -> [String: Any] { var l = l; l.numbers = look.numbers; return picture(l, shown, dark) }
        return ["light": picture(look, r, false, scale: 4) /* shown twice as large */, "dark": picture(look, r, true), "icon": look.icon.rawValue, "numbers": look.numbers,
                "parts": Dictionary(uniqueKeysWithValues: look.styles.map { ($0.rawValue, $1.rawValue) }),
                "icons": Look.Icon.allCases.map { picture(Look([:], $0), shown, dark, iconOnly: true).merging(["id": $0.rawValue]) { $1 } },
                "pieces": Look.Part.allCases.map { p in ["id": p.rawValue, "styles": p.styles.map { choice(Look([p: $0], .none)).merging(["id": $0.rawValue]) { $1 } }] as [String: Any] },
                "sets": Look.sets.map { s in choice(s.look).merging(["id": s.id]) { $1 } }, "off": r.badge == nil && look.has(.claude, .wait)]
    }
    @objc func openMenuBarPage() { switchTab("menubar"); show(via: "menu") }

    @objc func openActivityMonitor() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // Launching the app again (Dock, Spotlight) opens the panel. While a terminal is open the Dock icon is there for it.
    // A click on a notification comes in here too, and that one opens what the notification is about.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool {
        let at = ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.asyncAfter(deadline: .now() + Notice.wait) { [weak self] in
            guard let self, Notice.isDock(at: at, heard: self.noticeAt) else { return }
            if TermWindow.isOpen { TermWindow.open() } else { self.show(via: "reopen", home: true) }
        }
        return false
    }
    func applicationWillBecomeActive(_ n: Notification) { TermWindow.notePlace() }

    @objc func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp { return showMenu() }
        let pressed = ProcessInfo.processInfo.systemUptime - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        if IconPress.shutThePanel(closing: popoverClosingAt, pressed: pressed) { return }
        toggle()
        if popover.isShown, !HotkeyPrefs.isOn(HotkeyPrefs.open) { did("open") }   // the start teaches the icon then
    }

    private var vaultReady = false
    private var keysSentTo: Int?   // the server process that has been given the keys
    func pushVaultOnce() {
        guard !vaultReady else { return }
        vaultReady = true
        sendKeys()
    }
    /// The server keeps the keys in memory only, so each new server process gets them once. Keys read earlier in this
    /// run stay in VaultMemory and are not asked for again.
    func sendKeys() {
        guard vaultReady else { return }
        NowClient.serverPID { [weak self] pid in
            guard let self, let pid, pid != self.keysSentTo else { return }
            self.keysSentTo = pid
            AiVaultPush.pushSaved()
        }
    }

    private var holding: Timer?
    /// A shortcut tried on the start page opens a window that takes the keyboard, which would close the panel and the
    /// text to try it on. There the panel stays until that window is gone, then has the keyboard again.
    private func holdStart() {
        guard popover.isShown, popoverTabs.last == "start" else { return }
        popover.behavior = .applicationDefined
        let from = Date()
        holding?.invalidate()
        holding = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return t.invalidate() }
                let key = NSApp.keyWindow, panel = self.web?.window
                if self.popover.isShown, Date().timeIntervalSince(from) < 0.6 || (key != nil && key !== panel) { return }
                t.invalidate(); self.holding = nil
                if !PopupRoom.shared.busy { self.popover.behavior = .transient }
                if self.popover.isShown, NSApp.isActive { panel?.makeKey() }
            }
        }
    }

    /// One of the start page's things was done for real, on that page or anywhere else.
    func did(_ what: String) {
        guard FirstRun.did(what) else { return }
        installPageScripts(now: false)
        web?.evaluateJavaScript("window.startDid && startDid('\(what)')")
    }

    func toggle(via: String = "icon") {
        if popover.isShown { closePopover(reason: via) } else { show(via: via, home: true) }
    }

    // MARK: Usage log of the popover (popover.open / popover.close). Tab ids only, never page content.
    private var popoverOpenedAt: UInt64?
    private var popoverVia = ""
    private var popoverTabs: [String] = []
    private var popoverCloseReason: String?
    private var popoverClosingAt: Double?   // IconPress

    /// Closes the popover and records why. Closing by clicking outside or Esc has no call site: "outside".
    func closePopover(reason: String) {
        guard popover.isShown else { return }
        popoverCloseReason = reason
        popover.performClose(nil)
    }

    // MARK: The panel that opened by itself (Tools/PanelAlone.swift)

    private var alone = PanelAlone(), aloneTimer: Timer?, aloneMonitor: Any?

    private func watchAlone(via: String) {
        stopWatchingAlone()
        alone.opened(via: via, reader: NSWorkspace.shared.isVoiceOverEnabled, at: ProcessInfo.processInfo.systemUptime)
        guard alone.isWatching else { return }
        // Only for this minute, and only events that come to this app anyway.
        aloneMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .keyDown, .flagsChanged, .scrollWheel,
                                                                   .mouseMoved, .mouseEntered, .magnify, .swipe, .smartMagnify, .pressure]) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, let w = self.panelWindow, e.window === w else { return }
                // The window with the keyboard hears of the pointer moving elsewhere too.
                if e.type != .mouseMoved || NSMouseInRect(NSEvent.mouseLocation, w.frame, false) { self.alone.used() }
            }
            return e
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.lookAlone() } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        aloneTimer = t
    }
    private func stopWatchingAlone() {
        aloneTimer?.invalidate(); aloneTimer = nil
        if let m = aloneMonitor { NSEvent.removeMonitor(m); aloneMonitor = nil }
        alone.used()
    }
    /// Whose window is on top, this app's aside.
    private static func appBehind() -> NSRunningApplication? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list where w[kCGWindowLayer as String] as? Int == 0 {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { continue }
            return app
        }
        return nil
    }
    private var panelWindow: NSWindow? { popover.contentViewController?.view.window }

    private func lookAlone() {
        let look = PanelAlone.Look(pointer: panelWindow.map { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? false,
                                   busy: PopupRoom.shared.busy || Release.step != .idle || Permissions.isWaiting, tab: popoverTabs.last)
        let close = alone.look(look, at: ProcessInfo.processInfo.systemUptime)
        guard close else { if !alone.isWatching { stopWatchingAlone() }; return }
        closePopover(reason: PanelAlone.reason)
        // The launch brought Dev Buddy to the front: the app behind has the keyboard again. Not by hiding this one, which would
        // take Archi beside the pointer away too.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard NSApp.isActive, NSApp.keyWindow == nil, let app = Self.appBehind() else { return }
            NSApp.yieldActivation(to: app)
            app.activate(from: .current)
        }
    }

    /// The page switched tab while the popover is open (UsageBridge).
    func usageTab(_ tab: String) {
        guard popoverOpenedAt != nil, popoverTabs.last != tab else { return }
        alone.tabChanged(at: ProcessInfo.processInfo.systemUptime)
        guard popoverTabs.count < 40 else { return }
        popoverTabs.append(tab)
    }

    private func logPopoverClose() {
        stopWatchingAlone()
        guard let openedAt = popoverOpenedAt else { return }
        var seen: [String] = []
        for tab in popoverTabs where !seen.contains(tab) { seen.append(tab) }
        UsageLog.shared.log("popover.close", ["ms": UsageClock.ms(since: openedAt), "via": popoverVia,
                                              "reason": popoverCloseReason ?? "outside", "tabs": seen.joined(separator: " "),
                                              "switches": max(popoverTabs.count - 1, 0)])
        popoverOpenedAt = nil
        popoverCloseReason = nil
        popoverTabs = []
    }

    /// `home`: the user opened the panel themself (icon, shortcut, Dock, Open in the menu), so it starts on the Overview
    /// they set up. Everything that opens it for a page (a link, a notification, the buddy) leaves it off.
    private var openedOverTerminal = false
    func show(via: String = "other", home: Bool = false) {
        panelSleep?.cancel()
        if web.asleep {   // didFinish shows it once the page is there
            web.asleep = false
            showWhenLoaded = true
            viaWhenLoaded = via
            return loadPanel()
        }
        if !popover.isShown {
            openedOverTerminal = NSApp.isActive && TermWindow.isFront
            popoverOpenedAt = UsageClock.now()
            popoverVia = via
            popoverTabs = []
            popoverCloseReason = nil
            UsageLog.shared.log("popover.open", ["via": via])
            watchAlone(via: via)
            if home { web.evaluateJavaScript("window.homeOpen && homeOpen()") }   // a page just loaded starts there anyway
            web.evaluateJavaScript("document.body.dataset.tab") { [weak self] tab, _ in
                guard let self, let tab = tab as? String, self.popoverTabs.isEmpty else { return }
                self.popoverTabs = [tab]
            }
        } else if via != PanelAlone.via { alone.used() }   // asked for while it is open already
        guard let b = item.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        sampleNetAndDiskIfStale()
        sampleSensors()   // the base for load, clock and power; the second reading fills them in without waiting for a tick
        pushStatsToPage()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.popover.isShown else { return }
            self.sampleSensors()
            self.sensorQueue.async { DispatchQueue.main.async { if self.popover.isShown { self.pushStatsToPage() } } }
        }
        web.evaluateJavaScript("window.nowPanelShown && nowPanelShown(true)")
        web.evaluateJavaScript("window.clipFresh && clipFresh(); window.appLoad && appLoad()")
        popover.contentViewController?.view.window?.makeKey()
        web.window?.makeFirstResponder(web)
        checkPulse()
    }

    func showMenu() {
        let m = NSMenu()
        sampleNetAndDiskIfStale()
        sampleSensors()   // temperatures and power at once; GPU load from the next tick
        dashboardItem.menu?.removeItem(dashboardItem) // reuse the same view across menus
        m.addItem(dashboardItem)
        m.addItem(withTitle: L("Open Activity Monitor", "Mở Activity Monitor"), action: #selector(openActivityMonitor), keyEquivalent: "")
        if let n = net {
            var line = "↓ \(Fmt.rate(rxRate))   ↑ \(Fmt.rate(txRate))"
            if let w = n.wifi { line += "   ·   Wi-Fi \(w.rssi) dBm (\(signalLabel(Signal.of(rssi: w.rssi))))" }
            m.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
        }
        if let d = disk {
            let line = "\(d.name): \(Fmt.bytes(Double(d.free))) \(L("free of", "trống trên")) \(Fmt.bytes(Double(d.total)))" + (smart.map { "  ·  SMART \($0)" } ?? "")
            m.addItem(withTitle: line, action: nil, keyEquivalent: "").isEnabled = false
        }
        m.addItem(withTitle: L("Open System Tab", "Mở tab Hệ thống"), action: #selector(openSystemTab), keyEquivalent: "")
        m.addItem(withTitle: L("Customize Menu Bar…", "Tuỳ chỉnh thanh menu…"), action: #selector(openMenuBarPage), keyEquivalent: "")
        m.addItem(scanSpeedItem())
        m.addItem(.separator())
        let server = m.addItem(withTitle: L("NOW Server, Port \(AppSettings.gatewayPort)", "Server NOW, cổng \(AppSettings.gatewayPort)"), action: #selector(toggleNowServer), keyEquivalent: "")
        server.state = AppControl.serverOn ? .on : .off
        if AppControl.serverOn {
            m.addItem(withTitle: L("Open NOW Tab", "Mở tab NOW"), action: #selector(openNowTab), keyEquivalent: "")
            m.addItem(withTitle: L("Open NOW Dashboard in a Window", "Mở bảng NOW trong cửa sổ riêng"), action: #selector(openNowWindow), keyEquivalent: "")
            m.addItem(withTitle: L("Restart NOW Server", "Khởi động lại server NOW"), action: #selector(restartNowServer), keyEquivalent: "")
        }
        m.addItem(.separator())
        let character = m.addItem(withTitle: L("Floating Buddy (Experimental)", "Nhân vật nổi (Thử nghiệm)"), action: #selector(toggleBuddy), keyEquivalent: "")
        character.state = buddy.isOn ? .on : .off
        m.addItem(workModeItem())
        m.addItem(.separator())
        let openKey = HotkeyPrefs.isOn(HotkeyPrefs.open) ? "  (\(HotkeyPrefs.binding(HotkeyPrefs.open).label))" : ""
        m.addItem(withTitle: L("Open\(openKey)", "Mở\(openKey)"), action: #selector(openFromMenu), keyEquivalent: "")
        m.addItem(withTitle: L("Reload", "Tải lại"), action: #selector(reload), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(languageItem())
        let login = m.addItem(withTitle: L("Open at Login", "Mở cùng macOS"), action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(.separator())
        let general = m.addItem(withTitle: L("Permissions…", "Quyền…"), action: #selector(openPermissionsFromMenu), keyEquivalent: "")
        if AppControl.missing > 0 { general.badge = NSMenuItemBadge(count: AppControl.missing) }
        AppControl.snapshot { _ in }   // fresh count for the next time the menu opens
        m.addItem(withTitle: Release.menu.title, action: #selector(updateFromMenu), keyEquivalent: "")
        m.addItem(withTitle: L("About Dev Buddy", "Giới thiệu Dev Buddy"), action: #selector(openAboutFromMenu), keyEquivalent: "")
        m.addItem(withTitle: L("Turn Off Completely…", "Tắt hẳn…"), action: #selector(turnOffCompletely), keyEquivalent: "")
        m.addItem(withTitle: L("Quit Dev Buddy", "Thoát Dev Buddy"), action: #selector(quitFromMenu), keyEquivalent: "")
        for i in m.items where i.action != nil { i.target = self }
        item.menu = m
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// "Scan Speed" submenu: refresh interval, and how often network/disk are read while the panel is closed.
    func scanSpeedItem() -> NSMenuItem {
        let item = NSMenuItem(title: L("Scan Speed", "Tốc độ quét"), action: nil, keyEquivalent: ""), sub = NSMenu()
        sub.addItem(withTitle: L("Refresh CPU & RAM", "Làm mới CPU và RAM"), action: nil, keyEquivalent: "").isEnabled = false
        for v in Self.statsIntervals {
            let i = sub.addItem(withTitle: L("Every \(Int(v)) s", "Mỗi \(Int(v)) giây") + (v == 2 ? L(" (default)", " (mặc định)") : ""), action: #selector(setStatsInterval(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = v; i.state = v == statsInterval ? .on : .off; i.indentationLevel = 1
        }
        sub.addItem(.separator())
        sub.addItem(withTitle: L("Network & Disk While Closed", "Mạng và ổ đĩa khi đóng bảng"), action: nil, keyEquivalent: "").isEnabled = false
        for (v, title) in Self.closedChoices {
            let i = sub.addItem(withTitle: title() + (v == 10 ? L(" (default)", " (mặc định)") : ""), action: #selector(setClosedEvery(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = v; i.state = v == closedEvery ? .on : .off; i.indentationLevel = 1
        }
        item.submenu = sub
        return item
    }

    /// "Work Mode" submenu: Normal / Remote / Custom, and only what needs you (the bag and lock warnings, AWDL back on, a note).
    /// The details live in Settings › Work mode under Custom.
    func workModeItem() -> NSMenuItem {
        let w = WorkMode.shared
        if !w.busy { w.refresh(notify: false) }   // for the AWDL line next time; reading takes ≈0.3 s
        let names = ["normal": L("Normal", "Bình thường"), "remote": L("Remote", "Từ xa"), "custom": L("Custom", "Tuỳ chỉnh")]
        let item = NSMenuItem(title: L("Work Mode: ", "Chế độ làm việc: ") + (names[w.mode] ?? ""), action: nil, keyEquivalent: ""), sub = NSMenu()
        if w.awdlBack { item.badge = NSMenuItemBadge(count: 1) }
        func add(_ title: String, _ action: Selector?, id: String? = nil) {
            let i = sub.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self; i.representedObject = id; i.state = id == w.mode ? .on : .off
            if action == nil || w.busy { i.isEnabled = false }
        }
        if w.busy { add(L("Switching…", "Đang chuyển…"), nil) }
        for id in ["normal", "remote", "custom"] { add(names[id] ?? id, #selector(workPick(_:)), id: id) }
        if let note = w.note { add(note, nil) }
        if w.awdlBack { add(L("AWDL is back on. Turn It Off…", "AWDL đã bật lại. Tắt đi…"), #selector(workAwdlOff)) }
        if w.lockOnce { add("⚠︎ " + L("Lock once (⌃⌘Q) to bring automatic lock back", "Khoá máy một lần (⌃⌘Q) để tự khoá chạy lại"), nil) }
        if w.stillLocks { add(L("This Mac Still Locks by Itself…", "Máy vẫn tự khoá…"), #selector(openWorkSettings)) }
        if w.lockStopped { add("⚠︎ " + L("No automatic lock. Lock by hand: ⌃⌘Q", "Máy không tự khoá. Khoá bằng tay: ⌃⌘Q"), nil) }
        if w.isRemote { add("⚠︎ " + L("Do not put the Mac in a bag.", "Đừng cho máy vào túi."), nil) }
        sub.addItem(.separator())
        add(L("Settings…", "Cài đặt…"), #selector(openWorkSettings))
        item.submenu = sub
        return item
    }
    @objc func workPick(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, id != WorkMode.shared.mode else { return }
        WorkMode.shared.set(mode: id)
    }
    @objc func workAwdlOff() { WorkMode.shared.awdlOff() }
    @objc func openWorkSettings() { runInPage("setSec = 'work'; goTab('set')"); show(via: "menu") }

    @objc func setStatsInterval(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? TimeInterval else { return }
        statsInterval = v; restartStatsTimer()
    }

    @objc func setClosedEvery(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? TimeInterval else { return }
        closedEvery = v
    }

    @objc func openFromMenu() { show(via: "menu", home: true) }
    @objc func toggleBuddy() { buddy.set(on: !buddy.isOn) }
    @objc func openPermissionsFromMenu() { openPermissions(via: "menu") }
    /// Settings › Permissions: every permission in one list (Tools/Permissions.swift).
    func openPermissions(via: String) { runInPage("setSec = 'perm'; goTab('set')"); show(via: via) }
    /// Settings › About: what Dev Buddy is and everything it put on this Mac.
    @objc func openAboutFromMenu() { openAbout(via: "menu") }
    func openAbout(via: String) { runInPage("setSec = 'about'; goTab('set')"); show(via: via) }
    /// The line of the menu and the notification's button: checks, or downloads what is out. Settings › About shows how it goes.
    @objc func updateFromMenu() {
        openAbout(via: "update")
        if Release.step == .idle { Release.act(Release.menu.checks ? "check" : "get") }
    }
    /// Personal › Notifications.
    func openNotices(via: String) { runInPage("noticeSide = 'set'; goTab('notice')"); show(via: via) }
    /// Settings › General: permissions, Open at Login, Quit.
    func openGeneral(via: String) {
        runInPage("setSec = 'app'; goTab('set')")
        show(via: via)
    }

    @objc func turnOffCompletely() {
        let a = NSAlert()
        a.messageText = L("Turn Dev Buddy off completely?", "Tắt hẳn Dev Buddy?")
        a.informativeText = L("The app, the NOW server and the Mac Health readings stop, and stay off after a restart. Tools that use NOW's port lose it.\n\nTo turn everything back on: press ⌘Space, type Dev Buddy, press Return.",
                              "App, server NOW và phần đo sức khoẻ máy đều dừng, khởi động lại máy cũng không tự chạy. Công cụ đang dùng cổng của NOW sẽ mất kết nối.\n\nMuốn bật lại tất cả: bấm ⌘Space, gõ Dev Buddy, bấm Return.")
        a.addButton(withTitle: L("Turn Off", "Tắt hẳn"))
        a.addButton(withTitle: L("Cancel", "Huỷ"))
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        AppControl.turnOff {
            let e = NSAlert()
            e.messageText = L("A background service didn't stop", "Có dịch vụ nền chưa dừng")
            e.informativeText = L("Dev Buddy is still open. Try again in a few seconds.", "Dev Buddy vẫn đang mở. Hãy thử lại sau vài giây.")
            e.runModal()
        }
    }
    @objc func openSystemTab() { switchTab("sys"); show(via: "menu") }
    @objc func reload() { web.reloadFromOrigin() }
    @objc func toggleLogin() {
        // The same switch as Settings › General: it also sends you to System Settings when macOS waits for an OK.
        if let error = AppControl.setLogin(SMAppService.mainApp.status != .enabled) {
            let a = NSAlert(); a.messageText = error; a.runModal()
        }
    }

    // Accessory apps get no visible menu bar, but a main menu is still needed for ⌘C/⌘V/⌘A/⌘Z to reach the web view.
    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Close", action: #selector(quitKey), keyEquivalent: "q").target = self
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(closePopoverFromMenu), keyEquivalent: "w").target = self
        edit.addItem(withTitle: "Reload", action: #selector(reload), keyEquivalent: "r").target = self
        NSApp.mainMenu = main
    }
    // `DevTools --selftest`: load the page, round-trip the clipboard bridge, print the result and quit.
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        if w === nowWeb { if w.url?.scheme != "about" { revealNowView() }; return }
        guard w === web else { return }
        loaded = true
        if let typed = panelTyped, let json = jsLiteral([typed]) {
            panelTyped = nil
            web.evaluateJavaScript("panelRestore(\(json)[0])")
        }
        if let t = pendingTab { pendingTab = nil; switchTab(t) }
        if let js = pendingJS { pendingJS = nil; web.evaluateJavaScript(js) }
        if showWhenLoaded { showWhenLoaded = false; show(via: viaWhenLoaded); viaWhenLoaded = "launch" }
        else if !popover.isShown { sleepPanelSoon() }   // opened silently at login
        if popover.isShown { w.evaluateJavaScript("nowPanelShown(true)") }
        pushStatsToPage()
        pushNowAlertToPage()
        if let i = CommandLine.arguments.firstIndex(of: "--probe-now") { probeNow(w, png: CommandLine.arguments.dropFirst(i + 1).first); return }
        if CommandLine.arguments.contains("--probe-lang") { probeLang(w); return }
        if let i = CommandLine.arguments.firstIndex(of: "--probe-tab") {
            let args = Array(CommandLine.arguments.dropFirst(i + 1))
            probeTab(w, tab: args.first ?? "sys", png: args.dropFirst().first); return
        }
        guard selfTest else { return }
        // Static markup with no Vietnamese entry in VI_STATIC (index.html); brand words like CPU or JSON are expected here.
        w.evaluateJavaScript("JSON.stringify({ lang: LANG, missing: STATIC_MISSING })") { r, e in print("i18n:", r ?? e as Any) }
        // Two samples (≥ 2 s) are needed before rates exist: push, then read back what the System tab shows.
        refreshStats()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [self] in
            refreshStats(); pushStatsToPage()
            w.evaluateJavaScript("[...document.querySelectorAll('#sys .big, #sys [data-rx], #sys [data-tx], #sys [data-rd], #sys [data-wr], #sysHost, #sys .kv .val, #sys .pill, #sys [data-m=swap] b, #xr text')].map(e => e.textContent).filter(Boolean).join(' | ')") { r, e in
                print("system:", r ?? e as Any)
            }
        }
        let js = "await new Promise(r => setTimeout(r, 2600)); await navigator.clipboard.writeText('devtools-selftest'); " +
                 "const rx = document.querySelector('#rxPat'), tx = document.querySelector('#rxText'); " +
                 "tx.value = 'a'.repeat(40) + 'b'; rx.value = '(a|aa)+$'; rx.dispatchEvent(new Event('input')); " +
                 "await new Promise(r => setTimeout(r, 4000)); " +
                 "return [document.title, typeof tick, await navigator.clipboard.readText(), " +
                 "'regex ' + (window.webkit?.messageHandlers?.rx ? 'bridge' : rxNoWorker ? 'inline' : 'worker') + ': ' + document.querySelector('#rxOut').innerText.slice(0, 60)].join(' | ')"
        let saved = NSPasteboard.general.string(forType: .string)
        w.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { [self] r in
            print("selftest:", (try? r.get()) as Any)
            // Clipboard stack: the page's writeText above went through the pasteboard, so the watcher must have it.
            let titles = (clipController.snapshot()["items"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
            print("clip:", titles.contains("devtools-selftest") ? "recorded, the History tab has the new clip" : "the new clip is MISSING", "·", titles.count, "clips")
            NSPasteboard.general.clearContents()
            if let saved { NSPasteboard.general.setString(saved, forType: .string) }
            // Open ports: the advice for each listener, and a real HTTP probe from inside the bundle (ATS applies here).
            DispatchQueue.global().async {
                let rows = Ports.list()
                print("ports:", rows.count, "ports ·", rows.filter { $0.dev }.map { "\($0.port) \(PortAdvice.assess($0.facts).level.rawValue)" }.joined(separator: ", "))
                Ports.probe(port: 4400) { r in
                    print("probe 4400:", r["status"].map { "HTTP \($0)" } ?? "no answer (\(r["error"] ?? "-"))", r["title"] ?? "")
                    exit(0)
                }
            }
        }
    }
    /// `DevTools --probe-lang`: press the panel's language button the way a click does (the page posts to the
    /// `lang` handler), wait for the reload, print what both languages show, then restore the saved choice and quit.
    var langProbe: (step: Int, saved: Any?) = (0, nil)
    func probeLang(_ w: WKWebView) {
        if langProbe.step == 0 { langProbe.saved = UserDefaults.standard.object(forKey: Lang.key) }
        let js = "JSON.stringify({ lang: LANG, html: document.documentElement.lang, hash: location.hash, " +
                 "tab: document.querySelector('#subnav a[data-tab=ts]').textContent.trim(), button: document.querySelector('#set-lang [aria-checked=true]').textContent.trim(), missing: STATIC_MISSING })"
        w.evaluateJavaScript(js) { [self] r, e in
            print("probe-lang \(langProbe.step):", r ?? e as Any, "· menu:", languageItem().title, "· native:", L("Copy", "Chép"))
            if langProbe.step == 0 {
                langProbe.step = 1
                w.evaluateJavaScript("location.hash = '#json'; document.querySelector('#set-lang [data-lang=\"' + (LANG === 'vi' ? 'en' : 'vi') + '\"]').click()")
            } else {
                if let v = langProbe.saved { UserDefaults.standard.set(v, forKey: Lang.key) } else { UserDefaults.standard.removeObject(forKey: Lang.key) }
                exit(0)
            }
        }
    }
    /// A NOW page that fails to load still comes up, showing WebKit's error, rather than leaving the tab blank.
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { if w === nowWeb { revealNowView() } }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { if w === nowWeb { revealNowView() } }
    /// `DevTools --probe-now [file.png]`: open the NOW tab off-screen, print what the page shows after 5 s,
    /// save a snapshot of the web view, then quit. The panel cannot be captured from a terminal, this can.
    func probeNow(_ w: WKWebView, png: String?) {
        w.evaluateJavaScript("setTab('now'); nowPanelShown(true)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            let js = "JSON.stringify({ tab: document.body.dataset.tab, nav: !$('#navNow').hidden, live: nowLive, " +
                     "msg: $('#nowState').hidden ? null : $('#nowMsg').textContent })"
            w.evaluateJavaScript(js) { r, e in
                print("probe-now:", r ?? e as Any, "· view:", self.nowWeb.map { "\($0.isHidden ? "hidden" : "shown") \($0.frame) \($0.url?.absoluteString ?? "-")" } ?? "none")
                (self.nowWeb.flatMap { $0.isHidden ? nil : $0 } ?? w).savePNG(png) { exit(0) }
            }
        }
    }

    /// `DevTools --probe-tab sys [file.png]`: open a tab as if the panel were shown, wait for two stat samples,
    /// print page errors and layout, save a snapshot of the web view, then quit.
    func probeTab(_ w: WKWebView, tab: String, png: String?) {
        // -probe.width 420 -probe.height 1700: a long page whole, or the page at a narrow window.
        let d = UserDefaults.standard, wide = d.double(forKey: "probe.width"), high = d.double(forKey: "probe.height")
        if wide > 0 || high > 0 {
            w.translatesAutoresizingMaskIntoConstraints = true
            w.setFrameSize(NSSize(width: wide > 0 ? wide : w.frame.width, height: high > 0 ? high : w.frame.height))
        }
        w.evaluateJavaScript("window.__errs = []; addEventListener('error', e => __errs.push(e.message + ' @' + e.lineno + ' ' + (e.error?.stack || ''))); " +
                             "for (const n of ['setStats', 'nowPanelShown', 'setPublicIP']) { const f = window[n]; if (f) window[n] = (...a) => { try { return f(...a) } catch (err) { __errs.push(n + ': ' + err.message + ' ' + (err.stack || '').slice(0, 400)) } } } " +
                             "try { setTab('\(tab)'); nowPanelShown(true) } catch (err) { __errs.push('setTab: ' + err.message + ' ' + err.stack) }")
        refreshStats(); sampleSensors(); pushStatsToPage()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in sampleSensors() }   // load, clock and power need two readings
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [self] in
            refreshStats(); pushStatsToPage()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                // A web view that is never on screen does not run CSS animations: the tab would stay at the fade's opacity 0.
                w.evaluateJavaScript("document.getElementById('\(tab)').style.animation = 'none'")
                let js = "JSON.stringify({ tab: document.body.dataset.tab, errs: __errs, h: document.getElementById('\(tab)')?.getBoundingClientRect().height, " +
                         "vis: getComputedStyle(document.getElementById('\(tab)')).display, now: !!(window.nowLive), " +
                         "op: [...document.querySelectorAll('#content, #\(tab), #\(tab) > *')].slice(0, 6).map(e => (e.id || e.className) + ':' + getComputedStyle(e).opacity + '/' + getComputedStyle(e).visibility + '/' + Math.round(e.getBoundingClientRect().top)), " +
                         "at: (document.elementFromPoint(500, 200)?.outerHTML || '').slice(0, 120), scroll: document.getElementById('content').scrollTop })"
                w.evaluateJavaScript(js) { r, e in
                    print("probe-tab:", r ?? e as Any, "· now view:", self.nowWeb.map { $0.isHidden ? "hidden" : "shown" } ?? "none",
                          "· habits view:", self.habitTab.web.map { $0.isHidden ? "hidden" : "shown \($0.url?.absoluteString ?? "-")" } ?? "none")
                    // The Habits tab draws in its own view over the page: that is the picture to keep, and the page
                    // (rail and column) goes beside it as <png>-panel.png.
                    if tab == "habits", let page = self.habitTab.web {
                        page.savePNG(png) { w.savePNG(png?.replacingOccurrences(of: ".png", with: "-panel.png")) { exit(0) } }
                    } else {
                        w.savePNG(png) { exit(0) }
                    }
                }
            }
        }
    }

    // devtools://json and devtools://timestamp (used by the widget) open the panel on that tab.
    var loaded = false
    var pendingTab: String?
    var showWhenLoaded = false
    @objc func handleURL(_ e: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = e.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let u = URL(string: s) else { return }
        // devtools://buddy/done?code=$?&title=…: a command you ran is finished. The buddy says so; the panel stays shut.
        if u.host == "buddy" { DispatchQueue.main.async { [self] in MainActor.assumeIsolated { buddy.done(u) } }; return }
        // devtools://work-mode: Settings › Work mode.
        if u.host == "work-mode" { DispatchQueue.main.async { [self] in openWorkSettings() }; return }
        let tab = ["dev": "dev", "json": "json", "encode": "enc", "chain": "chain", "generate": "gen", "youtube": "yt", "commands": "cmd", "system": "sys", "ports": "ports", "health": "health", "clip-settings": "clipset", "now": "now", "habits": "habits", "home": "home", "characters": "cast", "today": "habittoday", "week": "habitweek"][u.host ?? ""] ?? "ts"
        DispatchQueue.main.async { [self] in
            switchTab(tab)
            show(via: "url")
        }
    }
    func switchTab(_ t: String) { if loaded { web.evaluateJavaScript("setTab('\(t)')") } else { pendingTab = t } }
    /// Now, or as soon as the page is loaded.
    /// An agent, or an undo of one, changed something: the screens that show it read again.
    private func agentChanged(_ area: AgentLog.Area) {
        guard loaded else { return }
        switch area {
        case .habits: web.evaluateJavaScript("window.ntLoad && ntLoad()")
        case .characters: web.evaluateJavaScript("window.appLoad && appLoad()")
        case .follows: break   // the buddy's own list reads what BuddyOutside tells it
        }
    }

    func runInPage(_ js: String) { if loaded { web.evaluateJavaScript(js) } else { pendingJS = js } }

    /// The panel on one part of Settings.
    func openSettings(_ part: String) {
        guard let p = jsLiteral([part]) else { return }
        show(via: "settings")
        runInPage("setSec = \(p)[0]; goTab('set')")
    }
    /// Fills a page tool with a value (window.openFromApp in index.html). The value goes in as a JSON string literal.
    func openTool(_ tool: String, _ value: String) {
        guard let args = jsLiteral([tool, value]) else { return }
        show(via: "decodePanel")
        runInPage("window.openFromApp && openFromApp(...\(args))")
    }
    var pendingJS: String?

    @objc func closePopoverFromMenu() { closePopover(reason: "cmdW") }

    private var terminalKey: HotKey?
    /// ⌥⌘ touched alone, then a flick: Terminal, History or this panel, and down to leave it again. Off until switched on.
    private let flick = FlickSign()
    private func startFlick() {
        flick.elsewhere = { CopyRules.viewers.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? "") }
        flick.hasBack = { [weak self] in self.map { $0.popover.isShown || $0.clipController.historyShown || TermWindow.isFront } ?? false }
        flick.onPick = { [weak self] way in
            guard let self else { return }
            UsageLog.shared.log("hotkey.flick", ["to": way.rawValue])
            switch way {
            case .up: self.closePopover(reason: "terminal"); TermWindow.comeFrom(); TermWindow.open()
            case .left: self.clipController.openHistory()
            case .right: if !self.popover.isShown { self.show(via: "hotkey", home: true) }
            case .down:   // the thing on top first
                if self.popover.isShown { self.closePopover(reason: "flick") }
                else if self.clipController.historyShown { self.clipController.closeHistory() }
                else { TermWindow.goBack() }
            }
        }
        flick.apply()
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ctx in
            // Only ⌃⌥T ('DEVT'): the clipboard hotkeys ('CLST') have their own handler.
            var key = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard key.signature == OSType(0x44455654) else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<AppDelegate>.fromOpaque(ctx!).takeUnretainedValue()
            DispatchQueue.main.async { me.toggle(via: "hotkey"); if me.popover.isShown { me.did("open") } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        _ = registerOpen(HotkeyPrefs.binding(HotkeyPrefs.open))
        _ = bindTerminal()
    }

    /// The terminal's chord as it is saved now. False: macOS or another app has it.
    private func bindTerminal() -> Bool {
        terminalKey = nil
        guard HotkeyPrefs.isOn(HotkeyPrefs.terminal) else { return true }
        let b = HotkeyPrefs.binding(HotkeyPrefs.terminal)
        terminalKey = HotKey(id: 44, keyCode: b.keyCode, modifiers: b.carbonMods) { [weak self] in
            MainActor.assumeIsolated { self?.toggleTerminal() }
        }
        return terminalKey != nil
    }
    func toggleTerminal() {
        UsageLog.shared.log("hotkey.terminal")
        closePopover(reason: "terminal")
        TermWindow.toggle()
    }

    /// Install the open-panel chord. The caller has already unregistered the previous one.
    private func registerOpen(_ binding: HotkeyBinding) -> Bool {
        guard HotkeyPrefs.isOn(HotkeyPrefs.open) else { return true }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x44455654), id: 1) // 'DEVT'
        let status = RegisterEventHotKey(binding.keyCode, binding.carbonMods, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        if StepBack.on { UnregisterEventHotKey(ref); return true }   // free, and taken when the other Mac's window is gone
        hotKey = ref
        return true
    }
    /// Another Mac's window came to the front, or left it (Tools/StepBack.swift).
    func steppedBack(_ on: Bool) {
        flick.apply(on: FlickSign.isOn && !on)   // both out of KeyLoop meanwhile, and in again
        clipController.steppedBack()
        on ? HotKey.pause() : HotKey.resume()
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        if !on { _ = registerOpen(HotkeyPrefs.binding(HotkeyPrefs.open)) }
    }
    /// Shortcuts from the other Mac (Sync/SyncSettings.swift). All are let go of first, so that two can trade places; one that
    /// another app has on this Mac ends up off here.
    func takeKeys(_ all: [String: (HotkeyBinding, Bool)]) {
        let new = all.filter { HotkeyPrefs.binding($0) != $1.0 || HotkeyPrefs.isOn($0) != $1.1 }
        let loose = new.filter { HotkeyPrefs.switchable.contains($0.key) }
        for (id, b) in loose { HotkeyPrefs.set(id, on: false); _ = switched(id); HotkeyPrefs.save(id, b.0) }
        for (id, b) in new where loose[id] == nil { _ = rebind(id, to: b.0) }
        for (id, b) in loose where b.1 && !HotkeyPrefs.conflicts(id, b.0) {
            HotkeyPrefs.set(id, on: true)
            if !switched(id) { HotkeyPrefs.set(id, on: false); _ = switched(id) }
        }
        AppSettings.setHotkeys(HotkeyPrefs.snapshot())
        web.evaluateJavaScript("window.APP_HOTKEYS = \(Self.hotkeyJSON()); if (window.loadHot) { HOT = loadHot(); paintKeys() }")
    }
    func takeFlick(_ on: Bool) { FlickSign.isOn = on; flick.apply(on: on && !StepBack.on) }
    func takeBar(_ look: MenuBarLook) {
        barLook = look; look.save()
        if netDiskDue() { sampleNetAndDisk() }
        updateStatusImage()
    }

    /// Swap the open-panel chord. A rejection from macOS puts the previous chord back and saves nothing.
    private func tryRebindOpen(_ next: HotkeyBinding) -> Bool {
        let previous = HotkeyPrefs.binding(HotkeyPrefs.open)
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        if registerOpen(next) {
            HotkeyPrefs.save(HotkeyPrefs.open, next)
            updateStatusImage()
            return true
        }
        _ = registerOpen(previous)
        return false
    }

    private func applyHotkey(_ body: [String: Any]) -> [String: Any] {
        if let on = body["flick"] as? Bool {
            FlickSign.isOn = on; flick.apply()
            return ["ok": true, "reason": "ok", "flick": on]
        }
        let resetting = body["reset"] as? String
        let id = resetting ?? (body["id"] as? String) ?? ""
        if body["quiet"] != nil {   // the four that are easy to forget, in one press
            for id in HotkeyPrefs.optional { HotkeyPrefs.set(id, on: false); _ = switched(id) }
            return ["ok": true, "reason": "ok", "hotkeys": HotkeyPrefs.snapshot()]
        }
        guard HotkeyPrefs.ids.contains(id) else { return ["ok": false, "reason": "bad"] }
        if let on = body["on"] as? Bool, HotkeyPrefs.switchable.contains(id) {
            HotkeyPrefs.set(id, on: on)
            let ok = switched(id)
            if !ok { HotkeyPrefs.set(id, on: false) }
            return ["ok": ok, "reason": ok ? "ok" : "taken", "hotkeys": HotkeyPrefs.snapshot()]
        }
        let next = resetting != nil ? HotkeyPrefs.fallback(id) : HotkeyPrefs.parse(body)
        guard let next else { return ["ok": false, "reason": "bad"] }
        if HotkeyPrefs.conflicts(id, next) {
            return ["ok": false, "reason": "same", "hotkeys": HotkeyPrefs.snapshot()]
        }
        let wasOff = resetting == nil && !HotkeyPrefs.isOn(id)   // new keys for one that is off switch it on
        if wasOff { HotkeyPrefs.set(id, on: true) }
        let ok = rebind(id, to: next)
        if !ok, wasOff { HotkeyPrefs.set(id, on: false); _ = switched(id) }
        if ok { AppSettings.setHotkeys(HotkeyPrefs.snapshot()) }
        return ["ok": ok, "reason": ok ? "ok" : "taken", "hotkeys": HotkeyPrefs.snapshot()]
    }

    /// Registers or lets go of a shortcut after its switch moved.
    private func switched(_ id: String) -> Bool {
        switch id {
        case HotkeyPrefs.open:
            if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
            let ok = registerOpen(HotkeyPrefs.binding(id))
            updateStatusImage()
            return ok
        case HotkeyPrefs.send: return buddy.rebindSwitchedSend()
        case HotkeyPrefs.terminal: return bindTerminal()
        default: return clipController.rebindSwitched(id)
        }
    }

    private func handleCfg(_ body: [String: Any]) -> [String: Any] {
        if body["read"] as? Bool == true {
            return [
                "ok": true,
                "gatewayPort": AppSettings.gatewayPort,
                "mcpUrl": AppSettings.mcpURL,
                "running": nowBadge.live,   // last badge poll reached the server
            ]
        }
        if let theme = body["theme"] as? String {
            guard AppSettings.themes.contains(theme) else { return ["ok": false, "error": "theme"] }
            AppSettings.setTheme(theme)
            DispatchQueue.main.async { [weak self] in self?.restylePanel() }   // after the page has its answer
            return ["ok": true]
        }
        if body["restart"] as? String == "gateway" {
            NowClient.restartServer { [weak self] in self?.refreshNowBadge() }
            return ["ok": true]
        }
        if body["save"] as? Bool == true {
            guard let gateway = intField(body["gatewayPort"]) else {
                return ["ok": false, "error": "port"]
            }
            return AppSettings.setGatewayPort(gateway)
        }
        return ["ok": false]
    }

    private func intField(_ raw: Any?) -> Int? {
        if let n = raw as? Int { return n }
        if let n = raw as? NSNumber { return n.intValue }
        return nil
    }

    /// File settings đổi từ MCP hoặc từ một lần ghi khác. Không ghi lại file.
    private func applyLive(_ stored: AppSettings.Stored) {
        if let hotkeys = stored.hotkeys { applyStoredHotkeys(hotkeys) }
        if let raw = stored.language, let lang = Lang(rawValue: raw), lang != Lang.current {
            Lang.current = lang
            relang()
            return
        }
        if let theme = stored.theme, AppSettings.themes.contains(theme), let json = jsLiteral([theme]) {
            web.evaluateJavaScript("window.paintTheme && paintTheme(\(json)[0], false)")
            restylePanel()
        }
    }

    /// Saves the shortcut and registers it with whoever answers it. false: macOS or another app has it, the old one stays.
    private func rebind(_ id: String, to next: HotkeyBinding) -> Bool {
        switch id {
        case HotkeyPrefs.open: return tryRebindOpen(next)
        case HotkeyPrefs.clip, HotkeyPrefs.translate, HotkeyPrefs.speak: return clipController.tryRebind(id, to: next)
        case HotkeyPrefs.send: return buddy.tryRebindSend(next)
        case HotkeyPrefs.terminal:
            let before = HotkeyPrefs.binding(id)
            HotkeyPrefs.save(id, next)
            if bindTerminal() { return true }
            HotkeyPrefs.save(id, before); _ = bindTerminal()
            return false
        default: HotkeyPrefs.save(id, next); return true   // the command bar's: the page listens for it
        }
    }

    private func applyStoredHotkeys(_ raw: [String: [String: Any]]) {
        for id in HotkeyPrefs.ids {
            guard let body = raw[id], let next = HotkeyPrefs.parse(body) else { continue }
            if HotkeyPrefs.binding(id) == next { continue }
            if HotkeyPrefs.conflicts(id, next) { continue }
            _ = rebind(id, to: next)
        }
        web.evaluateJavaScript("window.APP_HOTKEYS = \(Self.hotkeyJSON()); if (window.loadHot) { HOT = loadHot(); paintKeys() }")
    }

    private static func hotkeyJSON() -> String { jsLiteral(HotkeyPrefs.snapshot()) ?? "{}" }
}

/// A JSON array or object as text to paste into a script. Nil when a value has no JSON form.
private func jsLiteral(_ value: Any) -> String? {
    (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) }
}

private extension WKWebView {
    func savePNG(_ path: String?, then: @escaping () -> Void) {
        takeSnapshot(with: nil) { img, _ in
            if let path, let img, let tiff = img.tiffRepresentation,
               let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: path))
            }
            then()
        }
    }
}
