import Foundation

// Tests for Work mode (Tools/WorkMode.swift): mode picking, saved values, root commands, pmset/ifconfig text.
// Made-up modes and text only: nothing here touches the display, pmset or ifconfig. The screen saver preference is a
// pretend one; the code that writes the real one (WorkModeSystem.swift) is not part of this program.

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

// the idle screen saver: reading the preference
check(IdleTime(preference: nil) == .notSet && IdleTime(preference: 600) == .seconds(600) && IdleTime(preference: "600") == .text("600"), "idle time read")
for odd in [true, 1.5, "soon", [1], Data()] as [Any] { check(IdleTime(preference: odd) == nil, "not restorable: \(odd)") }
check(IdleTime.notSet.preference == nil && IdleTime.seconds(600).preference as? Int == 600 && IdleTime.text("600").preference as? String == "600", "idle time written")
check(IdleTime.never.isNever && IdleTime.text("0").isNever && !IdleTime.notSet.isNever && !IdleTime.seconds(1200).isNever, "never")
check(WorkParse.displaySleep(" displaysleep         10 (display sleep prevented by x)\n") == 10 && WorkParse.displaySleep(pmsetOff) == nil, "displaysleep")

/// A pretend preference. `file` is looked at on every write, to see what was saved by then.
final class FakeIdle {
    var value: IdleTime?, writes: [IdleTime] = [], works = true, savedAtWrite: [WorkSaved?] = []
    let store: WorkStore
    init(_ v: IdleTime?, _ store: WorkStore) { value = v; self.store = store }
    var preference: IdlePreference {
        IdlePreference(read: { self.value }, write: { v in
            self.savedAtWrite.append(self.store.load())
            guard self.works else { return false }
            self.value = v; self.writes.append(v); return true
        })
    }
}
let idleDir = FileManager.default.temporaryDirectory.appendingPathComponent("work-idle-test-\(getpid())")
func setup(_ v: IdleTime?, line: Int = #line) -> (FakeIdle, WorkSwitch) {
    let store = WorkStore(url: idleDir.appendingPathComponent("\(line)/work-mode.json")), f = FakeIdle(v, store)
    return (f, WorkSwitch(store: store, idle: f.preference))
}
func remoteOn(_ w: WorkSwitch, _ outcome: RootOutcome = .ok, stopLock: Bool = true) -> (saved: WorkSaved?, lock: WorkSwitch.Lock) {
    w.remote(after: outcome, existing: w.store.load(), before: before, eco: false, stopLock: stopLock, at: t0)
}
func normalOn(_ w: WorkSwitch, _ outcome: RootOutcome = .ok) -> (saved: WorkSaved?, lock: WorkSwitch.Lock) {
    w.normal(after: outcome, existing: w.store.load())
}

// Remote then Normal puts back exactly what was there: a number, text, "not set", and 0.
for was in [IdleTime.seconds(600), .text("600"), .notSet, .never, .text("0")] {
    let (f, w) = setup(was, line: abs("\(was)".hashValue))
    check(remoteOn(w).lock == .fine && f.value == .never && w.store.load()?.idleTime == was, "Remote stops the lock, keeps \(was)")
    check(f.savedAtWrite.allSatisfy { $0?.idleTime == was }, "on disk before the lock stops: \(was)")
    let again = remoteOn(w)
    check(again.saved?.idleTime == was && again.lock == .fine && f.value == .never, "second Remote keeps \(was)")
    check(normalOn(w) == (nil, was.isNever ? .fine : .lockOnce) && f.value == was && w.store.load() == nil, "Normal puts back \(was)")
}

// A cancelled prompt or a failed root step changes nothing, on the way in and on the way out.
for bad in [RootOutcome.cancelled, .failed("pmset")] {
    let (f, w) = setup(.seconds(600), line: bad == .cancelled ? 1 : 2)
    check(remoteOn(w, bad) == (nil, .fine) && f.value == .seconds(600) && f.writes.isEmpty && w.store.load() == nil, "Remote \(bad)")
    _ = remoteOn(w)
    let kept = w.store.load(), n = f.writes.count
    check(remoteOn(w, bad) == (kept, .fine) && normalOn(w, bad) == (kept, .fine), "in Remote, \(bad): still in Remote")
    check(f.value == .never && f.writes.count == n && w.store.load() == kept, "in Remote, \(bad): nothing written")
}

// The user sets a time while in Remote: Normal leaves it; choosing a mode again stops the lock and Normal returns to theirs.
do {
    let (f, w) = setup(.notSet)
    _ = remoteOn(w); f.value = .seconds(300)
    check(normalOn(w) == (nil, .lockOnce) && f.value == .seconds(300), "the user's own time stays")
}
do {
    let (f, w) = setup(.notSet)
    _ = remoteOn(w); f.value = .seconds(300)
    check(remoteOn(w, stopLock: false).lock == .fine && f.value == .seconds(300), "Eco leaves the user's time alone")
    check(remoteOn(w).lock == .fine && f.value == .never, "a mode picked again stops the lock")
    check(normalOn(w).saved == nil && f.value == .seconds(300), "Normal returns to the user's latest time")
}

// Failures never leave the lock off with nothing saved.
do {
    let (f, _) = setup(.seconds(600))
    let blocked = WorkSwitch(store: WorkStore(url: URL(fileURLWithPath: "/dev/null/work-mode.json")), idle: f.preference)
    check(remoteOn(blocked).lock == .notStopped && f.writes.isEmpty, "file not saved: the lock stays on")
}
do {
    let (f, w) = setup(nil)
    check(remoteOn(w).lock == .notStopped && f.writes.isEmpty && w.store.load()?.idleTime == nil, "unreadable value: left alone, said")
    check(normalOn(w) == (nil, .fine) && f.writes.isEmpty, "and Normal leaves it too")
}
do {
    let (f, w) = setup(.seconds(600))
    _ = remoteOn(w); f.works = false
    let r = normalOn(w)
    check(r.lock == .notRestored && r.saved?.idleTime == .seconds(600) && w.store.load() == r.saved, "not put back: the value stays saved")
    f.works = true
    check(normalOn(w) == (nil, .lockOnce) && f.value == .seconds(600), "Normal again puts it back")
}

// A file from before this existed: decodes, keeps its values, and says "never recorded" rather than "not set".
let oldJSON = """
{ "awdlUp": true, "display": { "height": 1117, "pixelHeight": 2234, "pixelWidth": 3456, "refresh": 120, "width": 1728 },
  "displayKey": "1-2-3", "since": "2026-12-21T07:10:57Z", "sleepDisabled": false }
"""
for button in [false, true] {
    let (f, w) = setup(.notSet, line: button ? 3 : 4)
    try? FileManager.default.createDirectory(at: w.store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? oldJSON.write(to: w.store.url, atomically: true, encoding: .utf8)
    guard let old = w.store.load() else { check(false, "old file decodes"); continue }
    check(old.idleTime == nil && old.awdlUp && !old.sleepDisabled && old.displayKey == "1-2-3" && old.display == mode(1728, 1117, 2, 120), "old file keeps its values")
    if button {
        let r = w.stopLock(existing: old)
        var rest = r.saved; rest.idleTime = nil
        check(r.lock == .fine && r.saved.idleTime == .notSet && rest == old && f.value == .never && w.store.load() == r.saved, "the button stops the lock, rest kept")
        check(normalOn(w) == (nil, .lockOnce) && f.value == .notSet, "and Normal puts it back")
    } else {
        check(remoteOn(w, stopLock: false).saved == old && f.writes.isEmpty, "Eco on an old file: lock untouched, still not recorded")
        check(normalOn(w) == (nil, .fine) && f.writes.isEmpty, "Normal from an old file leaves the preference alone")
    }
}
try? FileManager.default.removeItem(at: idleDir)
check(!FileManager.default.fileExists(atPath: idleDir.path), "nothing left behind")

print(failures == 0 ? "Work mode tests: \(checks) passed" : "Work mode tests: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)
