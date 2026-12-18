import AppKit
import Foundation
import UserNotifications

/// `DevTools --health <command>` (also as `mac-health <command>` once installed). Runs without the menu bar app:
/// main.swift sends these here before NSApplication starts.
///   collect               one reading into the database, alerts as notifications (what the LaunchAgent runs)
///   status                a fresh reading with the rates from history
///   report [--days 30]    one line per day, estimates, alerts, the processes that wrote most
///   install | uninstall   the LaunchAgent and ~/.local/bin/mac-health
///   notify-test           sends one test notification
enum HealthCLI {
    static let label = "local.devtools.mac-health"
    static var agentURL: URL { URL(fileURLWithPath: NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist") }
    /// What launchd runs: a small script outside the app that never changes between versions. Pointing launchd at the
    /// app's own binary made macOS see a new service after every update: it announced "can run in the background" again,
    /// and refused to start the job until it was loaded anew. The file name is what Login Items shows.
    static var launcherURL: URL { HealthStore.directory.appendingPathComponent("bin/Dev Tools Mac Health") }
    static var commandURL: URL { URL(fileURLWithPath: NSHomeDirectory() + "/.local/bin/mac-health") }

    static func main(_ args: [String]) -> Int32 {
        let cmd = args.first ?? "status"
        switch cmd {
        case "collect": return collect()
        case "status": return status()
        case "report":
            var days = 30
            if let i = args.firstIndex(of: "--days"), i + 1 < args.count, let d = Int(args[i + 1]), d > 0 { days = d }
            return report(days: days)
        case "install": return install()
        case "uninstall": return uninstall()
        case "notify-test":
            notify([HealthAlert(key: "test", level: .warn, title: L("Mac Health: test notification", "Mac Health: thử thông báo"),
                                 advice: L("Alerts will look like this.", "Thông báo cảnh báo sẽ hiện như thế này."))])
            return 0
        case "config":
            HealthStore.ensureConfig(); print(HealthStore.configURL.path); return 0
        default:
            print(L("Usage", "Dùng") + ": mac-health status | report [--days 30] | collect | install | uninstall | config | notify-test")
            return 2
        }
    }

    // MARK: collect (LaunchAgent)

    static func collect() -> Int32 {
        guard let store = HealthStore() else { fputs("mac-health: " + L("cannot open", "không mở được") + " \(HealthStore.dbURL.path)\n", stderr); return 1 }
        HealthStore.ensureConfig()
        let t = HealthStore.loadThresholds()
        var s = HealthCollect.sample()
        let prev = store.state("procWritten", as: [String: Double].self)
        store.setState("procWritten", HealthCollect.fillProcesses(&s, previous: prev ?? [:], firstRun: prev == nil))
        guard store.add(s) else { fputs("mac-health: " + L("cannot save the reading", "không ghi được bản đo") + "\n", stderr); return 1 }
        store.prune(before: s.ts - 365 * HealthRules.day)

        let history = store.samples(since: s.ts - 31 * HealthRules.day)
        let active = HealthRules.alerts(history, t)
        let sent = store.state("alertsSent", as: [String: Double].self) ?? [:]
        let (send, state) = HealthRules.toNotify(active, sent: sent, now: s.ts, repeatHours: t.repeatHours)
        // Switched off in Settings › General: not noted as sent either, so switching it on reports what is still wrong.
        guard send.isEmpty || AppControl.notifyHealth else { return 0 }
        store.setState("alertsSent", state)
        if !send.isEmpty { notify(send) }
        return 0
    }

    // MARK: notifications

    /// From the app's own bundle, so they show as Dev Buddy. If macOS has not allowed that (or the answer does
    /// not come in time), AppleScript's `display notification` still gets the words out.
    static let alertNote = Notification.Name("local.devtools.mac-health.alerts")

    static func notify(_ alerts: [HealthAlert]) {
        // macOS grants notifications to the app as launched from Finder, not to this binary run by launchd or a
        // shell: when the menu bar app is running, it shows them (HealthBridge.listen) and logs how it went.
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "local.devtools.menubar").isEmpty,
           let data = try? JSONEncoder().encode(alerts), let json = String(data: data, encoding: .utf8) {
            DistributedNotificationCenter.default().postNotificationName(alertNote, object: nil, userInfo: ["alerts": json], deliverImmediately: true)
            fputs("mac-health: \(alerts.count) alert(s) handed to Dev Buddy\n", stderr)
            return
        }
        fputs(post(alerts), stderr)
    }

    /// Notification center if allowed, AppleScript's `display notification` otherwise. Returns a log line saying which.
    static func post(_ alerts: [HealthAlert]) -> String {
        let center = UNUserNotificationCenter.current()
        let asked = DispatchSemaphore(value: 0)
        var allowed = false
        var why = "no answer"
        // Only reads the answer: a background run never asks (the app asks when readings are switched on).
        center.getNotificationSettings { s in
            allowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            why = s.authorizationStatus == .notDetermined ? "not asked yet" : allowed ? "" : "not allowed"
            asked.signal()
        }
        _ = asked.wait(timeout: .now() + 5)
        // One line per run in ~/Library/Logs/DevTools-mac-health.log (the agent's stderr): which way the alert went.
        var log = "mac-health: \(alerts.count) alert(s) via \(allowed ? "notification center" : "osascript (\(why))")\n"
        for a in alerts {
            if allowed {
                let c = UNMutableNotificationContent()
                c.title = a.level == .bad ? "⚠︎ \(a.title)" : a.title
                c.body = a.advice
                c.subtitle = "Mac Health"
                if a.level == .bad { c.sound = .default }
                let done = DispatchSemaphore(value: 0)
                center.add(UNNotificationRequest(identifier: "mac-health.\(a.key)", content: c, trigger: nil)) { err in
                    if let err { log += "mac-health: notification failed: \(err.localizedDescription)\n" }
                    done.signal()
                }
                _ = done.wait(timeout: .now() + 3)
            } else {
                let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
                _ = HealthCollect.run("/usr/bin/osascript",
                    ["-e", "display notification \"\(esc(a.advice))\" with title \"\(esc(a.title))\" subtitle \"Mac Health\""])
            }
        }
        return log
    }

    // MARK: status / report

    static func status() -> Int32 {
        let store = HealthStore()
        var s = HealthCollect.sample()
        let prev = store?.state("procWritten", as: [String: Double].self)
        _ = HealthCollect.fillProcesses(&s, previous: prev ?? [:], firstRun: prev == nil)
        let history = (store?.samples(since: s.ts - 31 * HealthRules.day) ?? []) + [s]
        let d = HealthRules.derive(history), t = HealthStore.loadThresholds()
        print(header(s))
        print(lines(s, d).joined(separator: "\n"))
        print(L("\nTop 5 processes by RAM", "\nTop 5 tiến trình theo RAM"))
        for (i, p) in s.topRAM.prefix(5).enumerated() {
            print("  \(i + 1). \(pad(HealthRules.label(p), 52)) \(HealthRules.gbText(p.footprint / HealthRules.gib))")
        }
        if !s.topWrite.isEmpty, let last = store?.samples(since: s.ts - 2 * HealthRules.day).last {
            print(L("\nWrote most since the reading at \(time(last.ts))", "\nGhi nhiều nhất từ lần đo lúc \(time(last.ts))"))
            for (i, p) in s.topWrite.prefix(5).enumerated() {
                print("  \(i + 1). \(pad(HealthRules.label(p), 52)) \(mbText(p.written))")
            }
        }
        if s.skippedProcs > 0 { print(L("  (\(s.skippedProcs) system processes cannot be read without sudo)", "  (\(s.skippedProcs) tiến trình của hệ thống không đọc được khi không có sudo)")) }
        printAlerts(HealthRules.alerts(history, t))
        printFooter(s, store: store)
        return 0
    }

    static func report(days: Int) -> Int32 {
        guard let store = HealthStore() else { return 1 }
        let now = Date().timeIntervalSince1970
        let h = store.samples(since: now - Double(days) * HealthRules.day)
        guard let last = h.last else {
            print(L("No readings yet. Run `mac-health install` to take one every 15 minutes.", "Chưa có bản đo nào. Chạy `mac-health install` để bắt đầu đo mỗi 15 phút.")); return 0
        }
        let d = HealthRules.derive(store.samples(since: now - 31 * HealthRules.day))
        print(L("Mac Health · \(days)-day report · \(h.count) readings since \(time(h[0].ts))\n", "Mac Health · báo cáo \(days) ngày · \(h.count) bản đo từ \(time(h[0].ts))\n"))
        print(L("Day         Swap max  Swap-out   SSD write SSD wear Batt  Readings", "Ngày        Swap max  Swap-out   SSD ghi   Mòn SSD  Pin   Bản đo"))
        for x in HealthRules.daily(h) {
            print("\(x.day)  \(pad(HealthRules.gbText(x.swapUsedMaxGB), 9)) \(pad(HealthRules.gbText(x.swapOutGB), 10)) "
                  + "\(pad(x.ssdWrittenGB.map(HealthRules.gbText) ?? "–", 9)) \(pad(x.percentUsed.map { "\($0)%" } ?? "–", 8)) "
                  + "\(pad(x.maxCapacity.map { "\($0)%" } ?? "–", 5)) \(x.samples)")
        }
        print("")
        print(lines(last, d).joined(separator: "\n"))
        // Who wrote most over the period: each reading's per-process bytes, summed by app.
        var byApp: [String: Double] = [:]
        for s in h { for p in s.topWrite { byApp[p.app, default: 0] += p.written } }
        if !byApp.isEmpty {
            print(L("\nApps that wrote most in \(days) days (summed over readings, top 10 of each)", "\nApp ghi nhiều nhất trong \(days) ngày (cộng các lần đo, chỉ tính top 10 mỗi lần)"))
            for (i, (app, b)) in byApp.sorted(by: { $0.value > $1.value }).prefix(10).enumerated() {
                print("  \(i + 1). \(pad(HealthRules.appLabel(app), 52)) \(HealthRules.gbText(b / HealthRules.gb))")
            }
        }
        printAlerts(HealthRules.alerts(store.samples(since: now - 31 * HealthRules.day), HealthStore.loadThresholds()))
        return 0
    }

    static func header(_ s: HealthSample) -> String {
        let up = s.ts - s.bootTime
        return "Mac Health · \(time(s.ts)) · " + L("up", "máy chạy") + " \(PortAdvice.duration(Int(up)))\n"
    }

    /// The status block shared by `status` and `report`.
    static func lines(_ s: HealthSample, _ d: HealthRules.Derived) -> [String] {
        var out: [String] = []
        let gb = HealthRules.gbText, n = HealthRules.numText, gib = HealthRules.gib
        if let b = s.battery {
            var l = L("BATT  ", "PIN   ")
            l += b.maxCapacity.map { L("\($0)% of original capacity", "\($0)% dung lượng gốc") } ?? L("capacity: unreadable", "dung lượng gốc: chưa đọc được")
            if let c = b.condition { l += " · " + (c == "Good" || c == "Normal" ? L("healthy (\(c))", "tốt (\(c))") : c) }
            if let c = b.cycles { l += " · \(c)\(b.designCycles.map { "/\($0)" } ?? "") " + L("cycles", "chu kỳ") }
            l += " · " + L("at \(b.percent)%", "đang \(b.percent)%")
                + (b.onAC ? (b.charging ? L(", charging", ", đang sạc") : L(", plugged in", ", cắm sạc")) : L(", on battery", ", chạy pin"))
            if let t = b.tempC { l += " · \(n(t, 1))°C" }
            if let lim = s.chargeLimit { l += " · " + L("charge limit \(lim)%", "giới hạn sạc \(lim)%") }
            out.append(l)
            if let m = d.batteryDropPerMonth { out.append("      " + L("losing \(n(m, 1)) points of capacity a month", "giảm \(n(m, 1)) điểm dung lượng mỗi tháng")) }
        } else { out.append(L("BATT  no battery", "PIN   máy không có pin")) }
        if let x = s.ssd {
            let tb = n(x.unitsWritten * HealthRules.ssdUnit / 1e12, 1), poh = n(x.powerOnHours, 0)
            out.append(L("SSD   wear \(x.percentUsed)% · spare \(x.spare)% · data errors \(x.mediaErrors) · \(tb) TB written in \(poh) powered hours",
                         "SSD   mòn \(x.percentUsed)% · dự phòng \(x.spare)% · lỗi dữ liệu \(x.mediaErrors) · đã ghi \(tb) TB trong \(poh) giờ chạy"))
            var r = "      "
            if let l = d.ssdLifetimeGBPerPowerHour { r += L("average \(gb(l))/powered hour", "trung bình \(gb(l))/giờ chạy") }
            if let w = d.ssdWriteGBPerDay {
                r += " · " + L("last 24 h \(gb(w))/day", "24 giờ qua \(gb(w))/ngày")
                    + (d.ssdWriteGBPerPowerHour.map { L(" (\(gb($0))/powered hour)", " (\(gb($0))/giờ chạy)") } ?? "")
            }
            out.append(r)
            if let days = d.ssdDaysLeftByWrites, let avg = d.ssdAvgGBPerDay, let span = d.ssdAvgDays {
                let perPercent = x.unitsWritten * HealthRules.ssdUnit / 1e12 / Double(x.percentUsed)
                out.append("      " + L("estimated \(n(days / 365, 1)) years left at \(gb(avg))/day (average of \(n(span, 1)) days): 1% of wear is about \(n(perPercent, 1)) TB, \(100 - x.percentUsed)% left",
                                        "ước lượng còn \(n(days / 365, 1)) năm nếu ghi \(gb(avg))/ngày (trung bình \(n(span, 1)) ngày đo): 1% mòn ứng với khoảng \(n(perPercent, 1)) TB, còn \(100 - x.percentUsed)%"))
            } else if let days = d.ssdDaysLeft {
                out.append("      " + L("estimated \(n(days / 365, 1)) years left at the last 30 days' wear",
                                        "ước lượng còn \(n(days / 365, 1)) năm theo độ mòn 30 ngày qua"))
            } else if let left = d.ssdPowerHoursLeft {
                out.append("      " + L("estimated \(n(left, 0)) powered hours left (about \(n(left / 24 / 365, 1)) years if on 24/7) at its wear since new;"
                                        + " last 30 days' wear: not enough data yet",
                                        "ước lượng còn \(n(left, 0)) giờ chạy (khoảng \(n(left / 24 / 365, 1)) năm nếu máy bật 24/24) theo độ mòn từ lúc mới;"
                                        + " độ mòn 30 ngày qua: chưa đủ dữ liệu"))
            }
        } else {
            out.append("SSD   " + (s.ssdError == "missing" ? L("smartctl not installed (brew install smartmontools)", "chưa cài smartctl (brew install smartmontools)")
                                                       : L("smartctl could not read disk0", "smartctl không đọc được disk0")))
        }
        var m = "RAM   swap \(gb(s.swapUsed / gib))/\(gb(s.swapTotal / gib))"
        if let f = s.memFreePercent { m += " · " + L("memory free \(f)%", "bộ nhớ trống \(f)%") }
        m += " · swap-out " + (d.swapOutGBPerDay.map { L("\(gb($0))/day (last 24 h)", "\(gb($0))/ngày (24 giờ qua)") }
                               ?? L("\(gb(s.swapouts / gib)) since boot", "\(gb(s.swapouts / gib)) từ lúc khởi động"))
        out.append(m)
        if let dm = s.dockerMem { out.append("      " + L("Docker Desktop gets \(gb(dm / gib)) of RAM", "Docker được cấp \(gb(dm / gib)) RAM")) }
        return out
    }

    static func printAlerts(_ a: [HealthAlert]) {
        guard !a.isEmpty else { print(L("\nNo alerts.", "\nKhông có cảnh báo.")); return }
        print(L("\nAlerts", "\nCảnh báo"))
        for x in a { print("  \(x.level == .bad ? "‼" : "!") \(x.title)\n    → \(x.advice)") }
    }

    static func printFooter(_ s: HealthSample, store: HealthStore?) {
        if s.missing.contains("smartctl") {
            print(L("\nNo SSD numbers without smartctl. Install: brew install smartmontools", "\nThiếu smartctl nên không có số SSD. Cài: brew install smartmontools"))
        }
        if s.missing.contains("batt") {
            print(L("\nbatt not found: charge limit skipped. Not needed with AlDente; to read it here: brew install batt",
                    "\nKhông thấy batt: bỏ qua giới hạn sạc. Dùng AlDente thì không cần; muốn đọc từ đây: brew install batt"))
        }
        let n = store?.count(since: s.ts - HealthRules.day) ?? 0
        let agent = FileManager.default.fileExists(atPath: agentURL.path)
        print(L("\n\(n) readings in the last 24 h · ", "\n\(n) bản đo trong 24 giờ qua · ")
              + (agent ? L("automatic readings on", "đo tự động đang bật") : L("automatic readings off: mac-health install", "chưa bật đo tự động: mac-health install")))
    }

    static func time(_ ts: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm dd/MM/yyyy"; return f.string(from: Date(timeIntervalSince1970: ts))
    }
    static func mbText(_ b: Double) -> String { b >= 1e9 ? HealthRules.gbText(b / 1e9) : "\(HealthRules.numText(b / 1e6, 0)) MB" }
    static func pad(_ s: String, _ w: Int) -> String { s.count >= w ? String(s.prefix(w)) : s + String(repeating: " ", count: w - s.count) }

    /// The launcher and the command run this app by its path. After the app moved (Dev Tools.app became Dev Buddy.app,
    /// or it was dragged elsewhere) they point at nothing: point them here. launchd keeps running the same launcher file,
    /// so nothing is reloaded and Login Items sees no new item.
    static func followApp() {
        guard let exe = Bundle.main.executablePath, exe.contains(".app/") else { return }
        for url in [launcherURL, commandURL] {
            guard let text = try? String(contentsOf: url, encoding: .utf8), text.contains("--health"),
                  let r = text.range(of: #"exec "[^"]*" --health"#, options: .regularExpression) else { continue }
            let now = "exec \"\(exe)\" --health"
            guard text[r] != now else { continue }
            try? text.replacingCharacters(in: r, with: now).write(to: url, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
    }

    // MARK: install / uninstall

    static func install() -> Int32 {
        guard let exe = Bundle.main.executablePath, exe.contains(".app/") else {
            fputs("mac-health: " + L("run install from the built Dev Buddy.app", "chạy install từ Dev Buddy.app đã build") + "\n", stderr); return 1
        }
        HealthStore.ensureConfig()
        let t = HealthStore.loadThresholds()
        let logs = NSHomeDirectory() + "/Library/Logs/DevTools-mac-health.log"
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [launcherURL.path, "collect"],
            "StartInterval": t.intervalMinutes * 60,
            "RunAtLoad": true,
            "ProcessType": "Background",
            "LowPriorityIO": true,
            "Nice": 10,
            "StandardErrorPath": logs,   // errors only: a reading that works prints nothing
        ]
        do {
            try FileManager.default.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: agentURL)
            let launcher = "#!/bin/sh\n# Part of Dev Tools: takes the Mac Health readings. Switch it off in Dev Tools › Mac › Health.\nexec \"\(exe)\" --health \"$@\"\n"
            if (try? String(contentsOf: launcherURL, encoding: .utf8)) != launcher {   // untouched when it is the same
                try FileManager.default.createDirectory(at: launcherURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try launcher.write(to: launcherURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcherURL.path)
            }
            try FileManager.default.createDirectory(at: commandURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/sh\n# Mac Health, part of Dev Tools (https://github.com/archi-ai-labs/dev-toolkit-mac).\nexec \"\(exe)\" --health \"$@\"\n"
                .write(to: commandURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: commandURL.path)
        } catch {
            fputs("mac-health: \(error.localizedDescription)\n", stderr); return 1
        }
        let uid = getuid()
        _ = HealthCollect.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(label)"])
        for _ in 0..<20 {   // bootout returns before launchd has let go
            if HealthCollect.run("/bin/launchctl", ["print", "gui/\(uid)/\(label)"]).map({ $0.isEmpty }) ?? true { break }
            usleep(250_000)
        }
        _ = HealthCollect.run("/bin/launchctl", ["enable", "gui/\(uid)/\(label)"])   // "Turn off completely" had disabled it
        _ = HealthCollect.run("/bin/launchctl", ["bootstrap", "gui/\(uid)", agentURL.path])
        print(L("Readings every \(t.intervalMinutes) minutes: \(agentURL.path)", "Đã bật đo mỗi \(t.intervalMinutes) phút: \(agentURL.path)"))
        print(L("Command: \(commandURL.path)  ·  limits: \(HealthStore.configURL.path)", "Lệnh: \(commandURL.path)  ·  ngưỡng: \(HealthStore.configURL.path)"))
        return 0
    }

    static func uninstall() -> Int32 {
        _ = HealthCollect.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        try? FileManager.default.removeItem(at: agentURL)
        try? FileManager.default.removeItem(at: launcherURL)
        try? FileManager.default.removeItem(at: commandURL)
        print(L("Automatic readings off. History stays in \(HealthStore.dbURL.path)", "Đã tắt đo tự động. Lịch sử vẫn ở \(HealthStore.dbURL.path)"))
        return 0
    }
}
