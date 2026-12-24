import Darwin
import Foundation

/// Takes one reading. Read-only, no sudo; each outside tool has a time limit so a reading stays under 5 s.
/// Processes of other users (root) cannot be read without sudo: they are counted in `skippedProcs`.
enum HealthCollect {
    /// launchd starts agents with a bare PATH, so tools from Homebrew and Docker are looked up by full path.
    static func tool(_ name: String) -> String? {
        ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/usr/sbin", "/bin"]
            .map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs a tool and returns its output, also when it exits non-zero. Nil when it did not finish within `timeout`.
    static func run(_ path: String, _ args: [String], timeout: Double = 3) -> Data? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        do { try p.run() } catch { return nil }
        var data = Data()
        let reader = DispatchQueue(label: "health.read"), done = DispatchSemaphore(value: 0)
        reader.async { data = out.fileHandleForReading.readDataToEndOfFile(); done.signal() }
        if done.wait(timeout: .now() + timeout) == .timedOut { p.terminate(); return nil }
        p.waitUntilExit()
        return data
    }

    /// The same, as text; "" when it failed. For the app's own readings, which may take longer than a health reading.
    static func text(_ path: String, _ args: [String], timeout: Double = 30) -> String {
        run(path, args, timeout: timeout).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func sample(now: Date = Date()) -> HealthSample {
        let pageSize = Double(vm_kernel_page_size)
        var vm = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vmOK = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        } == KERN_SUCCESS
        var swap = xsw_usage(), swapLen = MemoryLayout<xsw_usage>.size
        _ = sysctlbyname("vm.swapusage", &swap, &swapLen, nil, 0)
        var free: Int32 = 0, freeLen = MemoryLayout<Int32>.size
        let freeOK = sysctlbyname("kern.memorystatus_level", &free, &freeLen, nil, 0) == 0
        var ram: UInt64 = 0, ramLen = MemoryLayout<UInt64>.size
        _ = sysctlbyname("hw.memsize", &ram, &ramLen, nil, 0)

        var s = HealthSample(ts: now.timeIntervalSince1970, bootTime: bootTime(),
                             swapUsed: Double(swap.xsu_used), swapTotal: Double(swap.xsu_total),
                             swapouts: vmOK ? Double(vm.swapouts) * pageSize : 0,
                             swapins: vmOK ? Double(vm.swapins) * pageSize : 0,
                             compressions: vmOK ? Double(vm.compressions) : 0,
                             memFreePercent: freeOK ? Int(free) : nil, ramTotal: Double(ram))
        s.memUsedPercent = Sampler.memory()?.usedPercent
        s.diskUsedPercent = SystemSampler.disk()?.usedPercent
        s.battery = battery()
        if let ssd = NVMeSmart.read() { s.ssd = ssd } else { s.ssdError = "unreadable" }
        if s.battery != nil {   // a Mac mini or Studio has no limit to read
            switch ChargeLimitReader.read() {
            case .limit(let v): s.chargeLimit = v
            case .off: break
            case .unknown: s.missing.append("chargeLimit")
            }
        }
        if let docker = tool("docker") { s.dockerMem = dockerMem(docker) }
        return s
    }

    static func bootTime() -> Double {
        var tv = timeval(), len = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &len, nil, 0) == 0 else { return 0 }
        return Double(tv.tv_sec) + Double(tv.tv_usec) / 1e6
    }

    // MARK: Battery: Maximum Capacity and Condition as System Information shows them, the rest from IORegistry

    static func battery() -> HealthSample.Battery? {
        guard let live = BatterySampler.read() else { return nil }
        var b = HealthSample.Battery(percent: live.percent, charging: live.charging, onAC: live.onAC, tempC: live.temperature)
        b.cycles = live.cycles
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(svc, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            b.designCycles = prop("DesignCycleCount9C") as? Int
            if let data = prop("BatteryData") as? [String: Any] {
                b.designMAh = data["DesignCapacity"] as? Int
                b.fullMAh = data["NominalChargeCapacity"] as? Int
            }
            b.voltageMV = prop("Voltage") as? Int
            // IORegistry keeps the signed current as an unsigned 64-bit number.
            if let a = prop("Amperage") as? NSNumber { b.amperageMA = Int(Int64(bitPattern: a.uint64Value)) }
            b.adapterW = (prop("AdapterDetails") as? [String: Any])?["Watts"] as? Int
        }
        if let data = run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"], timeout: 4),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let items = root["SPPowerDataType"] as? [[String: Any]],
           let info = items.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first {
            b.maxCapacity = (info["sppower_battery_health_maximum_capacity"] as? String)
                .flatMap { Int($0.replacingOccurrences(of: "%", with: "")) }
            b.condition = info["sppower_battery_health"] as? String
            if let c = info["sppower_battery_cycle_count"] as? Int { b.cycles = c }
        }
        return b
    }

    static func dockerMem(_ docker: String) -> Double? {
        // Docker Desktop not running → docker exits with an error and no number.
        guard let d = run(docker, ["info", "--format", "{{.MemTotal}}"], timeout: 2),
              let t = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let v = Double(t), v > 0 else { return nil }
        return v
    }

    // MARK: Processes (proc_pid_rusage: footprint and bytes written)

    struct ProcReading { var key: String; var name: String; var app: String; var footprint: Double; var written: Double }

    /// Every readable process now, and how many could not be read.
    static func processes() -> (rows: [ProcReading], skipped: Int) {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return ([], 0) }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var rows: [ProcReading] = [], skipped = 0
        for pid in pids.prefix(Int(max(got, 0))) where pid > 0 {
            var ri = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            } == 0
            guard ok else { skipped += 1; continue }
            var pathBuf = [CChar](repeating: 0, count: 4096)
            let path = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 ? String(cString: pathBuf) : ""
            var nameBuf = [CChar](repeating: 0, count: 256)
            _ = proc_name(pid, &nameBuf, UInt32(nameBuf.count))
            // proc_name stops at 32 characters ("com.apple.Virtualization.Virtua"): the path has the whole name.
            var name = (path as NSString).lastPathComponent
            if name.isEmpty { name = String(cString: nameBuf) }
            if name.isEmpty { name = "pid \(pid)" }
            rows.append(ProcReading(key: "\(pid):\(ri.ri_proc_start_abstime)", name: name, app: appName(path) ?? name,
                                    footprint: Double(ri.ri_phys_footprint), written: Double(ri.ri_diskio_byteswritten)))
        }
        return (rows, skipped)
    }

    /// "/Applications/Termius.app/Contents/Frameworks/Termius Helper (Renderer).app/…" → "Termius".
    static func appName(_ path: String) -> String? {
        if path.contains("/Virtualization.framework/") { return HealthRules.vmKey }   // Docker Desktop, UTM… run their Linux here
        guard let r = path.range(of: ".app/") else { return nil }
        let name = (String(path[..<r.lowerBound]) as NSString).lastPathComponent
        return name.isEmpty ? nil : name
    }

    /// Top 10 by RAM and by bytes written since `previous` (key → cumulative bytes written at the last reading).
    /// Returns the new map to keep for next time. A process not in `previous` started since then: all its bytes count.
    static func fillProcesses(_ s: inout HealthSample, previous: [String: Double], firstRun: Bool) -> [String: Double] {
        let (rows, skipped) = processes()
        s.skippedProcs = skipped
        s.topRAM = rows.sorted { $0.footprint > $1.footprint }.prefix(15).map {
            HealthSample.Proc(key: $0.key, name: $0.name, app: $0.app, footprint: $0.footprint, written: 0)
        }
        if !firstRun {
            s.topWrite = rows.map { r -> HealthSample.Proc in
                let delta = max(0, r.written - (previous[r.key] ?? 0))
                return HealthSample.Proc(key: r.key, name: r.name, app: r.app, footprint: r.footprint, written: delta)
            }.filter { $0.written > 0 }.sorted { $0.written > $1.written }.prefix(10).map { $0 }
        }
        return Dictionary(rows.map { ($0.key, $0.written) }, uniquingKeysWith: max)
    }
}
