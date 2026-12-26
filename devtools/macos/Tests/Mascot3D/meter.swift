// meter PID SECONDS : what one program costs over that time, and the whole Mac beside it, as one line of JSON.
// No administrator rights: footprint from proc_pid_rusage, WindowServer's CPU time from ps, GPU time of every program from
// the graphics driver's entries in the I/O registry (AGXDeviceUserClient), GPU and CPU power from IOReport (Stats/Sensors.swift).
//   meter quiet SECONDS : only the whole Mac.
import Foundation
import IOKit

func run(_ path: String, _ args: [String]) -> String {
    let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = out; p.standardError = FileHandle.nullDevice
    try! p.run(); let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}
/// CPU seconds so far as ps prints them ([[dd-]hh:]mm:ss.cc), to a hundredth. WindowServer belongs to another user, so ps it is.
func cpuTime(_ pid: Int32) -> Double {
    let t = run("/bin/ps", ["-o", "time=", "-p", "\(pid)"]).replacingOccurrences(of: "-", with: ":").split(separator: ":").compactMap { Double($0) }
    return zip(t.reversed(), [1, 60, 3600, 86400]).reduce(0) { $0 + $1.0 * $1.1 }
}
func usage(_ pid: Int32) -> (footprint: Double, cpu: Double)? {
    var r = rusage_info_v2(), tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
    let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) } }
    guard ok == 0 else { return nil }
    return (Double(r.ri_phys_footprint) / 1_048_576, Double(r.ri_user_time + r.ri_system_time) * Double(tb.numer) / Double(tb.denom) / 1e9)
}
/// GPU seconds so far, by program.
func gpuTimes() -> [Int32: Double] {
    var it: io_iterator_t = 0, sum: [Int32: Double] = [:]
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return [:] }
    defer { IOObjectRelease(it) }
    while case let gpu = IOIteratorNext(it), gpu != 0 {
        defer { IOObjectRelease(gpu) }
        var kids: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(gpu, kIOServicePlane, &kids) == KERN_SUCCESS else { continue }
        defer { IOObjectRelease(kids) }
        while case let k = IOIteratorNext(kids), k != 0 {
            defer { IOObjectRelease(k) }
            guard let who = IORegistryEntryCreateCFProperty(k, "IOUserClientCreator" as CFString, nil, 0)?.takeRetainedValue() as? String,
                  let pid = Int32(who.dropFirst(4).prefix { $0 != "," }),
                  let use = IORegistryEntryCreateCFProperty(k, "AppUsage" as CFString, nil, 0)?.takeRetainedValue() as? [[String: Any]] else { continue }
            sum[pid, default: 0] += use.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0) } / 1e9
        }
    }
    return sum
}
func allCPU() -> (busy: Double, all: Double) {
    var i = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / 4)
    _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
    let t = i.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3)
    return (busy, busy + Double(t.2))
}

let a = CommandLine.arguments, seconds = Double(a[2])!, target = Int32(a[1])
let server = Int32(run("/usr/bin/pgrep", ["-x", "WindowServer"]).split(separator: "\n")[0])!
let sensors = SensorSampler()
let w0 = cpuTime(server), g0 = gpuTimes(), u0 = target.flatMap(usage), c0 = allCPU(), t0 = ProcessInfo.processInfo.systemUptime
_ = sensors.read(watched: false)
Thread.sleep(forTimeInterval: seconds)
let s = sensors.read(watched: false), t1 = ProcessInfo.processInfo.systemUptime, u1 = target.flatMap(usage), g1 = gpuTimes(), c1 = allCPU(), w1 = cpuTime(server), dt = t1 - t0
func share(_ p: Int32) -> Double { ((g1[p] ?? 0) - (g0[p] ?? 0)) / dt * 100 }
var r: [String: Double] = ["serverCPU": (w1 - w0) / dt * 100, "serverGPU": share(server), "macCPU": (c1.busy - c0.busy) / max(1, c1.all - c0.all) * 100,
                           "gpuBusy": s.gpu ?? -1, "gpuMHz": s.gpuMHz ?? -1, "gpuW": s.gpuW ?? -1, "cpuW": s.cpuW ?? -1]
if let u0, let u1, let p = target { r["footprint"] = u1.footprint; r["cpu"] = (u1.cpu - u0.cpu) / dt * 100; r["gpu"] = share(p) }
// Everybody else on the GPU, to spot a noisy moment.
r["othersGPU"] = g1.reduce(0) { $0 + ($1.key == server || $1.key == target ? 0 : ($1.value - (g0[$1.key] ?? $1.value)) / dt * 100) }
print(String(decoding: try! JSONSerialization.data(withJSONObject: r, options: .sortedKeys), as: UTF8.self))
