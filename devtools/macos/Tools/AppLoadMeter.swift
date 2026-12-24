import Darwin
import Foundation
import IOKit

/// Reads what each app has used so far. Asked by the System and Health pages every 5 s while one of them is on screen,
/// never otherwise: about 5 ms of processor time for `ps`, 2 ms for the graphics chip.
///
/// `ps` rather than proc_pid_rusage: macOS lets it see every process, the system's own too, and the one that draws the
/// screen is often the busiest. The graphics chip keeps a running time for each connection an app opens to it, in the
/// I/O registry, readable without any permission; on a Mac that has none the page says so.
enum AppLoadMeter {
    static let queue = DispatchQueue(label: "app.load", qos: .utility)
    // On `queue` only.
    nonisolated(unsafe) private static var kept: [AppLoad.Reading] = [], server: (at: Double, root: pid_t?) = (-60, nil), own: Set<pid_t> = []

    /// The busiest apps over the last 10 s, or over the time since the page opened. The first answer takes a second.
    static func answer() -> [String: Any] {
        var now = read()
        if let last = kept.last, now.at - last.at < 15 {} else {
            kept = [now]; Thread.sleep(forTimeInterval: 1); now = read()
        }
        kept.append(now)
        while kept.count > 2, now.at - kept[1].at >= 9.5 { kept.removeFirst() }
        // The NOW server is part of Dev Buddy here too, as in its own tile. launchctl is asked twice a minute at most.
        if now.at - server.at > 30 { server = (now.at, AppMemory.serverRoot()) }
        own = server.root.map(AppMemory.server(root:)) ?? []
        let first = kept[0], top = AppLoad.top(first, now, cores: ProcessInfo.processInfo.activeProcessorCount, name: name)
        func json(_ r: [AppLoad.Row]) -> [[String: Any]] { r.map { ["app": $0.app, "share": $0.share] } }
        return ["seconds": now.at - first.at, "cpu": json(top.cpu), "gpu": top.gpu.map { json($0) as Any } ?? NSNull()]
    }

    private static func read() -> AppLoad.Reading {
        let procs = AppLoad.parse(HealthCollect.text("/bin/ps", ["-axo", "pid=,time=,comm="], timeout: 3))
        return AppLoad.Reading(at: ProcessInfo.processInfo.systemUptime, procs: procs, gpu: clients())
    }

    private static func clients() -> [UInt64: AppLoad.Client]? {
        var chips: io_iterator_t = 0, out: [UInt64: AppLoad.Client] = [:], told = false
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &chips) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(chips) }
        while case let chip = IOIteratorNext(chips), chip != 0 {
            defer { IOObjectRelease(chip) }
            var kids: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(chip, kIOServicePlane, &kids) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(kids) }
            while case let kid = IOIteratorNext(kids), kid != 0 {
                defer { IOObjectRelease(kid) }
                func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(kid, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
                // "pid 415, Shop"
                guard let use = prop("AppUsage") as? [[String: Any]], let who = prop("IOUserClientCreator") as? String,
                      let pid = Int32(who.dropFirst(4).prefix { $0.isNumber }) else { continue }
                told = true
                var id: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(kid, &id) == KERN_SUCCESS else { continue }
                out[id] = AppLoad.Client(pid: pid, seconds: use.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0) } / 1e9)
            }
        }
        return told ? out : nil
    }

    /// What a person would call it: the app a helper belongs to, the folder a script runs in, words for macOS's own.
    private static func name(_ pid: Int32, _ path: String) -> String {
        if own.contains(pid) || path.hasSuffix("/DevToolsWidget") { return "Dev Buddy" }
        if path.contains("/WebKit.framework/"), let owner = AppMemory.responsible(for: pid), owner != pid,
           let app = HealthCollect.appName(AppMemory.path(owner)) { return app }
        let file = (path as NSString).lastPathComponent
        let language = file.lowercased().prefix { $0.isLetter }
        if ["node", "python", "ruby", "java", "bun", "deno", "php"].contains(language), let dir = folder(pid) { return "\(file) (\(dir))" }
        if let app = HealthCollect.appName(path) { return HealthRules.appLabel(app) }
        switch file {
        case "WindowServer": return L("Drawing the screen (WindowServer)", "Vẽ màn hình (WindowServer)")
        case "ScreensharingAgent", "screensharingd": return L("Screen Sharing", "Chia sẻ màn hình")
        case "mds", "mds_stores", "mdworker", "mdworker_shared": return "Spotlight"
        case "backupd": return "Time Machine"
        default: return file
        }
    }
    /// The folder a program was started in, when it says something: not the disk, not the home folder.
    private static func folder(_ pid: Int32) -> String? {
        var v = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, size) == size else { return nil }
        let dir = withUnsafePointer(to: &v.pvi_cdir.vip_path) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
        return dir == "/" || dir.isEmpty || dir == NSHomeDirectory() ? nil : (dir as NSString).lastPathComponent
    }
}
