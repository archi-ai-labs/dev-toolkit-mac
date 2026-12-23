import Foundation

/// Asks Docker, cloudflared, Tailscale and ngrok what they open (read only; parsing in Tools/Exposure.swift).
/// Runs off the main thread, while the Open ports page is on screen. Every question has a time limit.
enum ExposureScan {
    enum Docker: String {
        case none             // not installed
        case off              // installed, not running: its containers are down, so nothing is behind them
        case slow             // did not answer in time: what it runs is not known
        case on
    }
    struct Result {
        var ways: [WayIn] = []
        var docker = Docker.none
        var boxes: [ContainerBox] = []
        var json: [String: Any] {
            ["ways": ways.map(\.json), "docker": docker.rawValue,
             "boxes": boxes.flatMap { b in b.published.map { ["port": $0, "name": b.name, "project": b.project] as [String: Any] } }]
        }
    }

    private static let lock = NSLock()
    private static var shown: [String: URL] = [:]                  // what the page was given last: it opens these, by id
    private static var logged: [String: (at: Date, ways: Ingress, quick: String?)] = [:]   // container id → what its log said

    static func url(id: String) -> URL? { lock.lock(); defer { lock.unlock() }; return shown[id] }

    static func run() -> Result {
        var r = Result(), local: [WayIn] = []
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async { local = onThisMac(); group.leave() }
        let d = containers()
        group.wait()
        r.docker = d.state; r.boxes = d.boxes
        r.ways = Exposure.tidy(d.ways + local)
        lock.lock()
        shown = Dictionary(r.ways.compactMap { w in w.url.map { (w.id, $0) } }) { a, _ in a }
        lock.unlock()
        return r
    }

    // MARK: Docker

    private static var dockerTool: String? {
        HealthCollect.tool("docker") ?? [NSHomeDirectory() + "/.docker/bin/docker", "/Applications/Docker.app/Contents/Resources/bin/docker"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func containers() -> (state: Docker, boxes: [ContainerBox], ways: [WayIn]) {
        guard let docker = dockerTool else { return (.none, [], []) }
        func ask(_ args: [String]) -> String? { HealthCollect.run(docker, args).map { String(decoding: $0, as: UTF8.self) } }
        guard let list = ask(["ps", "-q", "--no-trunc"]) else { return (.slow, [], []) }
        let ids = list.split(separator: "\n").map(String.init)
        if ids.isEmpty {   // no containers, or no Docker: only the server's version tells
            guard let v = ask(["version", "--format", "{{.Server.Version}}"]) else { return (.slow, [], []) }
            return (v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .off : .on, [], [])
        }
        guard let text = ask(["inspect", "--type", "container", "--format", ContainerBox.format] + ids) else { return (.slow, [], []) }
        let boxes = ContainerBox.list(text)
        var ways: [WayIn] = []
        for b in boxes {
            if b.isCloudflared { ways += cloudflared(b, ask).map { b.resolve($0, among: boxes) } }
            else if b.isNgrok { ways.append(WayIn(via: .ngrok, through: b.name, docker: true)) }
        }
        return (.on, boxes, ways)
    }

    private static func cloudflared(_ b: ContainerBox, _ ask: ([String]) -> String?) -> [WayIn] {
        let base = WayIn(via: .cloudflare, through: b.name, docker: true)
        // Only for this container: its arguments, which say where the config is, and its mounts.
        let raw = ask(["inspect", "--type", "container", "--format", #"{"args":{{json .Args}},"mounts":{{json .Mounts}}}"#, b.id]) ?? ""
        let j = (try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]) ?? [:]
        let args = TunnelArgs(j["args"] as? [String] ?? [])
        let mounts = (j["mounts"] as? [[String: Any]] ?? []).compactMap { m -> Mount? in
            guard m["Type"] as? String == "bind", let s = m["Source"] as? String, let d = m["Destination"] as? String else { return nil }
            return Mount(from: s, to: d)
        }
        if args.url == nil {
            let usual = ["/home/nonroot/.cloudflared", "/etc/cloudflared", "/root/.cloudflared"].flatMap { ["\($0)/config.yml", "\($0)/config.yaml"] }
            for path in args.config.map({ [$0] }) ?? usual {
                guard let file = Mount.host(of: path, in: mounts), case .rules(let rules) = ingress(file) else { continue }
                return Exposure.ways(rules, like: base)
            }
        }
        let said = log(b, ask)
        if case .rules(let rules) = said.ways { return Exposure.ways(rules, like: base) }
        var one = base
        one.service = args.url ?? ""
        one.host = said.quick
        return [one]
    }

    /// What the tunnel wrote as it started and lately. Kept for a minute: a log can be long.
    private static func log(_ b: ContainerBox, _ ask: ([String]) -> String?) -> (ways: Ingress, quick: String?) {
        let key = b.id + b.started
        lock.lock(); let known = logged[key]; lock.unlock()
        if let known, -known.at.timeIntervalSinceNow < 60 { return (known.ways, known.quick) }
        // `docker logs` sends the program's stderr to its own stderr, where cloudflared writes: joined by sh. The id is hex.
        guard let docker = dockerTool, b.id.allSatisfy(\.isHexDigit) else { return (.absent, nil) }
        func read(_ more: String) -> String { HealthCollect.text("/bin/sh", ["-c", #""$0" logs --since "$1" \#(more) "$2" 2>&1"#, docker, b.started, b.id], timeout: 3) }
        let recent = read("--tail 400"), first = read("| head -400")
        var ways = Ingress.log(recent)
        if ways == .absent { ways = Ingress.log(first) }
        let quick = Exposure.quickHost(recent) ?? Exposure.quickHost(first)
        lock.lock(); logged[key] = (Date(), ways, quick); lock.unlock()
        return (ways, quick)
    }

    // MARK: Programs on this Mac

    private static func onThisMac() -> [WayIn] {
        var tunnels: [(pid: Int32, path: String)] = [], agents: [Int32] = [], tailscale = false
        let own = NSHomeDirectory() + "/.now-dashboard/tunnel/"        // Dev Buddy's own, which the page shows by itself
        for line in HealthCollect.text("/bin/ps", ["-axo", "pid=,comm="], timeout: 3).split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard f.count == 2, let pid = Int32(f[0]) else { continue }
            let path = String(f[1]), name = path.split(separator: "/").last ?? ""
            if name == "cloudflared", !path.hasPrefix(own) { tunnels.append((pid, path)) }
            else if name == "ngrok" { agents.append(pid) }
            else if path.contains("tailscale") || name == "Tailscale" { tailscale = true }
        }
        var ways = tunnels.flatMap { cloudflared($0.pid) }
        for pid in agents {
            let found = ports(of: pid).lazy.compactMap { get($0, "/api/tunnels") }.map(Exposure.ngrok).first { !$0.isEmpty }
            ways += found ?? [WayIn(via: .ngrok, through: "ngrok")]
        }
        // Only when it runs already: the app's own program is also its command line.
        if tailscale, let t = HealthCollect.tool("tailscale") ?? ["/Applications/Tailscale.app/Contents/MacOS/Tailscale"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            ways += Exposure.tailscale(HealthCollect.run(t, ["serve", "status", "--json"], timeout: 2) ?? Data())
        }
        return ways
    }

    private static func cloudflared(_ pid: Int32) -> [WayIn] {
        let base = WayIn(via: .cloudflare, through: "cloudflared")
        let args = TunnelArgs(HealthCollect.text("/bin/ps", ["-o", "command=", "-p", "\(pid)"], timeout: 2).split(whereSeparator: \.isWhitespace).map(String.init))
        let mine = ports(of: pid)
        // Its metrics page knows the rules in use, also those kept at Cloudflare, and a quick tunnel's address.
        for p in mine {
            if args.url != nil, let d = get(p, "/quicktunnel"), let host = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["hostname"] as? String, Ingress.isHost(host) {
                var w = base; w.host = host; w.service = args.url ?? ""
                return [Exposure.onMac(w)]
            }
            if let d = get(p, "/config"), case .rules(let rules) = Ingress.json(d), !rules.isEmpty { return Exposure.ways(rules, like: base).map(Exposure.onMac) }
        }
        if args.url == nil, !args.token {
            let home = NSHomeDirectory()
            let usual = ["\(home)/.cloudflared", "\(home)/.cloudflare-warp", "\(home)/cloudflare-warp", "/etc/cloudflared", "/usr/local/etc/cloudflared"].flatMap { ["\($0)/config.yml", "\($0)/config.yaml"] }
            for path in args.config.map({ [($0 as NSString).expandingTildeInPath] }) ?? usual {
                if case .rules(let rules) = ingress(path) { return Exposure.ways(rules, like: base).map(Exposure.onMac) }
            }
        }
        var w = base; w.service = args.url ?? ""
        return [Exposure.onMac(w)]
    }

    // MARK: Small helpers

    /// Only a YAML config, never a file kept among secrets.
    private static func ingress(_ path: String) -> Ingress {
        guard path.hasPrefix("/"), TunnelArgs.isYAML(path), !path.split(separator: "/").contains("secrets"),
              let size = (try? FileManager.default.attributesOfItem(atPath: (path as NSString).resolvingSymlinksInPath))?[.size] as? Int, size < 262_144,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return .absent }
        return Ingress.yaml(text)
    }

    private static func ports(of pid: Int32) -> [Int] {
        HealthCollect.text("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(pid)", "-iTCP", "-sTCP:LISTEN", "-Fn"], timeout: 3).split(separator: "\n")
            .filter { $0.first == "n" }.compactMap { $0.split(separator: ":").last.flatMap { Int($0) } }
    }

    /// Localhost only, half a second.
    private static func get(_ port: Int, _ path: String) -> Data? {
        HealthCollect.run("/usr/bin/curl", ["-sf", "-m", "0.5", "--noproxy", "*", "http://127.0.0.1:\(port)\(path)"], timeout: 1).flatMap { $0.isEmpty ? nil : $0 }
    }
}
