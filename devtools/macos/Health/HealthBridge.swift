import AppKit
import UserNotifications
import WebKit

/// Page → app messages from Máy › Sức khoẻ.
///   "summary"         a fresh reading (not stored) with the stored history: rates, alerts, 30 daily points
///   "apps"            the apps using most of the processor and the graphics chip (Tools/AppLoadMeter.swift)
///   {collect: true}   take a reading now and store it (as the LaunchAgent does), then the summary
///   {install: true}   turn on automatic readings (LaunchAgent + ~/.local/bin/mac-health), then the summary
///   {config: true}    open the limits file in the default editor
///   "limits"          the limits alone: what System colours swap and the battery by
///   {limits: true, use: "personal"|"server"}   Health › Limits: every measure with its days, and what an AI would be sent
///   {setLimits: {measure: {warn, bad, on}}}    checks and saves them all or none, then the limits
///   {suggest: "ai"|"here", use}   limits suggested from this Mac's own days; nothing is saved. {suggest: "stop"} gives up
///   {open: "battery"|"activity"}   System Settings › Battery, or Activity Monitor
final class HealthBridge: NSObject, WKScriptMessageHandlerWithReply {
    /// The limits were saved: the strip, the menu bar and the panel take them at once.
    nonisolated(unsafe) static var onLimits: (() -> Void)?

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
                let log = URL(fileURLWithPath: HealthCLI.logPath)
                if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line); try? h.close() }
                else { try? line.write(to: log) }
            }
        }
    }

    /// The agent runs in the background, where macOS cannot ask "Allow notifications?". The menu bar app asks
    /// instead, when readings are switched on and only if macOS never asked; the alerts then show as Dev Buddy.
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
        if (m.body as? String) == "limits" { return replyHandler(Self.json(HealthStore.loadThresholds()), nil) }
        if let set = body?["setLimits"] as? [String: Any] {
            guard let t = HealthStore.loadThresholds().taking(set) else { return replyHandler(["error": L("These limits make no sense, so nothing was saved.", "Ngưỡng không hợp lý nên chưa lưu gì.")], nil) }
            guard HealthStore.save(t) else { return replyHandler(["error": L("Could not save the limits.", "Không lưu được ngưỡng.")], nil) }
            Self.onLimits?()
            return replyHandler(["limits": Self.json(t)], nil)
        }
        let server = body?["use"] as? String == "server"
        if body?["limits"] != nil {
            let (ai, label) = MainActor.assumeIsolated { BuddyAsk.chosen() }
            let about: [String: Any] = ["ok": ai != nil, "label": label, "name": ai?.name ?? "", "company": ai?.company ?? "", "local": ai?.stays ?? false]
            DispatchQueue.global(qos: .userInitiated).async {
                var r = Self.limitsPage(server: server); r["ai"] = about
                DispatchQueue.main.async { replyHandler(r, nil) }
            }
            return
        }
        if let how = body?["suggest"] as? String {
            MainActor.assumeIsolated { Self.suggest(how, server: server) { replyHandler($0, nil) } }
            return
        }
        if (m.body as? String) == "apps" {
            AppLoadMeter.queue.async { let r = AppLoadMeter.answer(); DispatchQueue.main.async { replyHandler(r, nil) } }
            return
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

    nonisolated static func json<T: Encodable>(_ v: T) -> Any { (try? JSONEncoder().encode(v)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull() }

    /// The stored readings of the last 31 days, and one taken now (not stored) at their end.
    nonisolated static func readings(_ store: HealthStore?) -> [HealthSample] {
        var fresh = HealthCollect.sample()
        let prev = store?.state("procWritten", as: [String: Double].self)
        _ = HealthCollect.fillProcesses(&fresh, previous: prev ?? [:], firstRun: prev == nil)
        return (store?.samples(since: fresh.ts - 31 * HealthRules.day) ?? []) + [fresh]
    }

    // MARK: Health › Limits

    /// Every measure this Mac has, with its limits, the number now and its worst of each day.
    static func limitsPage(server: Bool) -> [String: Any] {
        let h = readings(HealthStore()), t = HealthStore.loadThresholds(), standard = HealthThresholds()
        let days = HealthRules.habits(h), now = HealthRules.current(h)
        // The processor has no number here (the page knows it), the battery none while plugged in: both can still be set.
        let list = HealthMeasure.allCases.filter { now[$0] != nil || days[$0] != nil || $0 == .cpu || $0 == .batteryLow && h.last?.battery != nil }.map { m -> [String: Any] in
            ["id": m.rawValue, "warn": t[m].warn, "bad": t[m].bad, "on": t[m].on, "warn0": standard[m].warn, "bad0": standard[m].bad,
             "min": m.range.lowerBound, "max": m.range.upperBound, "step": m.step, "lower": m.lowIsWorse, "atLeast": m.atLeast, "whole": m.rounded(1.5) != 1.5,
             "now": now[m].map { $0 as Any } ?? NSNull(), "days": (days[m] ?? []).map { [$0.day, $0.value] as [Any] }]
        }
        return ["measures": list, "days": days.values.map(\.count).max() ?? 0, "need": HealthRules.enoughDays, "known": HealthSuggest.known(days).count,
                "limits": json(t), "sent": HealthSuggest.text(facts(h, days, now, t, server: server))]
    }
    nonisolated private static func facts(_ h: [HealthSample], _ days: HealthSuggest.Days, _ now: [HealthMeasure: Double], _ t: HealthThresholds, server: Bool) -> HealthSuggest.Facts {
        HealthSuggest.facts(days, now: now, t, ramGB: Int(((h.last?.ramTotal ?? 0) / HealthRules.gib).rounded()), server: server)
    }

    @MainActor private static var asking: Task<Void, Never>?
    /// Suggests, and saves nothing. The words of the page are its own: here come numbers, or why there are none.
    @MainActor private static func suggest(_ how: String, server: Bool, _ reply: @escaping ([String: Any]) -> Void) {
        asking?.cancel(); asking = nil
        guard how == "ai" || how == "here" else { return reply(["stopped": true]) }
        asking = Task { @MainActor in
            let (days, t, ask) = await Task.detached { () -> (HealthSuggest.Days, HealthThresholds, String) in
                let h = readings(HealthStore()), t = HealthStore.loadThresholds(), days = HealthRules.habits(h)
                return (days, t, HealthSuggest.text(facts(h, days, HealthRules.current(h), t, server: server)))
            }.value
            if Task.isCancelled { return reply(["stopped": true]) }
            guard !HealthSuggest.known(days).isEmpty else { return reply(["short": true]) }
            func out(_ p: [HealthSuggest.Pick], _ by: String) -> [String: Any] {
                ["by": by, "list": p.map { ["id": $0.measure.rawValue, "warn": $0.warn, "bad": $0.bad] as [String: Any] }]
            }
            if how == "here" { return reply(out(HealthSuggest.here(days, t), "here")) }
            do {
                let answer = try await BuddyAsk.once(ask, system: HealthSuggest.system)
                reply(out(try HealthSuggest.read(answer, days, t), "ai"))
            } catch {
                if Task.isCancelled { return reply(["stopped": true]) }
                if error is HealthSuggest.Bad { return reply(["nonsense": true]) }
                reply(["error": (error as? BuddyAsk.Problem)?.message ?? error.localizedDescription])
            }
        }
    }

    static func summary() -> [String: Any] {
        let store = HealthStore(), t = HealthStore.loadThresholds()
        let history = readings(store), stored = history.dropLast(), fresh = history[history.count - 1]
        let d = HealthRules.derive(history)
        func opt(_ v: Double?) -> Any { v ?? NSNull() }
        // Who wrote most: the very list the SSD warning names, over the same time.
        var sample = json(fresh) as? [String: Any] ?? [:]
        let writers = HealthRules.writers(history)
        sample["topWrite"] = json(writers?.rows ?? [])
        if let w = writers { sample["topWriteSpan"] = HealthRules.span(fresh.ts - w.since) }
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
