import Foundation

var failures = 0
var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() { failures += 1; print("FAIL (line \(line)): \(message)") }
}
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

// CPU
do {
    let a = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
    let b = CPUTicks(user: 160, system: 70, idle: 900, nice: 70)   // +60 +20 +100 +20 = 200
    let u = CPUUsage.between(a, b)!
    check(near(u.user, 40), "user+nice = 80/200: \(u.user)")
    check(near(u.system, 10), "system = 20/200: \(u.system)")
    check(near(u.total, 50), "total 50%")

    check(CPUUsage.between(a, a) == nil, "no elapsed ticks → nil")

    let wrapA = CPUTicks(user: UInt32.max - 9, system: 0, idle: UInt32.max - 9, nice: 0)
    let wrapB = CPUTicks(user: 10, system: 0, idle: 10, nice: 0)     // +20 each after wrap
    let w = CPUUsage.between(wrapA, wrapB)!
    check(near(w.total, 50), "counter wrap handled: \(w.total)")

    let idleOnly = CPUUsage.between(CPUTicks(user: 0, system: 0, idle: 0, nice: 0),
                                    CPUTicks(user: 0, system: 0, idle: 100, nice: 0))!
    check(near(idleOnly.total, 0), "all idle → 0%")
}

// Memory
do {
    let gib: UInt64 = 1_073_741_824
    let page: UInt64 = 16_384
    let pagesPerGiB = gib / page
    let m = MemoryInfo.from(pageSize: page, total: 16 * gib,
                            internalPages: 7 * pagesPerGiB, purgeablePages: 1 * pagesPerGiB,
                            wiredPages: 2 * pagesPerGiB, compressorPages: 2 * pagesPerGiB,
                            externalPages: 3 * pagesPerGiB)
    check(m.app == 6 * gib, "app = internal - purgeable")
    check(m.used == 10 * gib, "used = app + wired + compressed")
    check(m.cached == 4 * gib, "cached = external + purgeable")
    check(near(m.usedPercent, 62.5), "10/16 = 62.5%: \(m.usedPercent)")

    let odd = MemoryInfo.from(pageSize: page, total: 0, internalPages: 1, purgeablePages: 5,
                              wiredPages: 0, compressorPages: 0, externalPages: 0)
    check(odd.app == 0, "purgeable > internal → no underflow")
    check(odd.usedPercent == 0, "total 0 → 0%")
}

// Live read (not sandboxed here; the sandboxed build is checked with --print)
do {
    check(Sampler.cpuTicks() != nil, "kernel CPU ticks readable")
    let m = Sampler.memory()
    check(m != nil, "kernel memory stats readable")
    if let m {
        check(m.total == ProcessInfo.processInfo.physicalMemory, "total = physical RAM")
        check(m.used > 0 && m.used <= m.total, "used within (0, total]")
    }
}

// Format
check(Fmt.percent(12.4) == "12%" && Fmt.percent(12.6) == "13%", "percent rounding")
check(Fmt.gb(1_073_741_824 * 3 / 2) == "1.5 GB", "GB format")

// Level
check(Level.cpu(queue: 0.9, celsius: 88, thermal: 1) == .normal && Level.gpu(celsius: 88, thermal: 0) == .normal, "hard work is no trouble")
check(Level.cpu(queue: 1.5, celsius: 60, thermal: 0) == .warm && Level.cpu(queue: 3, celsius: 60, thermal: 0) == .hot, "15 minutes of too much work is")
check(Level.cpu(queue: 0, celsius: 95, thermal: 0) == .warm && Level.gpu(celsius: 105, thermal: 0) == .hot, "so is a hot chip")
check(Level.cpu(queue: 0, celsius: 60, thermal: 2) == .warm && Level.gpu(celsius: 60, thermal: 3) == .hot, "and macOS slowing the Mac down")
check(Level.cpu(queue: nil, celsius: nil, thermal: 0) == .normal && Level.gpu(celsius: nil, thermal: 0) == .normal, "not measured: no verdict")
check((0...3).contains(Sampler.thermal()) && (Sampler.queue() ?? -1) >= 0, "both are read on this Mac")
for (used, want) in [(84.9, Level.normal), (85, .warm), (94.9, .warm), (95, .hot)] { check(Level.memory(used: used, pressure: 1) == want && Level.memory(used: used, pressure: nil) == want, "memory at \(used)%") }
check(Level.memory(used: 60, pressure: 2) == .warm && Level.memory(used: 90, pressure: 4) == .hot && Level.memory(used: 96, pressure: 2) == .hot, "macOS may warn earlier; the worse of the two counts")
LiveLimits.now.memory = .init(warn: 70, bad: 80)
check([69.9, 70, 80].map { Level.memory(used: $0, pressure: 1) } == [.normal, .warm, .hot], "a limit of one's own")
LiveLimits.now.memory.on = false
check(Level.memory(used: 99, pressure: 1) == .normal && Level.memory(used: 99, pressure: 2) == .warm, "switched off: only macOS's word is left")
LiveLimits.now = .standard
check(Level.memory(used: nil, pressure: nil) == .normal, "nothing read: no verdict")

// Which apps use the processor and the graphics chip
do {
    check(AppLoad.seconds("0:46.71") == 46.71 && AppLoad.seconds("113:58,50") == 6838.5 && AppLoad.seconds("2:03:04.50") == 7384.5 && AppLoad.seconds("-") == nil, "ps times")
    let ps = AppLoad.parse("  415 113:58.41 /Applications/Shop.app/Contents/Frameworks/Shop Helper (GPU).app/Contents/MacOS/Shop Helper (GPU)\n    1   0:10.00 /sbin/launchd\nnonsense\n")
    check(ps.count == 2 && ps[415]?.path.hasSuffix("Shop Helper (GPU)") == true && ps[1]?.seconds == 10, "ps lines, with spaces in the path")
    func reading(_ at: Double, _ p: [(Int32, String, Double)], _ g: [UInt64: AppLoad.Client]?) -> AppLoad.Reading {
        .init(at: at, procs: Dictionary(uniqueKeysWithValues: p.map { ($0.0, .init(pid: $0.0, path: $0.1, seconds: $0.2)) }), gpu: g)
    }
    let a = reading(100, [(1, "Shop", 50), (2, "Shop", 10), (3, "Mail", 900), (5, "Old", 80)], [7: .init(pid: 1, seconds: 4), 8: .init(pid: 3, seconds: 90)])
    let b = reading(110, [(1, "Shop", 70), (2, "Shop", 20), (3, "Mail", 900.1), (4, "New", 8), (5, "Reused", 2)], [7: .init(pid: 1, seconds: 9), 8: .init(pid: 3, seconds: 90), 9: .init(pid: 1, seconds: 1)])
    let t = AppLoad.top(a, b, cores: 10) { $1 }
    check(t.cpu == [.init(app: "Shop", share: 30), .init(app: "New", share: 8), .init(app: "Reused", share: 2)], "helpers count with their app, a new process counts from its start, a reused number is a new one, nothing under half a percent: \(t.cpu)")
    check(t.gpu == [.init(app: "Shop", share: 60)], "every connection of an app counts: \(t.gpu ?? [])")
    check(AppLoad.top(a, reading(110, [], nil), cores: 10) { $1 }.gpu == nil, "a Mac that does not tell gives no graphics list")
    check(AppLoad.top(reading(100, [], nil), b, cores: 10) { $1 }.gpu == [], "no first reading of the chip: no guess")
    check(AppLoad.top(a, b, cores: 10, limit: 1) { $1 }.cpu.count == 1 && AppLoad.top(b, b, cores: 10) { $1 }.cpu.isEmpty, "limit; no time passed")
}

// History
do {
    var h = History(capacity: 3)
    for v in [10.0, -5, 150, 40] { h.append(v) }
    check(h.values == [0, 100, 40], "history keeps last N, clamped 0…100")
}

// Memory segments
do {
    let g: UInt64 = 1_073_741_824
    let m = MemoryInfo(total: 8 * g, app: 2 * g, wired: 1 * g, compressed: 1 * g, cached: 2 * g)
    check(m.segments.enumerated().allSatisfy { near($0.element, [0.25, 0.125, 0.125, 0.25][$0.offset]) },
          "segments are shares of total")
    let over = MemoryInfo(total: 4 * g, app: 3 * g, wired: 2 * g, compressed: 1 * g, cached: 1 * g)
    check(near(over.segments.reduce(0, +), 1) && near(over.segments[1], 0.25) && over.segments[2] == 0,
          "segments clamp to 100%")
    check(MemoryInfo(total: 0, app: 1, wired: 1, compressed: 1, cached: 1).segments == [0, 0, 0, 0],
          "segments with zero total")
}

// GPU load and temperatures (Sensors.swift): made-up residencies and sensor names.
do {
    check(near(SensorMath.gpuBusy([("OFF", 50), ("IDLE", 10), ("P1", 30), ("P2", 10)]) ?? -1, 40), "GPU busy = non-idle share")
    check(SensorMath.gpuBusy([("IDLE", 0)]) == nil && SensorMath.gpuBusy([]) == nil, "no time → no GPU value")
    let t = SensorMath.temps([("PMU tdie1", 41.0), ("PMU tdie8", 47.5), ("PMU TP1g", 44.0), ("PMU TP2s", 60.0),
                              ("NAND CH0 temp", 31.0), ("gas gauge battery", 28.0), ("PMU tdie2", -40.0)])
    check(t.chip == 47.5 && t.gpu == 44.0 && t.ssd == 31.0, "hottest die, GPU, NAND; noise ignored")
    check(SensorMath.temps([]).chip == nil, "no sensors → nil")
    check(near(SensorMath.average([50, 54, 0, -3]) ?? -1, 52) && SensorMath.average([0]) == nil, "average temperature skips parts that are off")
    let list = [1, 3, 3, 7]
    check(SensorMath.firstIndex(4) { list[$0] >= 3 } == 1 && SensorMath.firstIndex(4) { list[$0] >= 9 } == 4 && SensorMath.firstIndex(0) { _ in true } == 0, "first key of a group")
    let clk: [(name: String, residency: Int64)] = [("DOWN", 100), ("IDLE", 50), ("V0P1", 30), ("V1P0", 10)]
    check(near(SensorMath.clock(clk, table: [600, 1000], exact: true) ?? -1, 700), "clock = average over busy time")
    check(SensorMath.clock(clk, table: [600], exact: true) == nil && SensorMath.clock(clk, table: [], exact: false) == nil, "a clock table that does not fit → nil")
    check(SensorMath.clock([("OFF", 5), ("P1", 0)], table: [400], exact: false) == nil, "never busy → no clock")
    check(near(SensorMath.clock([("OFF", 5), ("P1", 4), ("P2", 0)], table: [400], exact: false) ?? -1, 400), "unused GPU states past the table are fine")
    func pairs(_ v: [UInt32]) -> Data { v.reduce(into: Data()) { d, x in for y in [x, 7] { withUnsafeBytes(of: y) { d.append(contentsOf: $0) } } } }
    check(SensorMath.clockTable(pairs([0, 600_000_000, 2_064_000_000])) == [600, 2064] && SensorMath.clockTable(pairs([1_020_000, 4_512_000])) == [1020, 4512], "clock tables in Hz (M1–M3) and kHz (M4)")
    check(near(SensorMath.watts(3000, unit: "mJ", seconds: 2) ?? -1, 1.5) && near(SensorMath.watts(4_000_000_000, unit: "nJ ", seconds: 2) ?? -1, 2) && SensorMath.watts(1, unit: "x", seconds: 1) == nil, "energy → watts")
}

// Nobody looks: a reading keeps the CPU's temperature and leaves out the sensors that only the panel shows.
do {
    let s = SensorSampler()
    let all = s.read(now: 100), rest = s.read(now: 102, watched: false), later = s.read(now: 111, watched: false)
    if let c = all.chipC, all.gpuC != nil {
        check(rest.chipC == c, "kept for a while")
        check(later.chipC.map { abs($0 - c) < 25 } == true, "the CPU is still read: \(later.chipC ?? -1) after \(c)")
        check(later.ssdC == nil && later.watts != nil, "the others rest")
        check(s.read(now: 111.5).gpuC != nil, "someone looks: everything at once")
    }
}

// Network / disk helpers (Rates.swift)
do {
    check(near(Rate.perSecond(from: 1000, to: 5000, seconds: 2), 2000), "rate 4000 B over 2 s")
    check(Rate.perSecond(from: 5000, to: 1000, seconds: 2) == 0, "counter reset → 0, not negative")
    check(Rate.perSecond(from: 0, to: 100, seconds: 0) == 0, "no elapsed time → 0")
    check(Signal.of(rssi: -46) == .excellent && Signal.of(rssi: -60) == .excellent, "≥ -60 excellent")
    check(Signal.of(rssi: -61) == .good && Signal.of(rssi: -67) == .good, "-61…-67 good")
    check(Signal.of(rssi: -70) == .fair, "-70 fair")
    check(Signal.of(rssi: -80) == .weak, "-80 weak")
    check(Signal.of(rssi: -90) == .poor && Signal.poor.bars == 0 && Signal.excellent.bars == 4, "-90 poor, bars")
    check(Fmt.bytes(512) == "512 B", "bytes B: \(Fmt.bytes(512))")
    check(Fmt.bytes(12_340) == "12.3 KB", "bytes KB: \(Fmt.bytes(12_340))")
    check(Fmt.bytes(494_000_000_000) == "494 GB", "bytes GB ≥ 100 no decimal: \(Fmt.bytes(494_000_000_000))")
    check(Fmt.bytes(3_521_063_854_080) == "3.5 TB", "bytes TB")
    check(Fmt.rate(1_200_000) == "1.2 MB/s", "rate format")
    check(isCGNAT("100.101.5.7") && !isCGNAT("100.128.0.1") && !isCGNAT("192.168.1.5") && !isCGNAT("100.64"), "CGNAT range")
    check(machineKind(name: "MacBook Pro (16-inch, 2021)", model: "MacBookPro18,1") == "laptop", "kind: MacBook Pro")
    check(machineKind(name: "Mac mini (2023)", model: "Mac14,3") == "mini", "kind: Mac mini")
    check(machineKind(name: "", model: "Macmini9,1") == "mini", "kind: Macmini model id")
    check(machineKind(name: "Mac Studio (2023)", model: "Mac14,13") == "studio", "kind: Mac Studio")
    check(machineKind(name: "iMac (24-inch, M1, 2021)", model: "iMac21,1") == "imac", "kind: iMac")
    check(machineKind(name: "", model: "iMacPro1,1") == "imac", "kind: iMac Pro is an iMac")
    check(machineKind(name: "Mac Pro (2023)", model: "Mac14,8") == "pro", "kind: Mac Pro")
    check(machineKind(name: "", model: "Mac14,3") == "", "kind: unknown new-style id")
    check(band(channel: 6) == "2.4 GHz" && band(channel: 124) == "5 GHz" && band(channel: 37, is6GHz: true) == "6 GHz", "band")
}

// Drawing less while the Mac is in trouble (Stats/EaseOff.swift): the same limits as the colours, and never back and forth.
do {
    typealias R = EaseOff.Reading
    LiveLimits.now = .standard
    let well = R(cpu: 20, queue: 0.4, celsius: 60, thermal: 0, memory: 60, pressure: 1)
    func with(_ change: (inout R) -> Void) -> R { var r = well; change(&r); return r }
    /// Feeds one reading a second (or every `step`) for so many seconds and goes on from there.
    func run(_ e: inout EaseOff, _ r: R, _ seconds: Double, from t: inout Double, step: Double = 1) { let end = t + seconds; while t < end { t += step; e.read(r, now: t) } }
    func wants(_ change: (inout R) -> Void) -> Ease { EaseOff.wants(with(change)).ease }
    check(EaseOff.wants(well).ease == .full && EaseOff.wants(well).cause == nil && EaseOff.wants(R()).ease == .full, "well, or nothing read: everything is drawn")
    check(wants { $0.thermal = 2 } == .less && wants { $0.thermal = 3 } == .least && wants { $0.thermal = 1 } == .full, "heat from macOS")
    check(wants { $0.celsius = 96 } == .less && wants { $0.celsius = 106 } == .least, "heat of the chip")
    check(wants { $0.queue = 2 } == .full && wants { $0.queue = 9 } == .full, "a long queue alone: a day of work, not trouble")
    check(wants { $0.memory = 88 } == .less && wants { $0.memory = 96 } == .least && wants { $0.pressure = 2 } == .less && wants { $0.pressure = 4 } == .least, "memory and its pressure")
    check(wants { $0.cpu = 100 } == .full && EaseOff.wants(with { $0.cpu = 100 }, strained: true).ease == .less, "a busy processor counts once it has lasted, and alone it is less, never least")
    check(EaseOff.wants(with { $0.cpu = 100; $0.queue = 2 }, strained: true).ease == .less && EaseOff.wants(with { $0.cpu = 100; $0.queue = 3.5 }, strained: true).ease == .least, "busy for long with a red queue: least")
    check(wants { $0.lowPower = true } == .less && EaseOff.wants(with { $0.lowPower = true }).cause == .power, "Low Power Mode")
    check(EaseOff.wants(with { $0.cpu = 100; $0.memory = 96 }).cause == .memory, "the worst one is the reason")
    LiveLimits.now.cpu.on = false
    do { var e = EaseOff(), t = 0.0; run(&e, with { $0.cpu = 100 }, 300, from: &t); check(e.level == .full, "a limit the person turned off does not count here either") }
    LiveLimits.now = .standard

    var e = EaseOff(), t = 0.0
    run(&e, well, 10, from: &t); run(&e, with { $0.cpu = 100 }, 15, from: &t)
    check(e.level == .full, "a short peak changes nothing")
    run(&e, well, 10, from: &t); run(&e, with { $0.cpu = 100 }, 80, from: &t)
    check(e.level == .full, "neither does a minute of it, such as a build")
    run(&e, with { $0.cpu = 100 }, 20, from: &t)
    check(e.level == .less && e.cause == .cpu && e.says(.auto) && !e.calming, "a minute and a half without a break: less, and it says so")
    run(&e, well, 100, from: &t)
    check(e.level == .less && e.calming && e.says(.auto), "calm, but not for long enough")
    run(&e, with { $0.cpu = 100 }, 30, from: &t); run(&e, well, 170, from: &t)
    check(e.level == .less, "new load starts the calm minutes again")
    run(&e, well, 30, from: &t)
    check(e.level == .full && e.cause == nil && !e.says(.auto) && !e.calming, "three calm minutes: everything is back")

    var changes = 0, before = e.level
    for i in 0..<600 { t += 1; e.read(with { $0.cpu = i / 12 % 2 == 0 ? 100 : 30 }, now: t); if e.level != before { changes += 1; before = e.level } }
    check(changes <= 1, "load that comes and goes does not flicker: \(changes) changes in ten minutes")
    // Busy but well: agents, builds and local AI all day, with a queue that stays amber or red.
    e = EaseOff(); changes = 0
    for i in 0..<7200 {
        t += 1
        let build = i % 300 < 70, r = with { $0.cpu = build ? 98 : 35 + Double(i % 7) * 8; $0.queue = i < 3600 ? 2 : 3.4; $0.celsius = build ? 92 : 75; $0.thermal = 1; $0.memory = 78 }
        e.read(r, now: t); if e.level != .full { changes += 1 }
    }
    check(changes == 0, "two hours of hard ordinary work: everything is drawn, \(changes) s lowered")
    run(&e, with { $0.cpu = 60; $0.queue = 2; $0.thermal = 2 }, 1, from: &t)
    check(e.level == .less && e.cause == .heat, "but heat in the middle of it counts at once")
    e = EaseOff(); run(&e, with { $0.cpu = 100; $0.queue = 0.6 }, 95, from: &t)
    check(e.level == .less && e.cause == .cpu, "a busy processor with a short queue counts too")
    e = EaseOff()
    changes = 0; before = .full
    for i in 0..<900 { t += 1; e.read(with { $0.memory = i / 40 % 2 == 0 ? 88 : 60 }, now: t); if e.level != before { changes += 1; before = e.level } }
    check(changes == 1, "40 s of trouble, 40 s without: lowered once and left there")

    e = EaseOff(); e.read(well, now: 1); e.read(with { $0.pressure = 4 }, now: 2)
    check(e.level == .least && e.cause == .memory, "memory about to run out: at once")
    e = EaseOff(); e.read(with { $0.thermal = 3 }, now: 1)
    check(e.level == .least && e.cause == .heat, "serious heat: at once, on the first reading too")
    e = EaseOff(); e.read(with { $0.lowPower = true }, now: 1)
    check(e.level == .less && e.cause == .power, "Low Power Mode: at once")

    e = EaseOff(); t = 0
    run(&e, with { $0.memory = 88 }, 15, from: &t); run(&e, with { $0.memory = 97 }, 8, from: &t)
    check(e.level == .less, "a peak at the end does not count for the whole time")
    run(&e, with { $0.memory = 97 }, 25, from: &t)
    check(e.level == .least, "it goes on: least")
    run(&e, with { $0.memory = 88 }, 200, from: &t)
    check(e.level == .less && !e.calming, "better, not well: one step back")

    e = EaseOff(); e.read(with { $0.memory = 97 }, now: 10); e.read(with { $0.memory = 97 }, now: 4000)
    check(e.level == .full, "two readings with a sleep between them are not an hour of trouble")

    e = EaseOff(); t = 0; e.waive()
    check(!e.waived, "nothing to turn back on")
    run(&e, with { $0.memory = 97 }, 30, from: &t); e.waive()
    check(e.shown(.auto) == .full && !e.says(.auto) && e.shown(.less) == .less, "Turn back on: everything, for this time")
    run(&e, with { $0.memory = 97 }, 300, from: &t)
    check(e.shown(.auto) == .full, "and it stays on while the trouble lasts")
    run(&e, well, 200, from: &t); run(&e, with { $0.memory = 97 }, 30, from: &t)
    check(e.shown(.auto) == .least && e.says(.auto), "the next trouble lowers it again")
    check(e.shown(.full) == .full && !e.says(.full) && e.shown(.less) == .least && !e.says(.less), "always full, always less: no line")
    check(EaseOff().shown(.less) == .less && EaseOff().shown(.auto) == .full, "a well Mac")

    let d = UserDefaults(suiteName: "ease-tests-\(getpid())")!
    check(EaseChoice.load(d) == .auto, "standard: by itself")
    EaseChoice.less.save(d); check(EaseChoice.load(d) == .less, "the choice is kept")
    d.set("?", forKey: EaseChoice.key); check(EaseChoice.load(d) == .auto, "an unknown choice: the standard one")
    d.removePersistentDomain(forName: "ease-tests-\(getpid())")
}

print(failures == 0 ? "OK — \(checks) checks passed" : "\(failures)/\(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
