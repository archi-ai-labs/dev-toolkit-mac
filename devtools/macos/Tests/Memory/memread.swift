// memread <pid> [cpu]: memory of one app and of every helper macOS counts as working for it (the WebKit processes),
// the way Tools/AppMemory.swift reads it and Activity Monitor shows it: physical footprint, in MB.
// With "cpu" it prints the CPU seconds used so far by those processes instead. Used by measure-memory.sh.
import Darwin
import Foundation

guard CommandLine.arguments.count > 1, let target = pid_t(CommandLine.arguments[1]) else {
    FileHandle.standardError.write("usage: memread <pid> [cpu]\n".data(using: .utf8)!)
    exit(2)
}
let cpuMode = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "cpu"

typealias Responsible = @convention(c) (pid_t) -> pid_t
guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else {
    FileHandle.standardError.write("memread: responsibility lookup is missing on this macOS\n".data(using: .utf8)!)
    exit(1)
}
let responsible = unsafeBitCast(sym, to: Responsible.self)

func usage(_ pid: pid_t) -> rusage_info_v2? {
    var r = rusage_info_v2()
    let ok = withUnsafeMutablePointer(to: &r) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
    }
    return ok == 0 ? r : nil
}
func name(_ pid: pid_t) -> String {
    var buf = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? (String(cString: buf) as NSString).lastPathComponent : "?"
}

// Mach time units to seconds.
var tb = mach_timebase_info_data_t()
mach_timebase_info(&tb)
func seconds(_ t: UInt64) -> Double { Double(t) * Double(tb.numer) / Double(tb.denom) / 1e9 }

var pids = [pid_t](repeating: 0, count: 8192)
let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
var total = 0.0
for p in pids.prefix(Int(max(n, 0))) where p > 0 && (p == target || responsible(p) == target) {
    guard let u = usage(p) else { continue }
    let v = cpuMode ? seconds(u.ri_user_time + u.ri_system_time) : Double(u.ri_phys_footprint) / 1_048_576
    total += v
    print(String(format: "%7d %9.2f %@", p, v, name(p)))
}
print(String(format: "TOTAL %9.2f", total))
