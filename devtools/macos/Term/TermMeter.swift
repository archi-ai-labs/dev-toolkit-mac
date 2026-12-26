import Darwin
import Foundation
import Synchronization

/// Processor time the terminal itself has used, for every tab: reading and understanding output, and drawing it.
enum TermWork {
    private static let nanos = Atomic<UInt64>(0)
    static var total: UInt64 { nanos.load(ordering: .relaxed) }
    @inline(__always) static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
    /// Since `start`, on the same thread.
    static func add(since start: UInt64) { nanos.wrappingAdd(now() &- start, ordering: .relaxed) }
}

/// What the tabs cost: the terminal's own work and the programs running in them, by the terminal device they sit on.
struct TermMeter {
    /// Of one core, as Activity Monitor counts: 100 is one core kept busy.
    private(set) var cpu = 0.0
    /// Memory of those programs.
    private(set) var programs: UInt64 = 0
    private var last: [pid_t: UInt64] = [:], own: UInt64 = 0, at: UInt64 = 0

    private static let tick: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(max(1, t.denom)) }()

    mutating func sample(_ devices: [dev_t], own work: UInt64 = TermWork.total, now: UInt64 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) {
        var seen: [pid_t: UInt64] = [:], memory: UInt64 = 0, spent = 0.0
        for d in devices where d != 0 {
            var pids = [pid_t](repeating: 0, count: 512)
            let n = Int(proc_listpids(UInt32(PROC_TTY_ONLY), UInt32(bitPattern: d), &pids, Int32(pids.count * MemoryLayout<pid_t>.stride))) / MemoryLayout<pid_t>.stride
            for p in pids.prefix(max(0, n)) where p > 0 {
                var r = rusage_info_v2()   // a program of another user (sudo) does not answer, and is not counted
                guard withUnsafeMutablePointer(to: &r, { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V2, $0) } }) == 0 else { continue }
                let used = UInt64(Double(r.ri_user_time &+ r.ri_system_time) * Self.tick)
                seen[p] = used; memory += r.ri_phys_footprint
                let before = last[p] ?? 0
                if used > before { spent += Double(used - before) }
            }
        }
        if work > own { spent += Double(work - own) }
        cpu = at == 0 || now <= at ? 0 : spent / Double(now - at) * 100
        programs = memory; last = seen; own = work; at = now
    }
}
