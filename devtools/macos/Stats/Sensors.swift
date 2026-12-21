import Foundation
import IOKit

// GPU load, temperatures and power on Apple silicon, read the way macmon and Stats read them: no sudo, no helper.
// GPU load: IOReport "GPU Stats" residency. Temperatures: the PMU sensors behind IOHIDEventSystem.
// Power: SMC key PSTR (whole Mac, watts). All private interfaces, so every reading is optional: a key or a
// function gone in a later macOS shows "–" instead of failing.

struct SensorReading: Equatable {
    var gpu: Double?        // % busy since the previous reading
    var chipC: Double?      // hottest SoC die sensor
    var gpuC: Double?       // hottest GPU sensor
    var ssdC: Double?       // NAND
    var watts: Double?      // whole Mac
}

enum SensorMath {
    /// GPU busy share from the GPUPH state residencies over one interval: everything but the idle states.
    static func gpuBusy(_ states: [(name: String, residency: Int64)]) -> Double? {
        let total = states.reduce(Int64(0)) { $0 + max($1.residency, 0) }
        guard total > 0 else { return nil }
        let idle = states.filter { ["IDLE", "OFF", "DOWN"].contains($0.name) }.reduce(Int64(0)) { $0 + max($1.residency, 0) }
        return Double(total - idle) / Double(total) * 100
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
/// while something shows the numbers: the first read has no GPU value (it needs two samples).
/// GPU and power cost under 1 ms; temperatures about 25 ms, so they are read at most every `tempEvery` seconds.
/// Not thread-safe: call from one queue (the app uses a background one).
final class SensorSampler {
    private let gpu = GPUReport()
    private let hid = HIDTemps()
    private let smc = SMC()
    private var temps: (chip: Double?, gpu: Double?, ssd: Double?) = (nil, nil, nil)
    private var tempsAt = -Double.infinity
    var tempEvery: Double = 6

    func read(now: Double = ProcessInfo.processInfo.systemUptime) -> SensorReading {
        if now - tempsAt >= tempEvery { temps = SensorMath.temps(hid?.read() ?? []); tempsAt = now }
        return SensorReading(gpu: gpu?.busy(), chipC: temps.chip, gpuC: temps.gpu, ssdC: temps.ssd,
                             watts: smc?.float("PSTR").flatMap { $0 > 0 && $0 < 1000 ? $0 : nil })
    }
}

// MARK: IOReport (libIOReport.dylib, looked up at run time)

private final class GPUReport {
    private typealias CopyGroup = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias CreateSub = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias Samples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Name = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias Count = @convention(c) (CFDictionary) -> Int32
    private typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias Residency = @convention(c) (CFDictionary, Int32) -> Int64

    private let samples: Samples, delta: Delta, name: Name, count: Count, stateName: StateName, residency: Residency
    private let subscription: OpaquePointer, channels: CFMutableDictionary
    private var last: CFDictionary?

    init?() {
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func sym<T>(_ n: String, _ t: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: t) } }
        guard let copyGroup = sym("IOReportCopyChannelsInGroup", CopyGroup.self),
              let createSub = sym("IOReportCreateSubscription", CreateSub.self),
              let samples = sym("IOReportCreateSamples", Samples.self), let delta = sym("IOReportCreateSamplesDelta", Delta.self),
              let name = sym("IOReportChannelGetChannelName", Name.self), let count = sym("IOReportStateGetCount", Count.self),
              let stateName = sym("IOReportStateGetNameForIndex", StateName.self),
              let residency = sym("IOReportStateGetResidency", Residency.self),
              let group = copyGroup("GPU Stats" as CFString, "GPU Performance States" as CFString, 0, 0, 0)?.takeRetainedValue(),
              let wanted = CFDictionaryCreateMutableCopy(nil, 0, group) else { return nil }
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let sub = createSub(nil, wanted, &subscribed, 0, nil), let channels = subscribed?.takeRetainedValue() else { return nil }
        (self.samples, self.delta, self.name, self.count, self.stateName, self.residency) = (samples, delta, name, count, stateName, residency)
        self.subscription = sub; self.channels = channels
    }

    func busy() -> Double? {
        guard let now = samples(subscription, channels, nil)?.takeRetainedValue() else { return nil }
        defer { last = now }
        guard let last, let d = delta(last, now, nil)?.takeRetainedValue() as NSDictionary?,
              let items = d["IOReportChannels"] as? [NSDictionary] else { return nil }
        for item in items {
            let c = item as CFDictionary
            guard (name(c)?.takeUnretainedValue() as String?) == "GPUPH" else { continue }
            let states = (0..<max(count(c), 0)).map { i in
                (name: stateName(c, i)?.takeUnretainedValue() as String? ?? "", residency: residency(c, i))
            }
            return SensorMath.gpuBusy(states)
        }
        return nil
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
        guard let info = call(Param(key: code, command: 9))?.info,   // 9: key info
              info.type == 0x666C_7420, info.size == 4 else { return nil }   // "flt "
        var read = Param(key: code, command: 5); read.info.size = info.size   // 5: read bytes
        guard let out = call(read) else { return nil }
        return Double(withUnsafeBytes(of: out.bytes) { $0.load(as: Float.self) })
    }
}
