import Darwin
import Foundation

// MARK: CPU

/// Cumulative CPU ticks for all cores (from the kernel; they wrap around at UInt32.max).
struct CPUTicks: Equatable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

struct CPUUsage: Equatable {
    var user: Double    // percent 0…100
    var system: Double
    var total: Double { user + system }

    /// Usage between two samples. nil when no time passed.
    /// Wrapping subtraction handles the counters rolling over.
    static func between(_ a: CPUTicks, _ b: CPUTicks) -> CPUUsage? {
        let user = UInt64(b.user &- a.user) + UInt64(b.nice &- a.nice)
        let system = UInt64(b.system &- a.system)
        let idle = UInt64(b.idle &- a.idle)
        let all = user + system + idle
        guard all > 0 else { return nil }
        return CPUUsage(user: Double(user) / Double(all) * 100,
                        system: Double(system) / Double(all) * 100)
    }
}

// MARK: Memory

/// Same breakdown as Activity Monitor: used = app + wired + compressed.
struct MemoryInfo: Equatable {
    var total: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    var cached: UInt64

    var used: UInt64 { app + wired + compressed }
    var usedPercent: Double { total == 0 ? 0 : min(Double(used) / Double(total) * 100, 100) }

    static func from(pageSize: UInt64, total: UInt64,
                     internalPages: UInt64, purgeablePages: UInt64,
                     wiredPages: UInt64, compressorPages: UInt64,
                     externalPages: UInt64) -> MemoryInfo {
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0
        return MemoryInfo(total: total,
                          app: appPages * pageSize,
                          wired: wiredPages * pageSize,
                          compressed: compressorPages * pageSize,
                          cached: (externalPages + purgeablePages) * pageSize)
    }
}

// MARK: Reading from the kernel (read-only Mach host statistics, allowed in the sandbox)

enum Sampler {
    /// macOS's own verdict on memory: 1 normal, 2 warning, 4 critical.
    static func pressure() -> Int? {
        var level: Int32 = 0, len = MemoryLayout<Int32>.size
        return sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &len, nil, 0) == 0 && level > 0 ? Int(level) : nil
    }

    /// macOS's own verdict on heat: 0 nominal, 1 fair, 2 serious (the chip is slowed down), 3 critical.
    static func thermal() -> Int { ProcessInfo.processInfo.thermalState.rawValue }

    /// Work running or waiting for each core, over the last 15 minutes.
    static func queue() -> Double? {
        var load = [Double](repeating: 0, count: 3)
        return getloadavg(&load, 3) == 3 ? load[2] / Double(max(1, ProcessInfo.processInfo.activeProcessorCount)) : nil
    }

    private static let host = mach_host_self() // fetched once: each call creates a port right

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks // (USER, SYSTEM, IDLE, NICE)
        return CPUTicks(user: t.0, system: t.1, idle: t.2, nice: t.3)
    }

    static func memory() -> MemoryInfo? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }

        return MemoryInfo.from(pageSize: UInt64(pageSize),
                               total: ProcessInfo.processInfo.physicalMemory,
                               internalPages: UInt64(stats.internal_page_count),
                               purgeablePages: UInt64(stats.purgeable_count),
                               wiredPages: UInt64(stats.wire_count),
                               compressorPages: UInt64(stats.compressor_page_count),
                               externalPages: UInt64(stats.external_page_count))
    }
}

// MARK: Formatting

enum Fmt {
    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    /// GB with one decimal, using 1024³ like Activity Monitor.
    static func gb(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
}
