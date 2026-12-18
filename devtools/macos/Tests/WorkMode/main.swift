import Foundation

// Tests for Work mode (Tools/WorkMode.swift): mode picking, saved values, root commands, pmset/ifconfig text.
// Made-up modes and text only: nothing here touches the display, pmset or ifconfig.

var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

func mode(_ w: Int, _ h: Int, _ scale: Int, _ hz: Double) -> DisplayMode {
    DisplayMode(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, refresh: hz)
}
let rates: [Double] = [120, 60, 59.93998718261719, 50, 48]
// A 14"/16" MacBook Pro-like list: Retina sizes plus a few non-Retina ones.
let macbook = rates.flatMap { r in [mode(1728, 1117, 2, r), mode(1512, 982, 2, r), mode(1920, 1200, 1, r), mode(2056, 1329, 2, r),
                                    mode(2336, 1460, 1, r), mode(1168, 730, 2, r)] }

// ids
check(mode(1920, 1200, 1, 60).id == "1920x1200@1x@60", "id")
check(mode(1728, 1117, 2, 59.94).id == "1728x1117@2x@60", "id rounds Hz")
check(DisplayMode(id: "1920x1200@1x@60") == mode(1920, 1200, 1, 60), "id round trip")
check(DisplayMode(id: "1728x1117@2x@120")?.pixelWidth == 3456, "pixels from scale")
for bad in ["", "1920x1200", "1920x1200@1x", "axb@1x@60", "1920x1200@0x@60", "1920x1200@1@60", "0x1@1x@60"] {
    check(DisplayMode(id: bad) == nil, "bad id \(bad)")
}
check(mode(1920, 1200, 1, 60).label == "1920 × 1200 · 60 Hz" && mode(1728, 1117, 2, 120).label == "1728 × 1117 Retina · 120 Hz", "labels")

// exact pick: points + scale + closest refresh
let exact = ModePick.pick(macbook, DisplayMode(id: ModePick.remoteDefault)!)
check(exact?.exact == true && exact?.mode == mode(1920, 1200, 1, 60), "1920x1200 1x 60 Hz: \(String(describing: exact))")
let near = ModePick.pick(macbook, DisplayMode(id: "1920x1200@1x@55")!)
check(near?.mode.refresh == 59.93998718261719 && near?.exact == true, "closest refresh to 55")
check(ModePick.pick(macbook, DisplayMode(id: "1920x1200@1x@100")!)?.mode.refresh == 120, "closest refresh to 100")
check(ModePick.pick(macbook, DisplayMode(id: "1728x1117@2x@60")!)?.mode == mode(1728, 1117, 2, 60), "Retina target stays Retina")
// Same points, other scale: not exact.
let noRetina1728 = ModePick.pick(macbook, DisplayMode(id: "1728x1117@1x@60")!)
check(noRetina1728?.exact == false, "1728x1117 at 1x does not exist")

// fallback: non-Retina, ≥ 1600 points, fewest pixels
check(noRetina1728?.mode == mode(1920, 1200, 1, 60), "fallback is 1920x1200 1x (fewer pixels than 2336x1460)")
let small = rates.flatMap { r in [mode(1440, 900, 1, r), mode(1680, 1050, 1, r), mode(2560, 1600, 1, r), mode(1680, 1050, 2, r)] }
let f = ModePick.pick(small, DisplayMode(id: "1920x1200@1x@60")!)
check(f?.exact == false && f?.mode == mode(1680, 1050, 1, 60), "fallback skips < 1600 and Retina: \(String(describing: f))")
check(ModePick.pick([mode(1440, 900, 1, 60), mode(1728, 1117, 2, 60)], DisplayMode(id: "1920x1200@1x@60")!) == nil, "no fallback → nil")
check(ModePick.pick([], DisplayMode(id: "1920x1200@1x@60")!) == nil, "no modes")

// restore and the display's default
check(ModePick.restore(macbook, mode(1728, 1117, 2, 120)) == mode(1728, 1117, 2, 120), "restore exact")
check(ModePick.restore(macbook, mode(1800, 1169, 2, 120)) == nil, "restore missing size")
check(ModePick.fallbackDefault([mode(1512, 982, 2, 60), mode(1512, 982, 2, 120)]) == mode(1512, 982, 2, 120), "default at its fastest")

// Settings list: one row per size and whole Hz, wide first, 1x before 2x at the same size
let list = ModePick.choices(macbook)
check(list.count == macbook.count - 6, "59.94 folded into 60: \(list.count)")
check(list.first == mode(2336, 1460, 1, 120), "widest, fastest first: \(String(describing: list.first))")
check(list.first { $0.id == "1920x1200@1x@60" }?.refresh == 60, "the 60.0 one stays")
check(Set(list.map(\.id)).count == list.count, "ids unique")

// saved values
let t0 = Date(timeIntervalSince1970: 1_800_000_000)
let before = WorkReading(sleepDisabled: false, awdlUp: true, lowPower: false, lowPowerBattery: 1, lowPowerAC: 0,
                         display: mode(1728, 1117, 2, 120), displayKey: "1552-41040-1", sharing: false)
let first = WorkPlan.remember(existing: nil, now: before, eco: false, at: t0)
check(first.display == mode(1728, 1117, 2, 120) && first.displayKey == "1552-41040-1", "display kept")
check(!first.sleepDisabled && first.awdlUp && !first.eco && first.since == t0, "first save")
// Remote twice: the second reading (already Remote) does not overwrite the first.
let during = WorkReading(sleepDisabled: true, awdlUp: false, lowPower: true, lowPowerBattery: 1, lowPowerAC: 1,
                         display: mode(1920, 1200, 1, 60), displayKey: "1552-41040-1", sharing: true)
let again = WorkPlan.remember(existing: first, now: during, eco: false, at: t0.addingTimeInterval(60))
check(again == first, "second Remote keeps the first values")
// Eco on later: Low Power saved from the reading at that moment, the rest kept.
let ecoLater = WorkPlan.remember(existing: first, now: before, eco: true)
check(ecoLater.lowPowerBattery == 1 && ecoLater.lowPowerAC == 0 && ecoLater.display == first.display && ecoLater.since == t0, "eco adds low power")
// Eco on twice: the second reading (Low Power already on) does not overwrite.
check(WorkPlan.remember(existing: ecoLater, now: during, eco: true) == ecoLater, "eco twice keeps the first")
check(!WorkPlan.remember(existing: ecoLater, now: during, eco: false).eco, "eco off drops low power")
check(WorkPlan.remember(existing: nil, now: WorkReading(sleepDisabled: false, awdlUp: nil, lowPower: false, display: nil, sharing: false), eco: false).awdlUp,
      "no awdl0: saved as up (Normal brings it up, harmless)")

// root commands
let remote = WorkPlan.remoteScript(existing: nil, eco: false)
check(remote == "/usr/bin/pmset -a disablesleep 1 && /sbin/ifconfig awdl0 down", "remote: \(remote)")
check(WorkPlan.remoteScript(existing: nil, eco: true).hasSuffix("&& /usr/bin/pmset -a lowpowermode 1"), "remote eco")
check(WorkPlan.remoteScript(existing: ecoLater, eco: false).hasSuffix("-b lowpowermode 1 && /usr/bin/pmset -c lowpowermode 0"), "eco off puts low power back")
check(WorkPlan.normalScript(first) == "/usr/bin/pmset -a disablesleep 0 && /sbin/ifconfig awdl0 up", "normal: \(WorkPlan.normalScript(first))")
check(WorkPlan.normalScript(ecoLater).hasSuffix("&& /usr/bin/pmset -b lowpowermode 1 && /usr/bin/pmset -c lowpowermode 0"), "normal restores low power per source")
var wasOff = first; wasOff.sleepDisabled = true; wasOff.awdlUp = false
check(WorkPlan.normalScript(wasOff) == "/usr/bin/pmset -a disablesleep 1", "normal keeps what was there before")
check(WorkPlan.remoteScript(existing: nil, eco: false, awdl: false) == "/usr/bin/pmset -a disablesleep 1", "no awdl0: no ifconfig step")
check(WorkPlan.normalScript(first, awdl: false) == "/usr/bin/pmset -a disablesleep 0", "no awdl0 on Normal either")
check(WorkPlan.normalScript(nil) == "/usr/bin/pmset -a disablesleep 0 && /sbin/ifconfig awdl0 up", "normal without saved values")
for s in [remote, WorkPlan.normalScript(ecoLater), WorkPlan.awdlOffScript] {
    check(!s.contains("\"") && !s.contains("'") && !s.contains("\\") && !s.contains(";"), "no quotes for the AppleScript line: \(s)")
}

// pmset / ifconfig text
let pmsetOff = """
System-wide power settings:
Currently in use:
 standby              1
 Sleep On Power Button 1
 lowpowermode         0
 sleep                0 (sleep prevented by coreaudiod)
"""
let pmsetOn = """
System-wide power settings:
 SleepDisabled\t\t1
Currently in use:
 lowpowermode         1
 sleep                1
"""
check(!WorkParse.sleepDisabled(pmsetOff) && WorkParse.sleepDisabled(pmsetOn), "SleepDisabled")
check(!WorkParse.lowPower(pmsetOff) && WorkParse.lowPower(pmsetOn), "lowpowermode")
let custom = """
Battery Power:
 lowpowermode         1
 sleep                1
AC Power:
 sleep                0
 lowpowermode         0
"""
let lp = WorkParse.lowPowerBySource(custom)
check(lp.battery == 1 && lp.ac == 0, "per source: \(lp)")
check(WorkParse.lowPowerBySource("").battery == nil, "empty")
check(WorkParse.interfaceUp("awdl0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500\n") == true, "awdl up")
check(WorkParse.interfaceUp("awdl0: flags=8822<BROADCAST,SMART,SIMPLEX,MULTICAST> mtu 1500\n") == false, "awdl down")
check(WorkParse.interfaceUp("awdl0: flags=8822<BROADCAST,UPPER> mtu 1500") == false, "UP must be a whole flag")
check(WorkParse.interfaceUp("ifconfig: interface awdl0 does not exist") == nil, "no interface")

// store survives a restart (a new store on the same file)
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("work-mode-test-\(getpid())")
let url = dir.appendingPathComponent("work-mode.json")
let store = WorkStore(url: url)
check(store.load() == nil, "empty store = Normal")
check(store.save(ecoLater), "save")
check(WorkStore(url: url).load() == ecoLater, "loaded back exactly")
store.clear()
check(WorkStore(url: url).load() == nil, "cleared")
try? "{bad".write(to: url, atomically: true, encoding: .utf8)
check(store.load() == nil, "broken file reads as nothing")
try? FileManager.default.removeItem(at: dir)

print(failures == 0 ? "Work mode tests: \(checks) passed" : "Work mode tests: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)
