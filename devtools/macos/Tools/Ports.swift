import AppKit
import WebKit

/// One process listening on a TCP port, as the System tab shows it.
struct ListeningPort {
    let port: Int
    let pid: Int32
    let name: String      // short process name from lsof, e.g. "node"
    let command: String   // full command line from ps
    let cwd: String       // the folder it was started in, which names the project
    let local: Bool       // bound to localhost only, unreachable from other machines
    var info = ProcessInfoRow()
    var owner = PortOwner(kind: .app, name: "")   // its line on the page, set by Ports.list()

    /// Part of macOS (AirPlay receiver, rapportd…): listed, never stopped from here.
    var system: Bool { command.hasPrefix("/System/") || command.hasPrefix("/usr/libexec/") || command.hasPrefix("/usr/sbin/") }

    /// A server you started for development: run from a folder in your home (not an app's data folder),
    /// on a fixed port rather than one the OS handed out (49152 and up).
    var dev: Bool {
        let home = NSHomeDirectory()
        return !system && port < 49152 && cwd.hasPrefix(home + "/") && !cwd.hasPrefix(home + "/Library/")
    }

    var facts: PortFacts {
        PortFacts(port: port, name: name, local: local, system: system, dev: dev, service: info.service,
                  orphan: info.ppid == 1 && info.service == nil && info.app == nil,
                  cwdMissing: !cwd.isEmpty && cwd != "/" && !FileManager.default.fileExists(atPath: cwd),
                  uptime: info.uptime, connections: info.connections, app: info.app)
    }

    var json: [String: Any] {
        let advice = PortAdvice.assess(facts)
        var j: [String: Any] = ["port": port, "pid": Int(pid), "name": name, "command": TunnelArgs.redacted(command), "kind": owner.kind.rawValue, "owner": owner.name, "cwd": cwd, "local": local,
                                "system": system, "dev": dev, "connections": info.connections,
                                "chain": info.chain, "level": advice.level.rawValue, "reasons": advice.reasons,
                                "ifStopped": advice.ifStopped, "stoppable": advice.stoppable,
                                "cwdMissing": facts.cwdMissing]
        if let v = info.uptime { j["uptime"] = v }
        if let v = info.cpu { j["cpu"] = v }
        if let v = info.rssKB { j["rssKB"] = v }
        if let v = info.service { j["service"] = v }
        if let v = info.app { j["app"] = v }
        if let v = info.repo { j["repo"] = v }
        if let v = info.branch { j["branch"] = v }
        return j
    }
}

enum Ports {
    /// Port → the program listening on it. One lsof call, nothing else: the buddy's watch of pinned ports.
    static func listening() -> [Int: String] {
        var out: [Int: String] = [:], name = ""
        for line in HealthCollect.text("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fcn"]).split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            if tag == "c" { name = value }
            if tag == "n", let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) { out[port] = out[port] ?? name }
        }
        return out
    }

    /// Listening TCP ports of the current user's processes (lsof without sudo sees only those),
    /// one entry per (process, port), sorted by port.
    static func list() -> [ListeningPort] {
        let raw = HealthCollect.text("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"])
        var seen = Set<String>(), rows: [(Int, Int32, String, Bool)] = []
        var pid: Int32 = 0, name = ""
        var addrs: [Int32: [Int: Bool]] = [:]
        for line in raw.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": pid = Int32(value) ?? 0
            case "c": name = value
            case "n":
                // "127.0.0.1:3000", "[::1]:3000", "*:4400"
                guard let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                let host = String(value[..<colon])
                let local = host.hasPrefix("127.") || host == "[::1]" || host == "localhost"
                addrs[pid, default: [:]][port] = (addrs[pid]?[port] ?? true) && local
                if seen.insert("\(pid):\(port)").inserted { rows.append((port, pid, name, local)) }
            default: break
            }
        }
        let pids = Set(rows.map { $0.1 })
        let statics = staticFacts(pids), stats = statsOf(pids), conns = connectionsOf(pids)
        var list = rows.map { port, pid, name, _ in
            let st = statics[pid]
            var row = ListeningPort(port: port, pid: pid, name: name, command: st?.command ?? name,
                                    cwd: st?.cwd ?? "", local: addrs[pid]?[port] ?? false)
            let live = stats[pid]
            row.info.ppid = live?.ppid ?? 0
            row.info.uptime = live?.uptime
            row.info.cpu = live?.cpu
            row.info.rssKB = live?.rssKB
            row.info.service = st?.service
            row.info.app = st?.app
            row.info.chain = st?.chain ?? []
            row.info.connections = conns["\(pid):\(port)"] ?? 0
            row.info.repo = st?.repo
            row.info.branch = st?.branch
            return row
        }.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
        let home = NSHomeDirectory()
        let owners = PortOwner.list(list.map { r in
            .init(port: r.port, name: r.name, command: r.command, cwd: r.cwd, home: home, system: r.system, service: r.info.service,
                  app: r.info.app, ownApp: appName(r.command), repo: r.info.repo)
        })
        for i in list.indices { list[i].owner = owners[i] }
        return list
    }

    /// Stops a process that is in the current list (never an arbitrary pid sent by the page).
    /// SIGTERM first; `force` sends SIGKILL. Replies whether the process is gone after up to 2 s.
    static func stop(pid: Int32, force: Bool, done: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard pid > 1, let row = list().first(where: { $0.pid == pid }), !row.system else {
                return DispatchQueue.main.async { done(false) }
            }
            kill(pid, force ? SIGKILL : SIGTERM)
            var gone = false
            for _ in 0..<20 {
                if kill(pid, 0) != 0 { gone = true; break }
                usleep(100_000)
            }
            DispatchQueue.main.async { done(gone) }
        }
    }

    private static func cwdOf(_ pids: Set<Int32>) -> [Int32: String] {
        guard !pids.isEmpty else { return [:] }
        let raw = HealthCollect.text("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fpn", "-p", pids.map(String.init).joined(separator: ",")])
        var out: [Int32: String] = [:], pid: Int32 = 0
        for line in raw.split(separator: "\n") {
            if line.first == "p" { pid = Int32(line.dropFirst()) ?? 0 }
            else if line.first == "n" { out[pid] = String(line.dropFirst()) }
        }
        return out
    }

    private static func commandOf(_ pids: Set<Int32>) -> [Int32: String] {
        guard !pids.isEmpty else { return [:] }
        let raw = HealthCollect.text("/bin/ps", ["-o", "pid=,command=", "-p", pids.map(String.init).joined(separator: ",")])
        var out: [Int32: String] = [:]
        for line in raw.split(separator: "\n") {
            let parts = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            if parts.count == 2, let pid = Int32(parts[0]) { out[pid] = String(parts[1]) }
        }
        return out
    }

    /// What does not change while a process lives: looked up once per pid (a refresh every 5 s would otherwise
    /// spawn a dozen processes). Keyed by pid and command, so a reused pid is looked up again.
    struct Static { var command: String; var cwd: String; var chain: [String]; var app: String?
                    var service: String?; var repo: String?; var branch: String? }
    private static var cache: [Int32: Static] = [:]
    private static let lock = NSLock()

    private static func staticFacts(_ pids: Set<Int32>) -> [Int32: Static] {
        let commands = commandOf(pids)
        lock.lock()
        cache = cache.filter { pids.contains($0.key) && commands[$0.key] == $0.value.command }
        let missing = pids.filter { cache[$0] == nil }
        lock.unlock()
        guard !missing.isEmpty else { lock.lock(); defer { lock.unlock() }; return cache }
        let cwds = cwdOf(missing), services = servicesByPid()
        let chains = chainsOf(statsOf(missing))
        var fresh: [Int32: Static] = [:]
        for pid in missing {
            let command = commands[pid] ?? ""
            let cwd = cwds[pid] ?? ""
            let chain = chains[pid]
            // The process itself or an ancestor (launchd → npm → node) run by launchd: a managed service.
            let label = ([pid] + (chain?.pids ?? [])).lazy.compactMap { services[$0] }
                .first { !$0.hasPrefix("application.") }
            let git = gitOf(cwd)
            fresh[pid] = Static(command: command, cwd: cwd, chain: chain?.names ?? [],
                                app: appName(command) ?? chain?.app, service: label, repo: git?.repo, branch: git?.branch)
        }
        lock.lock(); defer { lock.unlock() }
        cache.merge(fresh) { $1 }
        return cache
    }

    struct Stat { var ppid: Int32; var uptime: Int?; var cpu: Double; var rssKB: Int; var comm: String }

    /// pid, parent, elapsed time, CPU and memory in one ps call.
    private static func statsOf(_ pids: Set<Int32>) -> [Int32: Stat] {
        guard !pids.isEmpty else { return [:] }
        let raw = HealthCollect.text("/bin/ps", ["-o", "pid=,ppid=,etime=,%cpu=,rss=,comm=", "-p", pids.map(String.init).joined(separator: ",")])
        var out: [Int32: Stat] = [:]
        for line in raw.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard f.count >= 5, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
            out[pid] = Stat(ppid: ppid, uptime: PortAdvice.seconds(fromElapsed: String(f[2])), cpu: Double(f[3]) ?? 0,
                            rssKB: Int(f[4]) ?? 0, comm: f.count > 5 ? String(f[5]) : "")
        }
        return out
    }

    /// Who started each process: parent names up to launchd, and the first app among them (Terminal, Cursor…).
    /// Walked with a few `ps -p` rounds: `ps -ax` may not list every process.
    private static func chainsOf(_ stats: [Int32: Stat]) -> [Int32: (names: [String], pids: [Int32], app: String?)] {
        var known: [Int32: (ppid: Int32, comm: String)] = [:]
        var frontier = Set(stats.values.map(\.ppid)).filter { $0 > 1 }
        for _ in 0..<6 where !frontier.isEmpty {
            let raw = HealthCollect.text("/bin/ps", ["-o", "pid=,ppid=,comm=", "-p", frontier.map(String.init).joined(separator: ",")])
            var next = Set<Int32>()
            for line in raw.split(separator: "\n") {
                let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
                guard f.count == 3, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
                known[pid] = (ppid, String(f[2]))
                if ppid > 1 && known[ppid] == nil { next.insert(ppid) }
            }
            frontier = next
        }
        var out: [Int32: (names: [String], pids: [Int32], app: String?)] = [:]
        for (pid, st) in stats {
            var names: [String] = [], pids: [Int32] = [], app: String?, cur = st.ppid
            while cur > 1, let k = known[cur], names.count < 6 {
                names.append(shortName(k.comm)); pids.append(cur)
                if app == nil { app = appName(k.comm) }
                cur = k.ppid
            }
            if cur == 1 { names.append("launchd") }
            out[pid] = (names, pids, app)
        }
        return out
    }

    /// "/Applications/Cursor.app/Contents/…/Cursor Helper" → "Cursor".
    static func appName(_ path: String) -> String? {
        // The Claude Code CLI (its own "claude.app" bundle or a bare "claude" binary), not the Claude desktop app.
        let exe = path.split(separator: " ").first.map(String.init) ?? path
        if path.contains("/claude-code/") || exe == "claude" || exe.hasSuffix("/claude") { return "Claude Code" }
        guard let r = path.range(of: ".app/") else { return nil }
        let name = path[..<r.lowerBound].split(separator: "/").last.map(String.init)
        return name == "claude" ? "Claude Code" : name
    }

    private static func shortName(_ comm: String) -> String {
        appName(comm) ?? comm.split(separator: "/").last.map(String.init) ?? comm
    }

    /// pid → launchd label (`launchctl list`: "PID<TAB>Status<TAB>Label", "-" when not running).
    private static func servicesByPid() -> [Int32: String] {
        var out: [Int32: String] = [:]
        for line in HealthCollect.text("/bin/launchctl", ["list"]).split(separator: "\n").dropFirst() {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            if f.count >= 3, let pid = Int32(f[0]) { out[pid] = String(f[2]) }
        }
        return out
    }

    /// "pid:port" → clients connected to that listening port right now.
    private static func connectionsOf(_ pids: Set<Int32>) -> [String: Int] {
        guard !pids.isEmpty else { return [:] }
        let raw = HealthCollect.text("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:ESTABLISHED", "-a", "-p", pids.map(String.init).joined(separator: ","), "-Fpn"])
        var out: [String: Int] = [:], pid: Int32 = 0
        for line in raw.split(separator: "\n") {
            if line.first == "p" { pid = Int32(line.dropFirst()) ?? 0; continue }
            guard line.first == "n", let arrow = line.range(of: "->") else { continue }
            let localSide = line[line.index(after: line.startIndex)..<arrow.lowerBound]
            guard let colon = localSide.lastIndex(of: ":"), let port = Int(localSide[localSide.index(after: colon)...]) else { continue }
            out["\(pid):\(port)", default: 0] += 1
        }
        return out
    }

    /// Repository folder name and branch of the folder a server runs in (reads .git/HEAD, runs no git).
    private static func gitOf(_ cwd: String) -> (repo: String, branch: String?)? {
        guard !cwd.isEmpty, cwd != "/" else { return nil }
        var dir = URL(fileURLWithPath: cwd)
        let fm = FileManager.default
        for _ in 0..<8 {
            let git = dir.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: git.path, isDirectory: &isDir) {
                var headURL = git.appendingPathComponent("HEAD")
                if !isDir.boolValue, let link = try? String(contentsOf: git, encoding: .utf8),
                   let r = link.range(of: "gitdir: ") {   // worktree: .git is a file pointing at the real folder
                    let path = link[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    headURL = URL(fileURLWithPath: path, relativeTo: dir).appendingPathComponent("HEAD")
                }
                let head = (try? String(contentsOf: headURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
                let branch = head.flatMap { $0.hasPrefix("ref: refs/heads/") ? String($0.dropFirst(16)) : nil }
                return (dir.lastPathComponent, branch)
            }
            let up = dir.deletingLastPathComponent()
            if up.path == dir.path || up.path == "/" || up.path == NSHomeDirectory() { break }
            dir = up
        }
        return nil
    }

    /// Looks at what a local server answers on "/" (status, page title, server header). Localhost only, 2 s.
    static func probe(port: Int, done: @escaping ([String: Any]) -> Void) {
        guard (1...65535).contains(port), let url = URL(string: "http://localhost:\(port)/") else { return done([:]) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 3   // a "/" that streams forever must still answer
        config.urlCache = nil
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        req.setValue("text/html,*/*", forHTTPHeaderField: "accept")
        let session = URLSession(configuration: config)
        session.dataTask(with: req) { data, response, error in
            defer { session.finishTasksAndInvalidate() }
            var out: [String: Any] = [:]
            if let http = response as? HTTPURLResponse {
                out["status"] = http.statusCode
                if let s = http.value(forHTTPHeaderField: "Server") { out["server"] = s }
                if let t = http.value(forHTTPHeaderField: "Content-Type") { out["type"] = t }
                if let data, let html = String(data: data.prefix(65_536), encoding: .utf8),
                   let a = html.range(of: "<title", options: .caseInsensitive),
                   let gt = html[a.upperBound...].firstIndex(of: ">"),
                   let b = html.range(of: "</title>", options: .caseInsensitive, range: gt..<html.endIndex) {
                    let title = html[html.index(after: gt)..<b.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty { out["title"] = String(title.prefix(120)) }
                }
            } else {
                out["error"] = (error as? URLError)?.code == .timedOut ? "timeout" : "nohttp"
            }
            DispatchQueue.main.async { done(out) }
        }.resume()
    }
}

/// Page → app messages for the "Cổng đang mở" panel:
/// "list" → [port]; "outside" → what reaches this Mac through a tunnel (ExposureScan); {"visit": id} → opens one of those;
/// {"stop": pid, "force": Bool} → whether it is gone; {"open": port} → opens localhost:port;
/// {"probe": port} → what the server answers on "/"; {"reveal": pid} → shows its folder in Finder.
final class PortsBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        if (m.body as? String) == "list" {
            DispatchQueue.global(qos: .userInitiated).async {
                let rows = Ports.list().map(\.json)
                DispatchQueue.main.async { replyHandler(rows, nil) }
            }
            return
        }
        if (m.body as? String) == "outside" {
            DispatchQueue.global(qos: .userInitiated).async {
                let found = ExposureScan.run().json
                DispatchQueue.main.async { replyHandler(found, nil) }
            }
            return
        }
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "unknown message") }
        if let id = body["visit"] as? String {   // only an address from the last scan, never one sent by the page
            let url = id == "cloudflare" ? URL(string: "https://one.dash.cloudflare.com/") : ExposureScan.url(id: id)
            if let url { NSWorkspace.shared.open(url) }
            return replyHandler(url != nil, nil)
        }
        if let t = body["tunnel"] as? String {
            // Sharing on the internet (Tools/Tunnel.swift). Starting asks in a macOS alert first.
            MainActor.assumeIsolated {
                let tunnel = Tunnel.shared
                switch t {
                case "status": replyHandler(tunnel.json, nil)
                case "quick", "named":
                    tunnel.start(t == "quick" ? .quick : .named, port: (body["port"] as? NSNumber)?.intValue) { problem in
                        var j = tunnel.json
                        if let problem { j["message"] = problem }
                        replyHandler(j, nil)
                    }
                case "renew":
                    tunnel.renew { problem in
                        var j = tunnel.json
                        if let problem { j["message"] = problem }
                        replyHandler(j, nil)
                    }
                case "wait": tunnel.keepWaiting(); replyHandler(tunnel.json, nil)
                case "stop": tunnel.stop(); replyHandler(tunnel.json, nil)
                case "remove": tunnel.remove(); replyHandler(tunnel.json, nil)
                case "save":
                    var j = tunnel.json
                    if let problem = Tunnel.saveNamed(token: body["token"] as? String ?? "", hostname: body["hostname"] as? String ?? "") { j["message"] = problem }
                    else { j = tunnel.json }
                    replyHandler(j, nil)
                case "forget":
                    if tunnel.kind == .named { tunnel.stop() }
                    Tunnel.forgetNamed(); replyHandler(tunnel.json, nil)
                case "copy":
                    if let a = tunnel.link { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(a, forType: .string) }
                    replyHandler(tunnel.link != nil, nil)
                case "visit":
                    if let a = tunnel.link, let u = URL(string: a) { NSWorkspace.shared.open(u) }
                    replyHandler(tunnel.link != nil, nil)
                default: replyHandler(nil, "unknown message")
                }
            }
            return
        }
        if let pid = (body["stop"] as? NSNumber)?.int32Value {
            Ports.stop(pid: pid, force: (body["force"] as? Bool) == true) { replyHandler($0, nil) }
        } else if let port = (body["probe"] as? NSNumber)?.intValue {
            Ports.probe(port: port) { replyHandler($0, nil) }
        } else if let pid = (body["reveal"] as? NSNumber)?.int32Value {
            // Only the folder of a listed process, never a path sent by the page.
            DispatchQueue.global(qos: .userInitiated).async {
                let cwd = Ports.list().first { $0.pid == pid }?.cwd ?? ""
                DispatchQueue.main.async {
                    let ok = !cwd.isEmpty && cwd != "/" && FileManager.default.fileExists(atPath: cwd)
                    if ok { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: cwd)]) }
                    replyHandler(ok, nil)
                }
            }
        } else if let port = (body["open"] as? NSNumber)?.intValue, (1...65535).contains(port),
                  let url = URL(string: "http://localhost:\(port)") {
            NSWorkspace.shared.open(url)
            replyHandler(true, nil)
        } else {
            replyHandler(nil, "unknown message")
        }
    }
}
