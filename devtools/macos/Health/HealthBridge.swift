import AppKit
import UserNotifications
import WebKit

/// Page → app messages from Máy › Sức khoẻ.
///   "summary"         a fresh reading (not stored) with the stored history: rates, alerts, 30 daily points
///   {collect: true}   take a reading now and store it (as the LaunchAgent does), then the summary
///   {install: true}   turn on automatic readings (LaunchAgent + ~/.local/bin/mac-health), then the summary
///   {config: true}    open the limits file in the default editor
///   {open: "battery"|"activity"}   System Settings › Battery, or Activity Monitor
///   {run: "batt"|"smartctl"}        Terminal running that tool's fixed install command
final class HealthBridge: NSObject, WKScriptMessageHandlerWithReply {
    override init() {
        super.init()
        Self.listen()   // no question at launch: turning readings on is the moment to ask (Tools/Permissions.swift)
    }

    /// Alerts from the agent (or `mac-health`), shown from here where the permission applies. The result goes to
    /// the agent's log, so `mac-health notify-test` can be checked there.
    nonisolated(unsafe) static var listening = false
    static func listen() {
        guard !listening else { return }
        listening = true
        DistributedNotificationCenter.default().addObserver(forName: HealthCLI.alertNote, object: nil, queue: nil) { n in
            guard let json = n.userInfo?["alerts"] as? String,
                  let alerts = try? JSONDecoder().decode([HealthAlert].self, from: Data(json.utf8)) else { return }
            DispatchQueue.global(qos: .utility).async {
                let line = Data(("[app] " + HealthCLI.post(alerts)).utf8)
                let log = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/DevTools-mac-health.log")
                if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line); try? h.close() }
                else { try? line.write(to: log) }
            }
        }
    }

    /// The agent runs in the background, where macOS cannot ask "Allow notifications?". The menu bar app asks
    /// instead, when readings are switched on and only if macOS never asked; the alerts then show as Dev Tools.
    static func askNotifications() {
        if Permissions.state(.notifications) == .ask { Permissions.request(.notifications) }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let body = m.body as? [String: Any]
        if body?["config"] != nil {
            HealthStore.ensureConfig()
            NSWorkspace.shared.open(HealthStore.configURL)
            return replyHandler(true, nil)
        }
        // The "Do it now" buttons of the page. Only these fixed targets; the page cannot pass a path or a command.
        if let target = body?["open"] as? String {
            return replyHandler(Self.open(target), nil)
        }
        if let tool = body?["run"] as? String {
            return replyHandler(Self.runInTerminal(tool), nil)
        }
        let collect = body?["collect"] != nil, install = body?["install"] != nil
        guard collect || install || (m.body as? String) == "summary" else { return replyHandler(nil, "unknown message") }
        DispatchQueue.global(qos: .userInitiated).async {
            if install { _ = HealthCLI.install(); DispatchQueue.main.async { Self.askNotifications() } } else if collect { _ = HealthCLI.collect() }
            let s = Self.summary()
            DispatchQueue.main.async { replyHandler(s, nil) }
        }
    }

    /// System Settings › Battery, or Activity Monitor (to find what heats the Mac or fills RAM).
    static func open(_ target: String) -> Bool {
        switch target {
        case "battery":
            guard let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") else { return false }
            return NSWorkspace.shared.open(url)
        case "activity":
            guard let at = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return false }
            NSWorkspace.shared.openApplication(at: at, configuration: NSWorkspace.OpenConfiguration())
            return true
        default: return false
        }
    }

    /// Opens Terminal running one fixed install: Homebrew asks nothing, `sudo` asks the user for their password there.
    static let installScripts = [
        "smartctl": "brew install smartmontools",
        "batt": "brew install batt && sudo brew services start batt && batt limit 80",
    ]
    static func runInTerminal(_ tool: String) -> Bool {
        guard let cmd = installScripts[tool],
              let term = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return false }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("devtools-health-\(tool).command")
        let body = "#!/bin/zsh -l\nclear\necho '$ \(cmd)'\n\(cmd)\necho\necho 'Xong. Quay lại Dev Tools, bấm Đo ngay.'\nexec zsh -l\n"
        guard (try? body.write(to: script, atomically: true, encoding: .utf8)) != nil,
              (try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)) != nil else { return false }
        NSWorkspace.shared.open([script], withApplicationAt: term, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    static func summary() -> [String: Any] {
        let store = HealthStore(), t = HealthStore.loadThresholds()
        var fresh = HealthCollect.sample()
        let prev = store?.state("procWritten", as: [String: Double].self)
        _ = HealthCollect.fillProcesses(&fresh, previous: prev ?? [:], firstRun: prev == nil)
        let stored = store?.samples(since: fresh.ts - 31 * HealthRules.day) ?? []
        let history = stored + [fresh]
        let d = HealthRules.derive(history)
        func json<T: Encodable>(_ v: T) -> Any { (try? JSONEncoder().encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull() }
        func opt(_ v: Double?) -> Any { v ?? NSNull() }
        // The processes that wrote most come from the last stored reading: its numbers cover a whole interval.
        var sample = json(fresh) as? [String: Any] ?? [:]
        if let last = stored.last, !last.topWrite.isEmpty { sample["topWrite"] = json(last.topWrite); sample["topWriteSince"] = last.ts }
        let days = HealthRules.daily(history).suffix(30).map { x -> [String: Any] in
            ["day": x.day, "swapMax": x.swapUsedMaxGB, "swapOut": x.swapOutGB, "written": opt(x.ssdWrittenGB),
             "used": x.percentUsed.map { $0 as Any } ?? NSNull(), "cap": x.maxCapacity.map { $0 as Any } ?? NSNull(), "n": x.samples]
        }
        let labels = Dictionary(fresh.topRAM.map { ($0.app, HealthRules.appLabel($0.app)) }, uniquingKeysWith: { a, _ in a })
        return [
            "sample": sample,
            "derived": [
                "ssdPerDay": opt(d.ssdWriteGBPerDay), "ssdPerPowerHour": opt(d.ssdWriteGBPerPowerHour),
                "ssdLifetimePerPowerHour": opt(d.ssdLifetimeGBPerPowerHour), "swapOutPerDay": opt(d.swapOutGBPerDay),
                "ssdAvgPerDay": opt(d.ssdAvgGBPerDay), "ssdAvgDays": opt(d.ssdAvgDays), "ssdDaysLeftByWrites": opt(d.ssdDaysLeftByWrites),
                "ssdDaysLeft": opt(d.ssdDaysLeft), "ssdPowerHoursLeft": opt(d.ssdPowerHoursLeft),
                "wear30d": d.ssdWear30d.map { ["delta": $0.delta, "days": $0.days] as Any } ?? NSNull(),
                "batteryDropPerMonth": opt(d.batteryDropPerMonth),
            ],
            "alerts": json(HealthRules.alerts(history, t)),
            "days": days,
            "limits": json(t),
            "appLabels": labels.merging([HealthRules.vmKey: HealthRules.vmApp]) { a, _ in a },
            "readings24h": store?.count(since: fresh.ts - HealthRules.day) ?? 0,
            "readings": stored.count,
            "firstReading": stored.first?.ts ?? NSNull(),
            "agent": FileManager.default.fileExists(atPath: HealthCLI.agentURL.path),
            "command": HealthCLI.commandURL.path,
        ]
    }
}
