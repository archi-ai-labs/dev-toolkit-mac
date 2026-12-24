import Foundation

// Tests for Mac Health (Health/HealthModel.swift, HealthRules.swift, HealthNative.swift parsing): made-up samples, no live system.

var failures = 0, checks = 0
Lang.override = .vi   // the assertions below are the Vietnamese text
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}
let H = HealthRules.hour, D = HealthRules.day, GiB = HealthRules.gib
let t0 = 1_900_000_000.0, boot = t0 - 2 * D

func sample(_ ts: Double, boot: Double = boot, swap: Double = 1, swapouts: Double = 0, units: Double = 1_000_000,
            poh: Double = 1000, used: Int = 5, cap: Int? = 90, onAC: Bool = false, pct: Int = 50, temp: Double? = 30,
            procs: [HealthSample.Proc] = []) -> HealthSample {
    var s = HealthSample(ts: ts, bootTime: boot, swapUsed: swap * GiB, swapTotal: 8 * GiB, swapouts: swapouts * GiB,
                         swapins: 0, compressions: 0, memFreePercent: 40, ramTotal: 16 * GiB)
    s.battery = .init(maxCapacity: cap, condition: "Good", cycles: 300, designCycles: 1000, percent: pct, charging: false, onAC: onAC, tempC: temp)
    s.ssd = .init(percentUsed: used, spare: 100, spareThreshold: 99, unitsWritten: units, unitsRead: 0, powerOnHours: poh,
                  unsafeShutdowns: 1, mediaErrors: 0, tempC: 35)
    s.topRAM = procs
    return s
}
func proc(_ key: String, _ app: String, _ gib: Double) -> HealthSample.Proc {
    .init(key: key, name: app + " Helper", app: app, footprint: gib * GiB, written: 0)
}
let t = HealthThresholds()
let keys = { (h: [HealthSample]) in Set(HealthRules.alerts(h, t).map(\.key)) }

// Quiet machine: nothing to say.
let quiet = (0...8).map { sample(t0 + Double($0) * 15 * 60, swapouts: Double($0) * 0.01, units: 1_000_000 + Double($0) * 1000, poh: 1000 + Double($0) / 4) }
check(keys(quiet).isEmpty, "quiet machine has no alerts: \(keys(quiet))")

// SSD write rate: 2 GB written per 15 min over 2 h → 192 GB/day; 2 GB per power hour… per 0.25 h → 8 GB/h.
let unitsPer15 = 2e9 / HealthRules.ssdUnit
let busy = (0...8).map { sample(t0 + Double($0) * 15 * 60, units: 1_000_000 + Double($0) * unitsPer15, poh: 1000 + Double($0) / 4) }
let d = HealthRules.derive(busy)
check(abs((d.ssdWriteGBPerDay ?? 0) - 192) < 0.01, "SSD GB/day: \(String(describing: d.ssdWriteGBPerDay))")
check(abs((d.ssdWriteGBPerPowerHour ?? 0) - 8) < 0.01, "SSD GB per power hour")
check(!keys(busy).contains("ssd.write"), "192 GB/day is under 200")
let busier = (0...8).map { sample(t0 + Double($0) * 15 * 60, units: 1_000_000 + Double($0) * unitsPer15 * 1.1, poh: 1000 + Double($0) / 4) }
check(keys(busier).contains("ssd.write"), "211 GB/day alerts")
check(HealthRules.derive([busy[0], busy[1]]).ssdWriteGBPerDay == nil, "less than an hour of data: no rate")

// Who wrote most: the same time as the rate, summed by app; the warning names the first row of the table.
func wrote(_ s: HealthSample, _ w: [(String, String, Double)]) -> HealthSample {
    var s = s; s.topWrite = w.map { .init(key: $0.1, name: $0.1, app: $0.0, footprint: 0, written: $0.2) }; return s
}
var told = busier
told[0] = wrote(told[0], [("Before", "Before", 900e9)])            // written before the time the rate covers
for i in 1...7 { told[i] = wrote(told[i], [("Studio", "Studio", 2e9), ("Shop", "Shop Helper", 1.5e9), ("Shop", "Shop", 1e9)]) }
told[8] = wrote(told[8], [("Model", "model-server", 3e9)])          // tops the newest reading only
let who = HealthRules.writers(told)
check(who?.rows.map(\.app) == ["Shop", "Studio", "Model"] && abs((who?.rows[0].written ?? 0) - 17.5e9) < 1 && who?.since == told[0].ts, "writers over the same time as the rate: \(String(describing: who))")
let ssdSay = HealthRules.alerts(told, t).first { $0.key == "ssd.write" }?.advice ?? ""
check(ssdSay.contains("Shop ghi nhiều nhất: 17,5 GB trong 2 giờ qua.") && !ssdSay.contains("Model"), "the warning says the first row and its time: \(ssdSay)")
let gap = HealthRules.writers([wrote(sample(t0), [("Old", "Old", 5)]), wrote(sample(t0 + 3 * D), [("Shop", "Shop", 7)])])
check(gap?.rows.map(\.app) == ["Shop"] && gap?.since == t0, "after days off, the newest reading covers the gap")
check(HealthRules.writers([told[1]]) == nil && HealthRules.writers(busier) == nil, "one reading, or nobody known: no list")
check(HealthRules.span(40 * 60) == "40 phút qua" && HealthRules.span(D - 200) == "24 giờ qua" && HealthRules.span(3 * D) == "72 giờ qua", "the time in words")

// Swap-out per day, with a reboot in the middle: the counter restarts and must not count negative.
let reboot = t0 + 60 * 60
var sw = [sample(t0, swapouts: 100), sample(t0 + 30 * 60, swapouts: 101)]     // +1
sw.append(sample(reboot + 10 * 60, boot: reboot, swapouts: 0.5))               // +0.5 since boot
sw.append(sample(reboot + 70 * 60, boot: reboot, swapouts: 2.5))               // +2
let swd = HealthRules.derive(sw).swapOutGBPerDay ?? -1
let span = (sw.last!.ts - sw[0].ts) / D
check(abs(swd - 3.5 / span) < 0.001, "swap-out survives a reboot: \(swd)")
check(HealthRules.swapOutDelta(sample(t0, swapouts: 5), sample(t0 + 900, swapouts: 4)) == 0, "counter going down without reboot counts 0")
let heavySwap = (0...4).map { sample(t0 + Double($0) * H, swapouts: Double($0) * 1.0) }   // 1 GB/h = 24 GB/day
check(keys(heavySwap).contains("swap.out"), "24 GB/day swap-out alerts")
check(keys([sample(t0, swap: 9)]).contains("swap.used"), "9 GB swap alerts")
check(!keys([sample(t0, swap: 7.9)]).contains("swap.used"), "7.9 GB swap does not")

// Processes: big, and growing (same key one hour apart).
let big = [sample(t0, procs: [proc("10:1", "Termius", 5.7), proc("11:1", "Safari", 1)])]
check(keys(big).contains("proc.ram:Termius") && !keys(big).contains("proc.ram:Safari"), "process over 4 GB")
let a = HealthRules.alerts(big, t).first { $0.key == "proc.ram:Termius" }
check(a?.title.contains("5,7 GB") == true && a?.advice.contains("Khởi động lại Termius") == true, "names the app and the fix: \(a?.title ?? "")")
let grow = [sample(t0, procs: [proc("10:1", "Termius", 1.5)]), sample(t0 + H, procs: [proc("10:1", "Termius", 3)])]
check(keys(grow).contains("proc.grow:Termius"), "1.5 GB in an hour looks like a leak")
let restarted = [sample(t0, procs: [proc("10:1", "Termius", 1.5)]), sample(t0 + H, procs: [proc("12:9", "Termius", 3)])]
check(!keys(restarted).contains("proc.grow:Termius"), "a restarted process (new key) is not growth")

// SSD wear and health.
let wear = [sample(t0, used: 10), sample(t0 + 6 * D, used: 11)]
check(keys(wear).contains("ssd.wear"), "1% wear in a week")
var bad = sample(t0); bad.ssd?.mediaErrors = 2
check(HealthRules.alerts([bad], t).first { $0.key == "ssd.errors" }?.level == .bad, "media errors are serious")
var spare = sample(t0); spare.ssd?.spare = 98
check(keys([spare]).contains("ssd.spare"), "spare under 100%")
let month = [sample(t0, used: 10), sample(t0 + 20 * D, used: 12)]
let left = HealthRules.derive(month).ssdDaysLeft ?? 0
check(abs(left - 88.0 / (2.0 / 20.0)) < 0.01, "days left from 30-day wear: \(left)")
check(HealthRules.derive([sample(t0, used: 10), sample(t0 + 3 * D, used: 10)]).ssdDaysLeft == nil, "no wear yet: no estimate")
check(abs((HealthRules.derive([sample(t0, poh: 8000, used: 10)]).ssdPowerHoursLeft ?? 0) - 72_000) < 0.01, "lifetime estimate")
// Life left from writes: 10% worn by 100 TB → 10 TB per 1%; 1 TB in 10 days → 100 GB/day; 90% left = 900 TB → 9,000 days.
let perTB = 1e12 / HealthRules.ssdUnit
let pace = HealthRules.derive([sample(t0, units: 99 * perTB, used: 10), sample(t0 + 10 * D, units: 100 * perTB, used: 10)])
check(abs((pace.ssdAvgGBPerDay ?? 0) - 100) < 0.01 && abs((pace.ssdAvgDays ?? 0) - 10) < 0.01, "average writes over the readings")
check(abs((pace.ssdDaysLeftByWrites ?? 0) - 9000) < 0.1, "days left from writes: \(String(describing: pace.ssdDaysLeftByWrites))")
check(HealthRules.derive([sample(t0, used: 10)]).ssdDaysLeftByWrites == nil, "one reading: no pace, no estimate")

// Battery.
check(keys([sample(t0, cap: 79)]).contains("bat.capacity") && !keys([sample(t0, cap: 80)]).contains("bat.capacity"), "capacity under 80%")
var cond = sample(t0); cond.battery?.condition = "Service Recommended"
check(keys([cond]).contains("bat.condition"), "condition other than Good/Normal")
check(!keys([sample(t0)]).contains("bat.condition"), "\"Good\" is fine")
check(keys([sample(t0, temp: 41)]).contains("bat.temp"), "hot battery")
let plugged = (0...4).map { sample(t0 + Double($0) * 30 * 60, onAC: true, pct: 95) }
check(keys(plugged).contains("bat.limit"), "95% plugged in for 2 h: limiter not working")
check(!keys([sample(t0, onAC: true, pct: 95)]).contains("bat.limit"), "one reading is not 'plugged in for long'")
let drop = [sample(t0, cap: 85), sample(t0 + 30 * D, cap: 83)]
check(abs((HealthRules.derive(drop).batteryDropPerMonth ?? 0) - 2) < 0.01, "capacity lost per month")

// Uptime.
check(keys([sample(t0, boot: t0 - 8 * D)]).contains("uptime"), "8 days up")

// Notification dedupe: new → send; same within 24 h → quiet; worse → send; cleared then back → send.
let al = HealthAlert(key: "swap.used", level: .warn, title: "", advice: "")
let r1 = HealthRules.toNotify([al], sent: [:], now: t0, repeatHours: 24)
check(r1.send.count == 1, "first time is sent")
let r2 = HealthRules.toNotify([al], sent: r1.state, now: t0 + H, repeatHours: 24)
check(r2.send.isEmpty, "not repeated within 24 h")
check(HealthRules.toNotify([al], sent: r2.state, now: t0 + 25 * H, repeatHours: 24).send.count == 1, "repeated after 24 h")
let worse = HealthAlert(key: "swap.used", level: .bad, title: "", advice: "")
check(HealthRules.toNotify([worse], sent: r2.state, now: t0 + 2 * H, repeatHours: 24).send.count == 1, "worse is sent again")
let cleared = HealthRules.toNotify([], sent: r2.state, now: t0 + 2 * H, repeatHours: 24)
check(cleared.state.isEmpty && HealthRules.toNotify([al], sent: cleared.state, now: t0 + 3 * H, repeatHours: 24).send.count == 1, "cleared then back is sent")

// Daily series.
let cal = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
let base = 1_900_051_200.0   // midnight UTC
let days = HealthRules.daily([sample(base + H, swap: 2, units: 0), sample(base + 5 * H, swap: 3, units: 1e9 / HealthRules.ssdUnit),
                              sample(base + D + H, swap: 1, units: 3e9 / HealthRules.ssdUnit)], calendar: cal)
check(days.count == 2 && days[0].samples == 2 && abs(days[0].swapUsedMaxGB - 3) < 0.001, "two days, max swap")
check(abs((days[0].ssdWrittenGB ?? 0) - 1) < 0.001 && abs((days[1].ssdWrittenGB ?? 0) - 2) < 0.001, "GB written per day crosses midnight")

// Thresholds file: missing keys keep the defaults.
let partial = try! JSONDecoder().decode(HealthThresholds.self, from: Data(#"{"swapUsedGB": 2, "intervalMinutes": 1}"#.utf8))
check(partial.swapUsedGB == 2 && partial.ssdWriteGBPerDay == 200 && partial.intervalMinutes == 5, "partial config")

// NVMe SMART log (Health/HealthNative.swift): raw 512 bytes → the fields smartctl shows.
var log = [UInt8](repeating: 0, count: 512)
log[0] = 0; log[1] = 0x32; log[2] = 0x01; log[3] = 100; log[4] = 99; log[5] = 11   // 306 K = 33 °C
func put(_ v: UInt64, _ at: Int) { for i in 0..<8 { log[at + i] = UInt8((v >> (8 * UInt64(i))) & 0xFF) } }
put(807_179_225, 32); put(576_522_413, 48); put(367, 112); put(8078, 128); put(39, 144); put(0, 160); put(2, 176)
let ssd = NVMeSmart.parse(log)
check(ssd?.percentUsed == 11 && ssd?.spare == 100 && ssd?.spareThreshold == 99 && ssd?.tempC == 33, "SMART: wear, spare, temperature")
check(ssd?.unitsRead == 807_179_225 && ssd?.unitsWritten == 576_522_413 && ssd?.powerOnHours == 8078, "SMART: counters")
check(ssd?.powerCycles == 367 && ssd?.unsafeShutdowns == 39 && ssd?.mediaErrors == 0 && ssd?.errorLogEntries == 2, "SMART: events")
check(NVMeSmart.parse([UInt8](repeating: 0, count: 100)) == nil, "SMART: short log refused")

// Text.
check(HealthRules.gbText(5.66) == "5,7 GB" && HealthRules.gbText(1234) == "1.234 GB", "Vietnamese numbers: \(HealthRules.gbText(1234))")

print(failures == 0 ? "OK — \(checks) health checks passed" : "\(failures)/\(checks) health checks FAILED")
exit(failures == 0 ? 0 : 1)
