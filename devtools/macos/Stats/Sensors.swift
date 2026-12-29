import Foundation
import IOKit

// GPU load, temperatures and power on Apple silicon, read the way macmon and Stats read them: no sudo, no helper.
// Load and clock: IOReport state residencies ("GPU Stats", "CPU Stats") with the clock tables the power manager lists in
// the I/O registry. Power per part: IOReport "Energy Model". Temperatures: SMC keys Tp…, Te… (CPU) and Tg… (GPU), as macmon
// does; the PMU sensors behind IOHIDEventSystem for the SSD, and for the chip where those keys are missing.
// Whole Mac power and fans: SMC keys PSTR, F0Ac, F1Ac. All private interfaces, so every reading is optional: a key or a
// function gone in a later macOS shows "–" instead of failing.

struct SensorReading: Equatable {
    var gpu: Double?        // % busy since the previous reading
    var chipC: Double?      // CPU cores, average of their sensors (hottest die sensor where the SMC has none)
    var gpuC: Double?       // GPU, the same way
    var ssdC: Double?       // NAND
    var watts: Double?      // whole Mac
    var gpuMHz: Double?     // average clock while busy
    var eMHz: Double?       // efficiency cores
    var pMHz: Double?       // performance cores
    var cpuW: Double?       // power of each part of the chip
    var gpuW: Double?
    var aneW: Double?       // Neural Engine
    var ramW: Double?
    var eCores: [Double] = []   // % busy of each efficiency core, then of each performance core
    var pCores: [Double] = []
    var fans: [Double] = [] // rpm; 0 = standing still, empty = this Mac has none
}

enum SensorMath {
    /// Busy share of a GPU or a core from its state residencies over one interval: everything but the idle states.
    static func gpuBusy(_ states: [(name: String, residency: Int64)]) -> Double? {
        let total = states.reduce(Int64(0)) { $0 + max($1.residency, 0) }
        guard total > 0 else { return nil }
        let idle = states.filter { idleStates.contains($0.name) }.reduce(Int64(0)) { $0 + max($1.residency, 0) }
        return Double(total - idle) / Double(total) * 100
    }

    static let idleStates: Set = ["IDLE", "OFF", "DOWN"]

    /// Average clock over the time a unit was busy: the n-th busy state runs at the n-th clock of the table.
    /// A table that does not fit (a chip newer than this code) gives no value rather than a wrong one.
    static func clock(_ states: [(name: String, residency: Int64)], table: [Double], exact: Bool) -> Double? {
        let busy = states.filter { !idleStates.contains($0.name) }.map { max($0.residency, 0) }
        guard !table.isEmpty, exact ? busy.count == table.count : busy.count >= table.count else { return nil }
        guard !busy.dropFirst(table.count).contains(where: { $0 > 0 }) else { return nil }
        let total = busy.reduce(0, +); guard total > 0 else { return nil }
        return zip(busy, table).reduce(0) { $0 + Double($1.0) * $1.1 } / Double(total)
    }

    /// A "voltage-states" property: pairs of UInt32, clock first; Hz up to M3, kHz from M4. In MHz, unused rows dropped.
    static func clockTable(_ data: Data) -> [Double] {
        let raw = stride(from: 0, to: data.count - 7, by: 8).map { i in
            data.subdata(in: i..<i + 4).withUnsafeBytes { Double($0.loadUnaligned(as: UInt32.self)) } }.filter { $0 > 0 }
        let unit = (raw.max() ?? 0) >= 1e8 ? 1e6 : 1e3
        return raw.map { $0 / unit }
    }

    /// Sensors of parts that are switched off read 0 or below: they do not count.
    static func average(_ celsius: [Double]) -> Double? {
        let ok = celsius.filter { (1...130).contains($0) }
        return ok.isEmpty ? nil : ok.reduce(0, +) / Double(ok.count)
    }

    /// First index in 0..<count where `test` holds, for a list in order; `count` when none does.
    static func firstIndex(_ count: Int, where test: (Int) -> Bool) -> Int {
        var lo = 0, hi = count
        while lo < hi { let mid = (lo + hi) / 2; if test(mid) { hi = mid } else { lo = mid + 1 } }
        return lo
    }

    static func watts(_ energy: Int64, unit: String, seconds: Double) -> Double? {
        guard seconds > 0, energy >= 0, let scale = ["mJ": 1e-3, "uJ": 1e-6, "nJ": 1e-9][unit.trimmingCharacters(in: .whitespaces)] else { return nil }
        return Double(energy) * scale / seconds
    }

    /// What a channel of the chip's report is read for; nil: not used, so it is not asked for either. "Energy Model" alone has far
    /// more channels (each core, each controller) than the four sums that are shown.
    enum Part { case gpu, eCore, pCore, cpuEnergy, gpuEnergy, aneEnergy, ramEnergy }
    static func part(group: String, channel: String) -> Part? {
        switch group {
        case "GPU Stats": channel == "GPUPH" ? .gpu : nil
        case "CPU Stats": channel.contains("ECPU") ? .eCore : channel.contains("PCPU") ? .pCore : nil
        case "Energy Model": channel.hasSuffix("CPU Energy") ? .cpuEnergy : channel.hasSuffix("GPU Energy") ? .gpuEnergy
            : channel.hasPrefix("ANE") ? .aneEnergy : channel.hasPrefix("DRAM") ? .ramEnergy : nil
        default: nil
        }
    }

    static func isWanted(_ name: String) -> Bool {
        name.hasPrefix("PMU tdie") || (name.hasPrefix("PMU TP") && name.hasSuffix("g")) || name.hasPrefix("NAND")
    }

    /// Picks the hottest sensor of each kind from (product name, °C). Names on M1 Pro: "PMU tdie3" (die),
    /// "PMU TP2g" (GPU), "NAND CH0 temp". Readings outside 1…130 °C are sensor noise.
    static func temps(_ rows: [(name: String, celsius: Double)]) -> (chip: Double?, gpu: Double?, ssd: Double?) {
        let ok = rows.filter { (1...130).contains($0.celsius) }
        func hottest(_ match: (String) -> Bool) -> Double? { ok.filter { match($0.name) }.map(\.celsius).max() }
        return (hottest { $0.hasPrefix("PMU tdie") },  // same names as isWanted
                hottest { $0.hasPrefix("PMU TP") && $0.hasSuffix("g") },
                hottest { $0.hasPrefix("NAND") })
    }
}

/// Keeps the IOReport subscription, the HID client and the SMC connection between readings. Create once, read
/// at a steady pace: the first read has no load, clock or power per part (they need two samples).
/// Those cost a few ms; temperatures about 25 ms, so they are read at most every `tempEvery` seconds.
/// Not thread-safe: call from one queue (the app uses a background one).
final class SensorSampler {
    private let chip = ChipReport()
    private let hid = HIDTemps()
    private let smc = SMC()
    private var temps: (chip: Double?, gpu: Double?, ssd: Double?) = (nil, nil, nil)
    private var tempsAt = -Double.infinity
    var tempEvery: Double = 6
    /// While nobody looks: only what colours the menu bar, the chip's own temperature.
    var restEvery: Double = 10
    private var allAt = -Double.infinity
    /// The fans this Mac has, found once: a Mac without fans has no such key.
    private lazy var fanKeys = ["F0Ac", "F1Ac"].filter { smc?.float($0) != nil }

    /// `watched: false`: nobody looks at the numbers. The GPU and SSD sensors then rest and the CPU's are read less often:
    /// temperatures are most of what a reading costs.
    func read(now: Double = ProcessInfo.processInfo.systemUptime, watched: Bool = true) -> SensorReading {
        var r = chip?.read(now: now) ?? SensorReading()   // first: the temperature keys take half a second to find once
        if !watched, smc?.hasCPU == true {
            if now - tempsAt >= restEvery {
                temps = (SensorMath.average(smc?.temperatures(cpuOnly: true).map(\.celsius) ?? []), nil, nil); tempsAt = now
            }
        } else if now - allAt >= tempEvery || now - tempsAt >= tempEvery {
            temps = SensorMath.temps(hid?.read() ?? []); tempsAt = now; allAt = now
            let t = smc?.temperatures() ?? []
            temps.chip = SensorMath.average(t.filter { $0.key.hasPrefix("Tp") || $0.key.hasPrefix("Te") }.map(\.celsius)) ?? temps.chip
            temps.gpu = SensorMath.average(t.filter { $0.key.hasPrefix("Tg") }.map(\.celsius)) ?? temps.gpu
        }
        (r.chipC, r.gpuC, r.ssdC) = (temps.chip, temps.gpu, temps.ssd)
        r.watts = smc?.float("PSTR").flatMap { $0 > 0 && $0 < 1000 ? $0 : nil }
        r.fans = fanKeys.compactMap { smc?.float($0) }.filter { (0...20000).contains($0) }
        return r
    }
}

// MARK: IOReport (libIOReport.dylib, looked up at run time)

private final class ChipReport {
    private typealias CopyGroup = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias CreateSub = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias Samples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Name = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias Count = @convention(c) (CFDictionary) -> Int32
    private typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias Residency = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias Merge = @convention(c) (CFMutableDictionary, CFDictionary, CFTypeRef?) -> Void
    private typealias Whole = @convention(c) (CFDictionary, Int32) -> Int64

    private let samples: Samples, delta: Delta, name: Name, count: Count, stateName: StateName, residency: Residency
    private let group: Name, unit: Name, whole: Whole
    private let subscription: OpaquePointer, channels: CFMutableDictionary
    private var last: (sample: CFDictionary, at: Double)?
    private let clocks = ChipReport.clockTables()

    init?() {
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func sym<T>(_ n: String, _ t: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: t) } }
        guard let copyGroup = sym("IOReportCopyChannelsInGroup", CopyGroup.self),
              let createSub = sym("IOReportCreateSubscription", CreateSub.self),
              let samples = sym("IOReportCreateSamples", Samples.self), let delta = sym("IOReportCreateSamplesDelta", Delta.self),
              let name = sym("IOReportChannelGetChannelName", Name.self), let count = sym("IOReportStateGetCount", Count.self),
              let stateName = sym("IOReportStateGetNameForIndex", StateName.self),
              let residency = sym("IOReportStateGetResidency", Residency.self),
              let group = sym("IOReportChannelGetGroup", Name.self), let unit = sym("IOReportChannelGetUnitLabel", Name.self),
              let whole = sym("IOReportSimpleGetIntegerValue", Whole.self),
              let gpu = copyGroup("GPU Stats" as CFString, "GPU Performance States" as CFString, 0, 0, 0)?.takeRetainedValue(),
              let wanted = CFDictionaryCreateMutableCopy(nil, 0, gpu) else { return nil }
        if let merge = sym("IOReportMergeChannels", Merge.self) {
            for (g, sub) in [("CPU Stats", "CPU Core Performance States" as CFString?), ("Energy Model", nil)] {
                if let more = copyGroup(g as CFString, sub, 0, 0, 0)?.takeRetainedValue() { merge(wanted, more, nil) }
            }
        }
        // Only what is used: every channel costs time in every reading. Left whole should the report ever look different.
        let list = wanted as NSMutableDictionary
        if let all = list["IOReportChannels"] as? [NSDictionary] {
            let used = all.filter { c in
                SensorMath.part(group: group(c as CFDictionary)?.takeUnretainedValue() as String? ?? "", channel: name(c as CFDictionary)?.takeUnretainedValue() as String? ?? "") != nil
            }
            if !used.isEmpty { list["IOReportChannels"] = used }
        }
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let sub = createSub(nil, wanted, &subscribed, 0, nil), let channels = subscribed?.takeRetainedValue() else { return nil }
        (self.samples, self.delta, self.name, self.count, self.stateName, self.residency) = (samples, delta, name, count, stateName, residency)
        (self.group, self.unit, self.whole) = (group, unit, whole)
        self.subscription = sub; self.channels = channels
    }

    /// Clock tables (MHz) of the efficiency cores, the performance cores and the GPU.
    private static func clockTables() -> (e: [Double], p: [Double], gpu: [Double]) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleARMIODevice"), &it) == KERN_SUCCESS else { return ([], [], []) }
        defer { IOObjectRelease(it) }
        while case let entry = IOIteratorNext(it), entry != 0 {
            defer { IOObjectRelease(entry) }
            var raw = [CChar](repeating: 0, count: 128)
            guard IORegistryEntryGetName(entry, &raw) == KERN_SUCCESS, String(cString: raw) == "pmgr" else { continue }
            func table(_ key: String) -> [Double] {
                (IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue() as? Data).map(SensorMath.clockTable) ?? []
            }
            return (table("voltage-states1-sram"), table("voltage-states5-sram"), table("voltage-states9"))
        }
        return ([], [], [])
    }

    private func text(_ f: Name, _ c: CFDictionary) -> String { f(c)?.takeUnretainedValue() as String? ?? "" }
    /// The names of a channel's states never change, and reading them is most of what the states cost: asked once.
    private var stateNames: [String: [String]] = [:]
    private func states(_ c: CFDictionary, of channel: String) -> [(name: String, residency: Int64)] {
        let n = max(count(c), 0)
        if stateNames[channel]?.count != Int(n) { stateNames[channel] = (0..<n).map { stateName(c, $0)?.takeUnretainedValue() as String? ?? "" } }
        return zip(stateNames[channel] ?? [], 0..<n).map { ($0, residency(c, $1)) }
    }
    /// The cores of one kind added up, state by state.
    private func add(_ a: inout [(name: String, residency: Int64)], _ b: [(name: String, residency: Int64)]) {
        if a.isEmpty { a = b } else if a.count == b.count { for i in a.indices { a[i].residency += b[i].residency } }
    }

    func read(now: Double) -> SensorReading {
        var r = SensorReading()
        guard let sample = samples(subscription, channels, nil)?.takeRetainedValue() else { return r }
        defer { last = (sample, now) }
        guard let last, let d = delta(last.sample, sample, nil)?.takeRetainedValue() as NSDictionary?,
              let items = d["IOReportChannels"] as? [NSDictionary] else { return r }
        let seconds = now - last.at
        var e: [(name: String, residency: Int64)] = [], p = e, eBusy: [String: Double] = [:], pBusy = eBusy
        func energy(_ part: WritableKeyPath<SensorReading, Double?>, _ c: CFDictionary) {
            if let w = SensorMath.watts(whole(c, 0), unit: text(unit, c), seconds: seconds) { r[keyPath: part] = (r[keyPath: part] ?? 0) + w }
        }
        for item in items {
            let c = item as CFDictionary, channel = text(name, c)
            switch SensorMath.part(group: text(group, c), channel: channel) {
            case .gpu: let s = states(c, of: channel); r.gpu = SensorMath.gpuBusy(s); r.gpuMHz = SensorMath.clock(s, table: clocks.gpu, exact: false)
            case .eCore: let s = states(c, of: channel); add(&e, s); eBusy[channel] = SensorMath.gpuBusy(s)
            case .pCore: let s = states(c, of: channel); add(&p, s); pBusy[channel] = SensorMath.gpuBusy(s)
            case .cpuEnergy: energy(\.cpuW, c)   // an Ultra has one channel per die: they add up
            case .gpuEnergy: energy(\.gpuW, c)
            case .aneEnergy: energy(\.aneW, c)
            case .ramEnergy: energy(\.ramW, c)
            case nil: continue
            }
        }
        r.eCores = eBusy.sorted { $0.key < $1.key }.map(\.value); r.pCores = pBusy.sorted { $0.key < $1.key }.map(\.value)
        r.eMHz = SensorMath.clock(e, table: clocks.e, exact: true)
        r.pMHz = SensorMath.clock(p, table: clocks.p, exact: true)
        return r
    }
}

// MARK: Temperatures (IOHIDEventSystemClient, private IOKit functions)

private final class HIDTemps {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatching = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private static let temperatureEvent: Int64 = 15   // kIOHIDEventTypeTemperature

    private let client: AnyObject, services: Services, property: Property, event: Event, value: Value

    init?() {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        func sym<T>(_ n: String, _ t: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: t) } }
        guard let create = sym("IOHIDEventSystemClientCreate", Create.self),
              let setMatching = sym("IOHIDEventSystemClientSetMatching", SetMatching.self),
              let services = sym("IOHIDEventSystemClientCopyServices", Services.self),
              let property = sym("IOHIDServiceClientCopyProperty", Property.self),
              let event = sym("IOHIDServiceClientCopyEvent", Event.self), let value = sym("IOHIDEventGetFloatValue", Value.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        _ = setMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)   // temperature sensors
        (self.client, self.services, self.property, self.event, self.value) = (client, services, property, event, value)
    }

    /// The sensors worth reading, found once: listing every service and its name is most of the cost.
    private lazy var wanted: [(name: String, service: AnyObject)] = {
        guard let list = services(client)?.takeRetainedValue() as? [AnyObject] else { return [] }
        return list.compactMap { s in
            guard let name = property(s, "Product" as CFString)?.takeRetainedValue() as? String,
                  SensorMath.isWanted(name) else { return nil }
            return (name, s)
        }
    }()

    func read() -> [(name: String, celsius: Double)] {
        wanted.compactMap { w in
            event(w.service, Self.temperatureEvent, 0, 0).map { (w.name, value($0.takeRetainedValue(), Int32(Self.temperatureEvent << 16))) }
        }
    }
}

// MARK: SMC (AppleSMC user client, read only)

private final class SMC {
    private struct KeyInfo { var size: UInt32 = 0; var type: UInt32 = 0; var attributes: UInt8 = 0; var pad: (UInt8, UInt8, UInt8) = (0, 0, 0) }
    /// SMCKeyData_t, 80 bytes; the padding is spelled out so the fields sit where the kernel expects them.
    private struct Param {
        var key: UInt32 = 0
        var version: (UInt8, UInt8, UInt8, UInt8, UInt16) = (0, 0, 0, 0, 0)
        var limits: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var info = KeyInfo()
        var result: UInt8 = 0, status: UInt8 = 0, command: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }
    private var connection: io_connect_t = 0
    private var floats: Set<UInt32> = []   // keys known to hold a Float

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0, MemoryLayout<Param>.size == 80 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }
    deinit { IOServiceClose(connection) }

    private func call(_ p: Param) -> Param? {
        var input = p, output = Param(), size = MemoryLayout<Param>.stride
        guard IOConnectCallStructMethod(connection, 2, &input, MemoryLayout<Param>.stride, &output, &size) == KERN_SUCCESS,
              output.result == 0 else { return nil }
        return output
    }

    /// A key of type "flt " (little-endian Float), e.g. PSTR.
    func float(_ key: String) -> Double? {
        let code = key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        if !floats.contains(code) {   // asked once per key: it is half of what a reading costs
            guard let info = call(Param(key: code, command: 9))?.info,   // 9: key info
                  info.type == 0x666C_7420, info.size == 4 else { return nil }   // "flt "
            floats.insert(code)
        }
        var read = Param(key: code, command: 5); read.info.size = 4   // 5: read bytes
        guard let out = call(read) else { return nil }
        return Double(withUnsafeBytes(of: out.bytes) { $0.load(as: Float.self) })
    }

    /// The CPU and GPU temperature keys, found once. The SMC lists its keys in order, so the start of each group is
    /// found by halving: some 50 calls instead of the 2,000 or more of walking the list.
    private lazy var temperatureKeys: [String] = {
        guard let out = read("#KEY", size: 4) else { return [] }
        let total = min(Int(withUnsafeBytes(of: out.bytes) { UInt32(bigEndian: $0.load(as: UInt32.self)) }), 10_000)
        func key(_ i: Int) -> UInt32? { call(Param(command: 8, data32: UInt32(i)))?.key }   // 8: key at index
        return ["Te", "Tg", "Tp"].flatMap { group -> [String] in
            let first = group.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) } << 16
            var i = SensorMath.firstIndex(total) { key($0).map { $0 >= first } ?? false }, found: [String] = []
            while i < total, let code = key(i), code >> 16 == first >> 16 {
                let name = String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
                if float(name) != nil { found.append(name) }
                i += 1
            }
            return found
        }
    }()
    private static func isCPU(_ key: String) -> Bool { key.hasPrefix("Tp") || key.hasPrefix("Te") }
    var hasCPU: Bool { temperatureKeys.contains(where: Self.isCPU) }
    func temperatures(cpuOnly: Bool = false) -> [(key: String, celsius: Double)] {
        temperatureKeys.filter { !cpuOnly || Self.isCPU($0) }.compactMap { k in float(k).map { (k, $0) } }
    }
    private func read(_ key: String, size: UInt32) -> Param? {
        var p = Param(key: key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }, command: 5); p.info.size = size
        return call(p)
    }
}
