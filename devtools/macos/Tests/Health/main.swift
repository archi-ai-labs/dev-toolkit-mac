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
check(ssdSay.contains("Xem Shop đang ghi gì trước.") && !ssdSay.contains("swap") && !ssdSay.contains("chưa rõ"), "no word of swap when it wrote nothing: \(ssdSay)")
// The Mac of 2026-12-24: 644 GB in a day, 267 of them by oMLX, 4 by swap.
let omlx = (0...96).map { i in wrote(sample(t0 + Double(i) * H / 4, swapouts: Double(i) / 96 * 4.1, units: 1_000_000 + Double(i) / 96 * 644e9 / HealthRules.ssdUnit), i > 0 ? [("oMLX", "python", 267e9 / 96)] : []) }
let omlxSay = HealthRules.alerts(omlx, t).first { $0.key == "ssd.write" }?.advice ?? ""
check(omlxSay == "oMLX ghi nhiều nhất: 267 GB trong 24 giờ qua. Swap ghi 4,1 GB. Xem oMLX đang ghi gì trước. Còn 373 GB chưa rõ do đâu: macOS không cho xem tiến trình hệ thống ghi bao nhiêu.", "follows what wrote most and says what is not known: \(omlxSay)")
let swapper = (0...96).map { i in wrote(sample(t0 + Double(i) * H / 4, swapouts: Double(i) / 96 * 300, units: 1_000_000 + Double(i) / 96 * 340e9 / HealthRules.ssdUnit), [("Shop", "Shop", 0.1e9)]) }
let swapSay = HealthRules.alerts(swapper, t).first { $0.key == "ssd.write" }?.advice ?? ""
check(swapSay.hasPrefix("Swap ghi nhiều nhất: 300 GB trong 24 giờ qua. Đóng bớt app nặng") && !swapSay.contains("chưa rõ"), "swap first only when swap wrote most: \(swapSay)")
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
/// Readings a quarter of an hour apart of one app with these sizes, GB.
func sizes(_ v: [Double], app: String = "oMLX", key: (Int) -> String = { _ in "10:1" }) -> [HealthSample] {
    v.enumerated().map { i, g in sample(t0 + Double(i) * H / 4, procs: [proc(key(i), app, g)]) }
}
let leaks = { (v: [Double]) in keys(sizes(v)).contains("proc.grow:oMLX") }
check(leaks([1.5, 1.9, 2.3, 2.6, 3]) && leaks([2, 5, 8, 11, 14]) && leaks([1, 1, 1, 1.4, 1.9, 2.3, 2.8]), "growing reading after reading looks like a leak")
check(!leaks([1.7, 1.7, 1.7, 1.7, 17.8]) && !leaks([1.7, 17.8, 17.8, 17.9, 17.8]) && !leaks([1.7, 17.8, 15.9, 15.9, 16.2]), "a model loaded in one step is not a leak, at any moment of the hour after")
check(!leaks([1.6, 7, 12, 16.7, 16.7]), "no longer growing")
check(leaks([1.6, 1.6, 7, 12, 16.7]) && !leaks([16.7, 1.6, 1.6, 7, 12, 16.7]), "loaded slowly, but it had been this large and gave it back")
check(leaks([3, 1.5, 1.5, 3, 5, 7, 9]), "past everything it held before: still a leak")
check(!leaks([1.5, 2.3, 1.6, 2.4, 3]), "gives back on the way")
check(!keys([sizes([1.5, 1.5, 1.5, 1.5, 3])[0], sizes([1.5, 1.5, 1.5, 1.5, 3])[4]]).contains("proc.grow:oMLX"), "two readings an hour apart cannot tell a leak from a load")
check(!keys(sizes([1.5, 1.9, 2.3, 2.6, 3]) { $0 < 4 ? "10:1" : "12:9" }).contains("proc.grow:oMLX"), "a restarted process (new key) is not growth")
check(HealthRules.growth(sizes([1.7, 17.8, 17.8, 17.9, 17.8]), 4) == 0 && HealthRules.growth(sizes([1, 2, 3, 4, 5]), 4).map { abs($0 - 4) < 0.01 } == true && HealthRules.growth(sizes([1, 2]), 1) == nil, "the limits page counts it as the warning does")
// A large app while the Mac has RAM to spare: said, but not as an alarm and with nothing to close.
func bigApp(mem: Double?, swap: Double = 1) -> HealthAlert? {
    var s = sample(t0, swap: swap, procs: [proc("10:1", "oMLX", 16.7)]); s.memUsedPercent = mem
    return HealthRules.alerts([s], t).first { $0.key == "proc.ram:oMLX" }
}
check(bigApp(mem: 52)?.level == .warn && bigApp(mem: 52)?.advice == "RAM của máy vẫn đủ: đang dùng 52%. Chưa cần đóng app nào.", "RAM to spare: \(bigApp(mem: 52)?.advice ?? "")")
check(bigApp(mem: 96)?.level == .bad && bigApp(mem: 96)?.advice.contains("Khởi động lại oMLX") == true && bigApp(mem: 52, swap: 9)?.level == .bad && bigApp(mem: nil)?.level == .bad, "short of RAM, swapping, or not known: as before")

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

// ---- Limits a person sets (HealthLimits.swift) ----
func file(_ json: String) -> HealthThresholds { (try? JSONDecoder().decode(HealthThresholds.self, from: Data(json.utf8))) ?? HealthThresholds() }
let std = HealthThresholds()
for m in HealthMeasure.allCases { check(std[m].fits(m) && std[m].on, "the standard limits make sense: \(m)") }
// A file from before there was a second limit: what it says stays, serious moves out of its way.
let older = file(#"{"swapUsedGB": 20, "batteryCapacityPercent": 65, "uptimeDays": 10, "intervalMinutes": 30}"#)
check(older[.swap] == HealthLimit(warn: 20, bad: 40) && older[.uptime] == HealthLimit(warn: 10, bad: 14) && older.intervalMinutes == 30, "an older file keeps its limits: \(older[.swap])")
check(older[.batteryCapacity].warn == 65 && older[.batteryCapacity].bad < 65, "lower is worse: serious under it")
// Damage of every kind ends in limits that can be used.
for bad in [#"{"swapUsedGB": -5, "swapUsedSeriousGB": 1e300}"#, #"{"swapUsedGB": "8", "uptimeDays": 7.5, "off": "swap.used"}"#, #"{"swapUsedGB": 16, "swapUsedSeriousGB": 8}"#, #"{"batteryCapacityPercent": 0, "batteryCapacitySeriousPercent": 100}"#,
            #"{"chargeAbovePercent": 100, "chargeAboveSeriousPercent": 100, "ssdWearPercentPerWeek": 99}"#, #"{"off": ["swap.used", "swap.used", "nothing"], "repeatHours": -1, "intervalMinutes": 0}"#, "[]", "{", ""] {
    let r = file(bad)
    check(HealthMeasure.allCases.allSatisfy { r[$0].fits($0) } && r.repeatHours >= 1 && r.intervalMinutes >= 5, "usable after \(bad)")
}
check(file(#"{"off": ["swap.used", "swap.used", "nothing"]}"#).off == ["swap.used"], "only known measures are off, once")
// What is in use right now: the same defaults as the colours, from the limit itself, and no alert of its own.
check(std.live == .standard, "the file and the colours start from the same limits")
check(older.live == .standard, "a file from before these four: their defaults, and the rest as it was")
let own = file(#"{"swapUsedGB": 12, "memoryUsedPercent": 70, "memoryUsedSeriousPercent": 80, "diskUsedPercent": 95, "batteryLowPercent": 30, "off": ["cpu.busy"]}"#)
check(own.live.memory == .init(warn: 70, bad: 80) && own.live.disk.warn == 95 && own.live.disk.bad > 95 && own.live.battery == .init(warn: 30, bad: 10) && !own.live.cpu.on && own.swapUsedGB == 12, "one's own, mended where they cross: \(own.live)")
for m in HealthMeasure.allCases where m.live {
    check(std[m].level(m, std[m].warn) == .warn && std[m].level(m, std[m].bad) == .bad && std[m].level(m, std[m].warn + (m.lowIsWorse ? 1 : -1)) == nil, "from the number itself: \(m)")
    let p = [HealthMeasure.memory: std.live.memory, .disk: std.live.disk, .cpu: std.live.cpu, .batteryLow: std.live.battery][m]!
    for v in stride(from: 0.0, through: 100, by: 0.5) { check((p.level(v, lowIsWorse: m.lowIsWorse) == .hot) == (std[m].level(m, v) == .bad) && (p.level(v, lowIsWorse: m.lowIsWorse) == .normal) == (std[m].level(m, v) == nil), "\(m) at \(v)") }
}
var crowded = sample(t0, pct: 3); crowded.memUsedPercent = 99; crowded.diskUsedPercent = 99
check(HealthRules.alerts([crowded], std).isEmpty, "they colour, and notify nobody: \(HealthRules.alerts([crowded], std))")

// From the page: all or none.
let taken = std.taking(["swap.used": ["warn": 12.0, "bad": 20.0, "on": true], "uptime": ["warn": 9.0, "bad": 21.0, "on": false]])
check(taken?[.swap] == HealthLimit(warn: 12, bad: 20) && taken?[.uptime] == HealthLimit(warn: 9, bad: 21, on: false) && taken?.off == ["uptime"], "limits from the page")
check(taken.map { file(String(decoding: try! JSONEncoder().encode($0), as: UTF8.self)) } == taken, "saved and read back the same")
for (why, x) in [("unknown", ["disk": ["warn": 1.0, "bad": 2.0, "on": true]]), ("crossed", ["swap.used": ["warn": 20.0, "bad": 12.0, "on": true]]), ("equal once rounded", ["uptime": ["warn": 7.1, "bad": 7.4, "on": true]]),
                 ("too high", ["swap.used": ["warn": 12.0, "bad": 900.0, "on": true]]), ("incomplete", ["swap.used": ["warn": 12.0]]), ("not a number", ["swap.used": ["warn": Double.nan, "bad": 20.0, "on": true]])] as [(String, [String: Any])] {
    check(std.taking(x) == nil, "refused: \(why)")
}
// The alerts follow them.
func level(_ h: [HealthSample], _ key: String, _ t: HealthThresholds) -> HealthAlert.Level? { HealthRules.alerts(h, t).first { $0.key == key }?.level }
check(level([sample(t0, swap: 9)], "swap.used", std) == .warn && level([sample(t0, swap: 17)], "swap.used", std) == .bad, "attention, then serious")
check(level([sample(t0, swap: 9)], "swap.used", taken!) == nil && level([sample(t0, swap: 13)], "swap.used", taken!) == .warn, "a limit of one's own")
check(level([sample(t0, boot: t0 - 40 * D)], "uptime", std) == .bad && level([sample(t0, boot: t0 - 40 * D)], "uptime", taken!) == nil, "switched off: no alert")
check(level([sample(t0, cap: 75)], "bat.capacity", std) == .warn && level([sample(t0, cap: 69)], "bat.capacity", std) == .bad, "capacity: lower is worse")
check(HealthRules.alerts([sample(t0, swap: 17)], std).first { $0.key == "swap.used" }?.title.contains(HealthRules.gbText(16)) == true, "a serious alert names the limit it passed")
var faulty = sample(t0); faulty.ssd?.mediaErrors = 1
var allOff = std; for m in HealthMeasure.allCases { allOff[m].on = false }
check(HealthRules.alerts([faulty], allOff).map(\.key) == ["ssd.errors"], "a failing SSD warns whatever is switched off")
let graver = HealthRules.toNotify(HealthRules.alerts([sample(t0, swap: 17)], std), sent: ["swap.used|warn": t0 - 60], now: t0, repeatHours: 24)
check(graver.send.map(\.key) == ["swap.used"], "getting serious is told even if attention was told a minute ago")

// Saved on disk: a file that cannot be read is kept beside the new one.
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("health-tests-\(ProcessInfo.processInfo.processIdentifier)"), url = dir.appendingPathComponent("mac-health.json")
check(HealthStore.save(taken!, to: url) && HealthStore.loadThresholds(url) == taken, "saved to a file")
try? Data("{ damaged".utf8).write(to: url)
check(HealthStore.loadThresholds(url) == std, "a damaged file: the standard limits")
check(HealthStore.save(taken!, to: url) && HealthStore.loadThresholds(url) == taken && (try? String(contentsOf: url.appendingPathExtension("damaged"), encoding: .utf8)) == "{ damaged", "the damaged file is kept aside")
// The copy in memory that every colour reads.
check(HealthStore.save(own, to: url) && HealthStore.refreshLive(url) && LiveLimits.now == own.live && !HealthStore.refreshLive(url), "read once, then only when the file changes")
try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: url.path)
check(!HealthStore.refreshLive(url), "a new date with the same limits changes nothing")
try? FileManager.default.removeItem(at: dir)
check(HealthStore.refreshLive(url) && LiveLimits.now == .standard, "the file is gone: the defaults")

// ---- This Mac's own days ----
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let noon = (t0 / D).rounded(.down) * D + 8 * H
/// `n` days ending at `noon`'s day, 16 readings a day from 08:00; `swap` GB by day.
func month(_ n: Int, per: Int = 16, _ swap: (Int) -> Double) -> [HealthSample] {
    (0..<n).flatMap { i in (0..<per).map { j in
        sample(noon + Double(i - n + 1) * D + Double(j) * 900, boot: noon - 60 * D, swap: j == 5 ? swap(i) : 1, units: 1_000_000 + Double(i * 16 + j) * 1000, cap: 90 - i / 20, procs: [proc("1:1", "Studio", 2 + Double(j % 2))]) } }
}
let ten = HealthRules.habits(month(10) { Double($0) + 1 }, calendar: utc)
check(ten[.swap]?.map(\.value) == (1...10).map(Double.init), "the worst of each day: \(String(describing: ten[.swap]))")
check(ten[.app]?.allSatisfy { abs($0.value - 3) < 0.001 } == true && ten[.growth]?.count == 10, "apps and growth by day")
check(HealthRules.habits(month(5, per: 3) { _ in 9 }, calendar: utc).isEmpty, "days with a few readings are not counted")
check(HealthRules.habits(month(31) { _ in 2 }, calendar: utc)[.swap]?.count == 30, "never more than 30 days")
check(HealthRules.habits([], calendar: utc).isEmpty && HealthRules.current([]).isEmpty, "no readings")
// Readings from before they were kept have none of the new numbers: no day is made up for them.
check(ten[.memory] == nil && ten[.disk] == nil && ten[.cpu] == nil, "no history, no days")
let kept = HealthRules.habits(month(8) { _ in 1 }.enumerated().map { i, s in var s = s; s.memUsedPercent = 60 + Double(i % 16); s.diskUsedPercent = 70; s.battery?.onAC = i < 16; return s }, calendar: utc)
check(kept[.memory]?.map(\.value) == Array(repeating: 75, count: 8) && kept[.disk]?.count == 8, "the fullest of each day")
check(kept[.batteryLow]?.count == 7 && kept[.batteryLow]?.first?.value == 50, "battery: only days away from the charger")
let oldRow = try? JSONDecoder().decode(HealthSample.self, from: JSONEncoder().encode(sample(t0)))
check(oldRow != nil && oldRow?.memUsedPercent == nil, "a reading without them is still read")
let nowIs = HealthRules.current(month(10) { _ in 5 })
check(nowIs[.swap] == 1 && nowIs[.batteryCapacity] == 90 && nowIs[.charge] == nil, "the number now; charge only while plugged in: \(nowIs)")

// ---- Suggestions (HealthSuggest.swift) ----
let few = HealthRules.habits(month(6) { _ in 9 }, calendar: utc)
check(HealthSuggest.known(few).isEmpty && HealthSuggest.here(few, std).isEmpty, "six days are too few to suggest from")
check((try? HealthSuggest.read(#"{"limits":[{"measure":"swap.used","attention":12,"serious":20}]}"#, few, std)) == [], "and an AI does not get round that")
let busyDays = HealthRules.habits(month(20) { $0 % 2 == 0 ? 9 : 10 }, calendar: utc)
let mine = HealthSuggest.here(busyDays, std).first { $0.measure == .swap }
check(mine == .init(measure: .swap, warn: 11, bad: 19), "worked out here: 10 GB and a tenth, then 1.7 times: \(String(describing: mine))")
check(HealthSuggest.here(HealthRules.habits(month(20) { _ in 0.1 }, calendar: utc), std).first { $0.measure == .swap }?.warn == 4, "a quiet Mac is not nagged about next to nothing")
for p in HealthSuggest.here(busyDays, std) { check(HealthLimit(warn: p.warn, bad: p.bad).fits(p.measure), "its own suggestions make sense: \(p)") }
let facts = HealthSuggest.facts(busyDays, now: nowIs, std, ramGB: 16, server: false), sent = HealthSuggest.text(facts)
check(facts.measures.first { $0.measure == "swap.used" }.map { $0.low == 9 && $0.usual == 9 && $0.high == 10 && $0.days == 20 && $0.days_over_attention == 20 } == true, "the numbers of a measure")
check(!sent.contains("Studio") && !sent.contains(NSUserName()) && !sent.contains("/"), "no app, person or path is sent: \(sent.prefix(200))")
func ai(_ s: String) -> [HealthSuggest.Pick]? { try? HealthSuggest.read(s, busyDays, std) }
check(ai("Here you are:\n```json\n{\"limits\":[{\"measure\":\"swap.used\",\"attention\":12,\"serious\":20.04}]}\n```") == [.init(measure: .swap, warn: 12, bad: 20)], "read out of the words around it")
check(ai(#"{"limits":[]}"#) == [] && ai(#"{"limits":[{"measure":"swap.used","attention":8,"serious":16}]}"#) == [], "nothing to change")
for nonsense in ["", "I cannot help with that.", "{}", "}{", #"{"limits":[{"measure":"disk","attention":1,"serious":2}]}"#, #"{"limits":[{"measure":"swap.used","attention":20,"serious":12}]}"#,
                 #"{"limits":[{"measure":"swap.used","attention":12,"serious":9000}]}"#, #"{"limits":[{"measure":"swap.used","attention":"12","serious":20}]}"#, #"{"limits":[{"measure":"swap.used","attention":true,"serious":20}]}"#,
                 #"{"limits":[{"measure":"swap.used","attention":12}]}"#, #"{"limits":[{"measure":"swap.used","attention":12,"serious":20},{"measure":"swap.used","attention":13,"serious":21}]}"#,
                 #"{"limits":[{"measure":"swap.used","attention":12,"serious":20},{"measure":"bat.capacity","attention":80,"serious":90}]}"#] {
    check(ai(nonsense) == nil, "nothing is used from: \(nonsense)")
}
check(ai(#"{"limits":[{"measure":"swap.used","attention":3,"serious":20}]}"#) == [], "a limit that warns every day does not follow from the days")
check(ai(#"{"limits":[{"measure":"swap.used","attention":60,"serious":90}]}"#) == [], "nor one this Mac never comes near")
check(ai(#"{"limits":[{"measure":"bat.capacity","attention":70,"serious":60},{"measure":"bat.temp","attention":45,"serious":50}]}"#) == [], "wear: never looser than the standard")
check(ai(#"{"limits":[{"measure":"bat.temp","attention":38,"serious":43}]}"#)?.count == 1, "wear: stricter is fine")

print(failures == 0 ? "OK — \(checks) health checks passed" : "\(failures)/\(checks) health checks FAILED")
exit(failures == 0 ? 0 : 1)
