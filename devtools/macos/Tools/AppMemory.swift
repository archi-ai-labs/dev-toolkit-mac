import Darwin
import Foundation
import WebKit

/// How much memory Dev Buddy uses right now, split by the parts someone can switch off (Settings › Usage).
///
/// The number is each process's physical footprint, the one Activity Monitor shows as Memory. Parts that live inside the
/// menu bar app (clipboard history, decoding a selection, CPU/RAM) have no process of their own and no number.
enum AppMemory {
    /// Bytes by part; a part that is not running is absent. `panel` is every page of the panel (the NOW view too) with
    /// its WebKit helpers. Runs launchctl, so not on the main thread.
    static func read() -> [String: UInt64] {
        let me = getpid()
        let all = processes()
        var out: [String: UInt64] = [:]
        func add(_ part: String, _ pid: pid_t) { if let n = footprint(pid) { out[part, default: 0] += n } }

        add("app", me)
        for p in all where p != me {
            if path(p).hasSuffix("/DevToolsWidget") { add("widget", p) }
            else if responsible(for: p) == me, path(p).contains(".xpc/") { add("panel", p) }
        }
        for (part, label) in [("server", NowClient.serviceLabel), ("health", HealthCLI.label)] {
            guard let root = agentPID(label) else { continue }
            family(root, all).forEach { add(part, $0) }
        }
        return out
    }
    /// A process with what it started: the server runs git and ps now and then.
    private static func family(_ root: pid_t, _ all: [pid_t]) -> Set<pid_t> {
        var family: Set<pid_t> = [root], grew = true
        while grew {
            let next = family.union(all.filter { parent($0).map(family.contains) ?? false })
            grew = next.count > family.count; family = next
        }
        return family
    }
    /// The NOW server's processes. `node` says nothing about whose it is, so the list of busiest apps asks here.
    static func server(root: pid_t) -> Set<pid_t> { family(root, processes()) }
    static func serverRoot() -> pid_t? { agentPID(NowClient.serviceLabel) }

    // MARK: For the Dev Buddy tile, every few seconds while it is on screen

    private struct Known { var part: String, child: Bool }
    /// Which process is what. Looked up again every half minute; in between only new processes are.
    nonisolated(unsafe) private static var known: [pid_t: Known?] = [:], knownAt = 0.0
    private static let scale: Double = { var t = mach_timebase_info(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e9 }()

    /// The same processes and the same measure as `read()`, with their processor time. launchctl runs twice a minute at
    /// most. One caller at a time, never on the main thread.
    static func reading() -> [UseMeter.Proc] {
        let me = getpid(), now = ProcessInfo.processInfo.systemUptime, all = processes()
        if now - knownAt > 30 {
            knownAt = now; known = [me: Known(part: "app", child: false)]
            for (part, label) in [("server", NowClient.serviceLabel), ("health", HealthCLI.label)] { if let root = agentPID(label) { known[root] = Known(part: part, child: false) } }
        }
        let alive = Set(all)
        known = known.filter { alive.contains($0.key) }
        for p in all where known[p] == nil {   // a parent is listed before or after its child, so new ones are asked for their whole line
            var up = parent(p), line = 0
            while let u = up, u > 1, line < 6 {
                if let k = known[u] ?? nil, k.part == "server" || k.part == "health" { known[p] = Known(part: k.part, child: true); break }
                up = parent(u); line += 1
            }
            if known[p] != nil { continue }
            let at = path(p)
            if at.hasSuffix("/DevToolsWidget") { known[p] = Known(part: "widget", child: false) }
            else if at.contains(".xpc/"), responsible(for: p) == me { known[p] = Known(part: "panel", child: false) }
            else { known.updateValue(nil, forKey: p) }
        }
        return known.compactMap { pid, k in
            guard let k, let r = usage(pid), let b = began(pid) else { return nil }
            // What the app itself started (Claude Code, launchctl) is not Dev Buddy's own use, so its children stay out.
            let family = k.part == "server" || k.part == "health"
            return UseMeter.Proc(pid: pid, part: k.part, bytes: r.ri_phys_footprint, cpu: Double(r.ri_user_time + r.ri_system_time) * scale,
                                 children: family ? Double(r.ri_child_user_time + r.ri_child_system_time) * scale : 0, began: b, child: k.child)
        }
    }
    /// When this app was started, seconds since 1970.
    static var startedAt: Double? { began(getpid()) }

    /// Once the panel's page is gone: WebKit leaves its drawing process running (15 MB) and starts a new one when a page
    /// needs it, as after a crash. The process that stores page data is left alone. Then the app's own free pages.
    static func giveBack() {
        let me = getpid()
        let mine = processes().filter { $0 != me && path($0).hasSuffix("/com.apple.WebKit.GPU") && responsible(for: $0) == me }
        let pages = processes().contains { $0 != me && path($0).hasSuffix("/com.apple.WebKit.WebContent") && responsible(for: $0) == me }
        if !pages { mine.forEach { kill($0, SIGTERM) } }
        malloc_zone_pressure_relief(nil, 0)
    }

    private static func processes() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(n, 0))).filter { $0 > 0 }
    }
    private static func footprint(_ pid: pid_t) -> UInt64? { usage(pid)?.ri_phys_footprint }
    private static func usage(_ pid: pid_t) -> rusage_info_v2? {
        var r = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &r) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return ok == 0 ? r : nil
    }
    static func path(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }
    private static func info(_ pid: pid_t) -> proc_bsdinfo? {
        var b = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, size) == size ? b : nil
    }
    private static func parent(_ pid: pid_t) -> pid_t? { info(pid).map { pid_t($0.pbi_ppid) } }
    private static func began(_ pid: pid_t) -> Double? { info(pid).map { Double($0.pbi_start_tvsec) + Double($0.pbi_start_tvusec) / 1e6 } }
    private static func agentPID(_ label: String) -> pid_t? {
        guard let text = HealthCollect.run("/bin/launchctl", ["list", label]).flatMap({ String(data: $0, encoding: .utf8) }),
              let line = text.split(separator: "\n").first(where: { $0.contains("\"PID\" = ") }) else { return nil }
        return pid_t(line.filter(\.isNumber))
    }

    /// Which app a helper process works for, as Activity Monitor groups them. Looked up by name: it has no header.
    private static let responsibleFn: (@convention(c) (pid_t) -> pid_t)? = {
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(f, to: (@convention(c) (pid_t) -> pid_t).self)
    }()
    static func responsible(for pid: pid_t) -> pid_t? { responsibleFn?(pid) }
}

/// The panel's page. While `asleep` it has no web process, and a script sent to it is dropped: WebKit would start an
/// empty process just to run it.
final class PanelWebView: WKWebView {
    var asleep = false
    override func evaluateJavaScript(_ js: String, completionHandler: (@MainActor @Sendable (Any?, (any Error)?) -> Void)? = nil) {
        guard !asleep else { completionHandler?(nil, nil); return }
        super.evaluateJavaScript(js, completionHandler: completionHandler)
    }
    @discardableResult override func reload() -> WKNavigation? { asleep ? nil : super.reload() }
    @discardableResult override func reloadFromOrigin() -> WKNavigation? { asleep ? nil : super.reloadFromOrigin() }
}
