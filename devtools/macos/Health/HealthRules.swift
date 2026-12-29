import Foundation

/// Rates, estimates, daily series and alerts from stored samples. Pure: no clock, no system calls.
/// `history` is oldest first and ends with the latest sample.
enum HealthRules {
    static let ssdUnit = 512_000.0               // bytes per NVMe data unit
    static let gb = 1e9                           // disk sizes and traffic: decimal GB, as the SSD maker counts
    static let gib = 1_073_741_824.0              // RAM and swap: binary GB, as macOS counts
    static let hour = 3600.0, day = 86_400.0
    /// What the process list calls Apple's virtual machine service (Docker Desktop's Linux runs in it).
    static let vmKey = "Virtualization"
    static var vmApp: String { L("Virtual machine (Virtualization)", "Máy ảo (Virtualization)") }

    struct Derived: Equatable {
        var ssdWriteGBPerDay: Double?             // last 24 h
        var ssdWriteGBPerPowerHour: Double?       // last 24 h, per hour the disk was powered
        var ssdLifetimeGBPerPowerHour: Double?    // since the disk was new
        var swapOutGBPerDay: Double?              // last 24 h
        var ssdWear30d: (delta: Int, days: Double)?
        var ssdDaysLeft: Double?                  // from the wear of the last 30 days; nil until it moved
        var ssdAvgGBPerDay: Double?               // all readings of the last 30 days
        var ssdAvgDays: Double?                   // how many days that average covers
        var ssdDaysLeftByWrites: Double?          // at that average; 1% of wear = written so far ÷ wear so far
        var ssdPowerHoursLeft: Double?            // from the wear since new: rough, but known from the first reading
        var batteryDropPerMonth: Double?          // Maximum Capacity points lost per 30 days
        static func == (a: Derived, b: Derived) -> Bool {
            a.ssdWriteGBPerDay == b.ssdWriteGBPerDay && a.swapOutGBPerDay == b.swapOutGBPerDay && a.ssdDaysLeft == b.ssdDaysLeft
        }
    }

    // MARK: Rates

    /// Samples of the last `seconds` before the latest one (latest included).
    static func window(_ h: [HealthSample], _ seconds: Double) -> [HealthSample] {
        guard let last = h.last else { return [] }
        return h.filter { $0.ts >= last.ts - seconds }
    }

    /// Bytes swapped out between two readings. A reboot in between restarts the counter: the new reading's
    /// count is then all since boot. A counter that went down without a reboot is not trusted.
    static func swapOutDelta(_ a: HealthSample, _ b: HealthSample) -> Double {
        if b.bootTime != a.bootTime { return b.bootTime > a.ts - 60 ? b.swapouts : 0 }
        return max(0, b.swapouts - a.swapouts)
    }

    static func derive(_ h: [HealthSample]) -> Derived {
        var d = Derived()
        guard let last = h.last else { return d }
        // SSD writes over the last 24 h (SMART counters survive reboots). At least an hour of data.
        let w = window(h, day).filter { $0.ssd != nil }
        if let a = w.first?.ssd, let b = last.ssd, let t0 = w.first?.ts, last.ts - t0 >= hour, b.unitsWritten >= a.unitsWritten {
            let bytes = (b.unitsWritten - a.unitsWritten) * ssdUnit
            d.ssdWriteGBPerDay = bytes / gb / ((last.ts - t0) / day)
            let poh = b.powerOnHours - a.powerOnHours
            if poh >= 1 { d.ssdWriteGBPerPowerHour = bytes / gb / poh }
        }
        if let s = last.ssd, s.powerOnHours > 0 { d.ssdLifetimeGBPerPowerHour = s.unitsWritten * ssdUnit / gb / s.powerOnHours }
        // Swap-out over the last 24 h.
        let sw = window(h, day)
        if sw.count >= 2, last.ts - sw[0].ts >= hour {
            let bytes = zip(sw, sw.dropFirst()).reduce(0) { $0 + swapOutDelta($1.0, $1.1) }
            d.swapOutGBPerDay = bytes / gib / ((last.ts - sw[0].ts) / day)
        }
        // SSD wear: Percentage Used is a whole number, so it takes weeks to move.
        let m = window(h, 30 * day).filter { $0.ssd != nil }
        if let a = m.first, let pa = a.ssd?.percentUsed, let pb = last.ssd?.percentUsed {
            let days = (last.ts - a.ts) / day
            d.ssdWear30d = (pb - pa, days)
            if pb > pa, days >= 7 { d.ssdDaysLeft = Double(100 - pb) / (Double(pb - pa) / days) }
        }
        // Life left at the real pace of writing: the same readings, averaged over as many days as there are (up to 30).
        if let a = m.first, let sa = a.ssd, let sb = last.ssd, last.ts - a.ts >= hour, sb.unitsWritten >= sa.unitsWritten {
            let days = (last.ts - a.ts) / day, avg = (sb.unitsWritten - sa.unitsWritten) * ssdUnit / gb / days
            d.ssdAvgGBPerDay = avg; d.ssdAvgDays = days
            if avg > 0, sb.percentUsed > 0, sb.percentUsed < 100 {
                let perPercent = sb.unitsWritten * ssdUnit / gb / Double(sb.percentUsed)
                d.ssdDaysLeftByWrites = perPercent * Double(100 - sb.percentUsed) / avg
            }
        }
        if let s = last.ssd, s.percentUsed > 0, s.percentUsed < 100 {
            d.ssdPowerHoursLeft = s.powerOnHours / Double(s.percentUsed) * Double(100 - s.percentUsed)
        }
        // Battery: Maximum Capacity lost per month, once a week of history exists.
        if let cap = last.battery?.maxCapacity,
           let old = h.first(where: { $0.battery?.maxCapacity != nil && last.ts - $0.ts >= 7 * day }),
           let oc = old.battery?.maxCapacity {
            d.batteryDropPerMonth = Double(oc - cap) / ((last.ts - old.ts) / (30 * day))
        }
        return d
    }

    /// Bytes each app wrote over the same day as the rate above, helpers counted with their app: each reading knows what was
    /// written since the one before. `since` is when that time starts.
    private static func written(_ h: [HealthSample]) -> (by: [String: Double], since: Double)? {
        let w = window(h, day)
        guard h.count >= 2, let last = h.last else { return nil }
        // The Mac was off for over a day: only the newest reading is in the window, and it covers all of the gap.
        let (parts, since) = w.count >= 2 ? (Array(w.dropFirst()), w[0].ts) : ([last], h[h.count - 2].ts)
        var by: [String: Double] = [:]
        for s in parts { for p in s.topWrite where p.written > 0 { by[p.app.isEmpty ? p.name : p.app, default: 0] += p.written } }
        return (by, since)
    }
    /// Who wrote most to the SSD. The warning and the table both read this.
    static func writers(_ h: [HealthSample]) -> (rows: [HealthSample.Proc], since: Double)? {
        guard let (by, since) = written(h), !by.isEmpty else { return nil }
        let rows = by.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(10)
            .map { HealthSample.Proc(key: $0.key, name: $0.key, app: $0.key, footprint: 0, written: $0.value) }
        return (rows, since)
    }
    /// What wrote most of what can be measured, an app or swap, what to do about that one, and how much has no known source:
    /// macOS does not tell what its own processes write.
    static func writeAdvice(_ h: [HealthSample]) -> String {
        guard let last = h.last, let (by, since) = written(h) else { return L("See the table of what wrote most to the SSD.", "Xem bảng Ghi nhiều nhất vào SSD.") }
        let span = span(last.ts - since), all = h.filter { $0.ts >= since }
        let swap = zip(all, all.dropFirst()).reduce(0) { $0 + swapOutDelta($1.0, $1.1) }, top = by.max { ($0.value, $1.key) < ($1.value, $0.key) }
        var out: [String] = []
        if let top, top.value >= swap {
            let app = appLabel(top.key), size = gbText(top.value / gb)
            out.append(L("\(app) wrote most: \(size) in \(span).", "\(app) ghi nhiều nhất: \(size) trong \(span)."))
            if swap > 0 { out.append(L("Swap wrote \(gbText(swap / gib)).", "Swap ghi \(gbText(swap / gib)).")) }
            out.append(L("See what \(app) is writing first.", "Xem \(app) đang ghi gì trước."))
        } else if swap > 0 {
            out.append(L("Swap wrote most: \(gbText(swap / gib)) in \(span). Close heavy apps first, so the Mac needs less swap.",
                         "Swap ghi nhiều nhất: \(gbText(swap / gib)) trong \(span). Đóng bớt app nặng trước để máy bớt dùng swap."))
        }
        let ssd = all.compactMap(\.ssd)
        if let a = ssd.first, let b = ssd.last, b.unitsWritten > a.unitsWritten {
            let total = (b.unitsWritten - a.unitsWritten) * ssdUnit, left = total - swap - by.values.reduce(0, +)
            if left > total / 10 {
                out.append(L("The source of another \(gbText(left / gb)) is not known: macOS does not show what its own processes write.",
                             "Còn \(gbText(left / gb)) chưa rõ do đâu: macOS không cho xem tiến trình hệ thống ghi bao nhiêu."))
            }
        }
        return out.joined(separator: " ")
    }
    /// "the last 24 hours", "the last 3 hours", "the last 40 minutes".
    static func span(_ seconds: Double) -> String {
        let m = max(1, Int((seconds / 60).rounded())), hrs = Int((seconds / hour).rounded())
        return m < 90 ? L("the last \(m) minutes", "\(m) phút qua") : L("the last \(hrs) hours", "\(hrs) giờ qua")
    }

    // MARK: Daily series (charts and `mac-health report`)

    struct Day: Equatable {
        var day: String                // "2026-12-13", local time
        var swapUsedMaxGB: Double
        var swapOutGB: Double
        var ssdWrittenGB: Double?      // nil for a day without two SSD readings
        var percentUsed: Int?
        var maxCapacity: Int?
        var samples: Int
    }

    static func daily(_ h: [HealthSample], calendar: Calendar = .current) -> [Day] {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        var out: [Day] = [], prev: HealthSample?, prevSSD: HealthSample.SSD?
        var i = 0
        while i < h.count {
            let key = f.string(from: Date(timeIntervalSince1970: h[i].ts))
            var j = i
            while j < h.count, f.string(from: Date(timeIntervalSince1970: h[j].ts)) == key { j += 1 }
            let group = Array(h[i..<j])
            var out1 = Day(day: key, swapUsedMaxGB: group.map(\.swapUsed).max()! / gib, swapOutGB: 0, ssdWrittenGB: nil,
                           percentUsed: group.last?.ssd?.percentUsed, maxCapacity: group.compactMap { $0.battery?.maxCapacity }.last,
                           samples: group.count)
            var pairs = zip(group, group.dropFirst()).map { ($0, $1) }
            if let p = prev { pairs.insert((p, group[0]), at: 0) }
            out1.swapOutGB = pairs.reduce(0) { $0 + swapOutDelta($1.0, $1.1) } / gib
            // Written that day: from the last reading before the day (or the day's first) to the day's last.
            let ssds = group.compactMap(\.ssd)
            if let end = ssds.last, let start = prevSSD ?? (ssds.count >= 2 ? ssds.first : nil), end.unitsWritten >= start.unitsWritten {
                out1.ssdWrittenGB = (end.unitsWritten - start.unitsWritten) * ssdUnit / gb
            }
            out.append(out1)
            prev = group.last; if let s = ssds.last { prevSSD = s }
            i = j
        }
        return out
    }

    // MARK: Alerts

    static func alerts(_ h: [HealthSample], _ t: HealthThresholds) -> [HealthAlert] {
        guard let last = h.last else { return [] }
        let d = derive(h)
        var out: [HealthAlert] = []
        /// Past a limit: how bad, and the limit it passed.
        func over(_ m: HealthMeasure, _ v: Double?) -> (HealthAlert.Level, Double)? {
            guard let v, let l = t[m].level(m, v) else { return nil }
            return (l, l == .bad ? t[m].bad : t[m].warn)
        }
        func add(_ key: String, _ level: HealthAlert.Level, _ title: String, _ advice: String) {
            out.append(HealthAlert(key: key, level: level, title: title, advice: advice))
        }

        // RAM and swap
        let top = last.topRAM.max { $0.footprint < $1.footprint }
        let hog = top.map { L(" \(label($0)) uses the most (\(gbText($0.footprint / gib))).",
                              " \(label($0)) đang dùng nhiều nhất (\(gbText($0.footprint / gib))).") } ?? ""
        if let (lv, lim) = over(.swap, last.swapUsed / gib) {
            add("swap.used", lv, L("Swap at \(gbText(last.swapUsed / gib)) (limit \(gbText(lim)))",
                                      "Swap đang dùng \(gbText(last.swapUsed / gib)) (ngưỡng \(gbText(lim)))"),
                L("The Mac is short of RAM and pages memory out to the SSD.\(hog) Quit or restart the app using the most.",
                  "Máy thiếu RAM nên đẩy bộ nhớ ra SSD.\(hog) Đóng hoặc khởi động lại app tốn nhiều RAM nhất."))
        }
        if let r = d.swapOutGBPerDay, let (lv, lim) = over(.swapOut, r) {
            add("swap.out", lv, L("Swap-out \(gbText(r))/day (limit \(gbText(lim)))",
                                     "Swap-out \(gbText(r))/ngày (ngưỡng \(gbText(lim)))"),
                L("Constant swapping wears the SSD.\(hog) Give Docker less RAM or close heavy apps.",
                  "Swap ghi liên tục làm mòn SSD.\(hog) Giảm RAM cấp cho Docker hoặc đóng bớt app nặng."))
        }
        // The Mac's RAM in use, when neither it nor swap is past a limit. nil: short of RAM, or not known.
        let roomy = last.memUsedPercent.flatMap { v in v < (t[.memory].on ? t[.memory].warn : 80) && over(.swap, last.swapUsed / gib) == nil ? v : nil }
        for p in last.topRAM {
            guard let (lv, _) = over(.app, p.footprint / gib) else { continue }
            // A large app on a Mac with RAM to spare is worth knowing, not worth closing.
            add("proc.ram:\(p.app)", roomy == nil ? lv : .warn, L("\(label(p)) uses \(gbText(p.footprint / gib)) of RAM", "\(label(p)) dùng \(gbText(p.footprint / gib)) RAM"),
                roomy.map { L("The Mac still has room: \(numText($0, 0))% of its RAM is in use. Nothing to close.",
                              "RAM của máy vẫn đủ: đang dùng \(numText($0, 0))%. Chưa cần đóng app nào.") } ?? ramAdvice(p, last))
        }
        for (p, perHour) in growing(h, h.count - 1) {
            guard let (lv, _) = over(.growth, perHour) else { continue }
            add("proc.grow:\(p.app)", lv,
                L("\(label(p)) grew \(gbText(perHour)) in an hour: possible memory leak",
                  "\(label(p)) tăng \(gbText(perHour)) RAM trong 1 giờ, nghi bị rò rỉ bộ nhớ"),
                L("Now at \(gbText(p.footprint / gib)) and has kept growing. Restart \(p.app); if it happens again, report it to the developer.",
                  "Đang ở \(gbText(p.footprint / gib)) và vẫn tăng đều. Khởi động lại \(p.app); nếu lặp lại thì báo lỗi cho nhà phát triển."))
        }

        // SSD
        if let s = last.ssd {
            if s.mediaErrors > 0 {
                add("ssd.errors", .bad, L("SSD reports \(s.mediaErrors) data errors (Media and Data Integrity Errors)",
                                          "SSD có \(s.mediaErrors) lỗi dữ liệu (Media and Data Integrity Errors)"),
                    L("Back up now with Time Machine and have the Mac checked: this usually means the SSD is failing.",
                      "Sao lưu ngay bằng Time Machine và mang máy đi kiểm tra: lỗi này thường báo SSD sắp hỏng."))
            }
            if s.spare < 100 {
                add("ssd.spare", .warn, L("SSD spare area down to \(s.spare)% (Available Spare)",
                                          "SSD chỉ còn \(s.spare)% vùng dự phòng (Available Spare)"),
                    L("The SSD has started replacing worn blocks. Back up regularly and watch this number.",
                      "SSD đã bắt đầu thay khối hỏng. Sao lưu đều đặn và theo dõi con số này."))
            }
        }
        if let r = d.ssdWriteGBPerDay, let (lv, lim) = over(.ssdWrite, r) {
            add("ssd.write", lv, L("SSD writing \(gbText(r))/day (limit \(gbText(lim)))",
                                      "SSD ghi \(gbText(r))/ngày (ngưỡng \(gbText(lim)))"),
                writeAdvice(h))
        }
        if let last7 = h.first(where: { $0.ssd != nil && last.ts - $0.ts <= 7 * day }),
           let a = last7.ssd?.percentUsed, let b = last.ssd?.percentUsed, let (lv, _) = over(.ssdWear, Double(b - a)) {
            add("ssd.wear", lv, L("SSD wear up \(b - a)% in a week (now \(b)%)", "Độ mòn SSD tăng \(b - a)% trong một tuần (đang \(b)%)"),
                L("This much writing wears the SSD fast. ", "Mức ghi này làm SSD mòn nhanh. ") + writeAdvice(h))
        }

        // Battery
        if let b = last.battery {
            if let c = b.maxCapacity, let (lv, lim) = over(.batteryCapacity, Double(c)) {
                add("bat.capacity", lv, L("Battery at \(c)% of its original capacity (limit \(numText(lim, 0))%)",
                                             "Pin còn \(c)% dung lượng gốc (ngưỡng \(numText(lim, 0))%)"),
                    L("The battery is due for replacement. See Settings › Battery › Battery Health, and ask Apple for a price.",
                      "Pin đã tới mức nên thay. Xem Cài đặt › Pin › Tình trạng pin, và hỏi Apple về giá thay."))
            }
            if let c = b.condition, !["Good", "Normal"].contains(c) {
                add("bat.condition", .warn, L("Battery condition: \(c)", "Tình trạng pin: \(c)"),
                    L("macOS recommends service. Book a check with Apple.", "macOS khuyên bảo dưỡng pin. Đặt lịch kiểm tra với Apple."))
            }
            if let tc = b.tempC, let (lv, lim) = over(.batteryTemp, tc) {
                add("bat.temp", lv, L("Battery at \(numText(tc, 1)) °C (limit \(numText(lim, lim == lim.rounded() ? 0 : 1)) °C)",
                                         "Pin nóng \(numText(tc, 1))°C (ngưỡng \(numText(lim, lim == lim.rounded() ? 0 : 1))°C)"),
                    L("Give the Mac air, unplug for a while and stop heavy work: heat wears batteries fast.",
                      "Để máy chỗ thoáng, rút sạc tạm thời và đóng việc nặng; nhiệt làm pin chai nhanh."))
            }
            // Plugged in for the last 2 hours and above the limit: the charge limiter is not working.
            let plugged = window(h, 2 * hour)
            if b.onAC, let (lv, _) = over(.charge, Double(b.percent)), plugged.count >= 2, last.ts - plugged[0].ts >= hour,
               plugged.allSatisfy({ $0.battery?.onAC == true }) {
                let limit = last.chargeLimit.map { L(" (limit \($0)%)", " (giới hạn \($0)%)") } ?? ""
                add("bat.limit", lv, L("Battery at \(b.percent)% while plugged in for hours\(limit)", "Pin \(b.percent)% dù cắm sạc liên tục\(limit)"),
                    L("The charge limit is not working. Set it in System Settings › Battery; keep about 80% when plugged in for long.",
                      "Giới hạn sạc không hoạt động. Đặt trong Cài đặt hệ thống › Pin; giữ khoảng 80% khi cắm lâu."))
            }
        }

        // Uptime
        let up = (last.ts - last.bootTime) / day
        if let (lv, _) = over(.uptime, up) {
            add("uptime", lv, L("Up for \(Int(up)) days without a restart", "Máy chạy liên tục \(Int(up)) ngày"),
                L("Restart to clear swap and compressed memory.", "Khởi động lại để xoá swap và bộ nhớ nén."))
        }
        return out
    }

    /// Which alerts to show as notifications now. `sent` maps "key|level" to when it was last sent.
    /// An alert is sent when it appears, when it gets worse, and again after `repeatHours` while it stays.
    /// Alerts that cleared are dropped from the state, so the next crossing is sent again.
    static func toNotify(_ active: [HealthAlert], sent: [String: Double], now: Double, repeatHours: Int)
        -> (send: [HealthAlert], state: [String: Double]) {
        var state: [String: Double] = [:], send: [HealthAlert] = []
        for a in active {
            let id = "\(a.key)|\(a.level.rawValue)"
            if let t = sent[id], now - t < Double(repeatHours) * hour { state[id] = t; continue }
            send.append(a); state[id] = now
        }
        return (send, state)
    }

    /// The virtual machine is not an app to restart: its size is what Docker Desktop (or UTM…) was told to give it.
    static func ramAdvice(_ p: HealthSample.Proc, _ s: HealthSample) -> String {
        if p.app == vmKey {
            let docker = s.dockerMem.map { L("Docker Desktop gives it \(gbText($0 / gib)). ", "Docker Desktop đang cấp \(gbText($0 / gib)). ") } ?? ""
            return docker + L("Lower it in Docker Desktop › Settings › Resources, or stop the VM when not in use.",
                              "Hạ RAM ở Docker Desktop › Settings › Resources, hoặc tắt máy ảo khi không dùng.")
        }
        return L("Restart \(p.app) to free the RAM; if it grows back fast, it may be leaking memory.",
                 "Khởi động lại \(p.app) để trả RAM; nếu nó lại tăng nhanh thì có thể bị rò rỉ bộ nhớ.")
    }

    // MARK: Text

    static func appLabel(_ app: String) -> String { app == vmKey ? vmApp : app }
    static func label(_ p: HealthSample.Proc) -> String {
        p.app == vmKey ? vmApp : p.app == p.name || p.app.isEmpty ? p.name : "\(appLabel(p.app)) (\(p.name))"
    }
    /// 5,7 GB · 0,3 GB · 1.234 GB
    static func gbText(_ v: Double) -> String { "\(numText(v, v >= 100 ? 0 : 1)) GB" }
    static func numText(_ v: Double, _ digits: Int) -> String {
        let f = NumberFormatter(); f.locale = Lang.current.locale; f.numberStyle = .decimal
        f.minimumFractionDigits = digits; f.maximumFractionDigits = digits
        return f.string(from: v as NSNumber) ?? String(v)
    }
}
