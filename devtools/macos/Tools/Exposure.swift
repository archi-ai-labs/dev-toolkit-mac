import Foundation

// What reaches this Mac from outside without a listening port: a tunnel connects outward, so lsof never sees it.
// Pure readers of what cloudflared, Docker, Tailscale and ngrok say; Tools/ExposureScan.swift asks them.
// Only hostnames and their targets are kept. A token on a command line is dropped where it is read (TunnelArgs), a
// container's environment is never asked for, and of a config file only the `ingress:` part is looked at.

/// One way in from outside.
struct WayIn: Equatable {
    enum Via: String { case cloudflare, tailscale, ngrok }
    var via: Via
    var host: String?         // nil: something runs, its address is not known on this Mac
    var path = ""
    var service = ""          // where it goes, as its config says: "http://gateway:8750"
    var through = ""          // the container or program that holds the tunnel
    var docker = false        // that is a container
    var backend: String?      // the container behind `service`
    var port: Int?            // the port on this Mac behind `service`
    var net = true            // false: only the user's own devices (tailscale serve)

    var id: String { [via.rawValue, through, host ?? "?", path, service].joined(separator: "|") }

    /// "http://gateway:8750" → "gateway:8750".
    var target: String { service.range(of: "://").map { String(service[$0.upperBound...]) } ?? service }

    /// The page to open: nil for a wildcard, an unknown address or anything that is not a plain hostname.
    var url: URL? {
        guard let host, !host.contains("*"), Ingress.isHost(host) else { return nil }
        return URL(string: "https://\(host)")
    }

    var json: [String: Any] {
        var j: [String: Any] = ["id": id, "via": via.rawValue, "path": path, "to": target, "through": through,
                                "docker": docker, "net": net, "opens": url != nil]
        if let host { j["host"] = host }
        if let backend { j["backend"] = backend }
        if let port { j["port"] = port }
        return j
    }
}

/// The ingress rules of a cloudflared config: which hostname goes where.
enum Ingress: Equatable {
    case absent               // no `ingress:` here
    case broken               // there is one, but it can't be read: never guess from half a file
    case rules([Rule])

    struct Rule: Equatable {
        var host: String?     // nil: the catch-all rule
        var path = ""
        var service: String
        /// "http_status:404" answers by itself: nothing on this Mac is behind it.
        var answersItself: Bool { service.hasPrefix("http_status:") }
    }

    static func isHost(_ s: String) -> Bool {
        s.count <= 253 && s.range(of: #"^(\*\.)?[A-Za-z0-9_]([A-Za-z0-9_-]*[A-Za-z0-9])?(\.[A-Za-z0-9_]([A-Za-z0-9_-]*[A-Za-z0-9])?)*(:\d{1,5})?$"#, options: .regularExpression) != nil
    }

    /// Reads the block list under a top-level `ingress:`. Not a YAML parser: the few shapes cloudflared's own docs use
    /// (block items, `{a: b}` items, quotes, comments); anything else is `broken`.
    static func yaml(_ text: String) -> Ingress {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix("ingress:") }) else { return .absent }
        let head = bare(String(lines[start].dropFirst("ingress:".count)))
        if head == "[]" { return .rules([]) }
        guard head == "" else { return .broken }
        var items: [[String: String]] = [], dash = -1, keys = -1
        for raw in lines[(start + 1)...] {
            guard let line = bare(raw) else { return .broken }
            if line.isEmpty { continue }
            let lead = raw.prefix { $0 == " " || $0 == "\t" }
            if lead.contains("\t") { return .broken }
            var indent = lead.count, body = line
            if line == "-" || line.hasPrefix("- ") {
                if dash < 0 { dash = indent }
                if indent == dash {
                    items.append([:]); keys = -1
                    let rest = line.dropFirst()
                    body = rest.trimmingCharacters(in: .whitespaces)
                    if body.isEmpty { continue }
                    indent += line.count - body.count
                    if body.hasPrefix("{") {
                        guard let flow = flowMap(body) else { return .broken }
                        items[items.count - 1] = flow; keys = Int.max; continue
                    }
                } else if indent < dash { break } else if keys >= 0, indent > keys || indent == keys { continue }   // a list inside a rule's settings
                else { return .broken }
            } else if indent == 0 { break }   // the next top-level key
            guard dash >= 0, !items.isEmpty else { return .broken }
            if keys < 0 { guard indent > dash else { return .broken }; keys = indent }
            if indent > keys { continue }     // originRequest and other settings under a rule
            guard indent == keys, let (k, v) = pair(body) else { return .broken }
            items[items.count - 1][k] = v
        }
        return made(items)
    }

    /// The same rules as cloudflared itself reports them, in JSON: {"config":{"ingress":[…]}} or {"ingress":[…]}.
    static func json(_ data: Data) -> Ingress {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .broken }
        guard let list = ((top["config"] as? [String: Any]) ?? top)["ingress"] as? [[String: Any]] else { return .absent }
        return made(list.map { item in
            var one: [String: String] = [:]
            for k in ["hostname", "path", "service"] { if let v = item[k] as? String { one[k] = v } }
            return one
        })
    }

    /// A tunnel managed at Cloudflare logs the rules it was sent: `Updated to new configuration config="{…}" version=3`.
    static func log(_ text: String) -> Ingress {
        for line in text.split(separator: "\n").reversed() where line.contains("Updated to new configuration") {
            guard let a = line.range(of: "config=\""), let b = line.range(of: "}\"", options: .backwards), a.upperBound < b.lowerBound else { continue }
            let quoted = "[\"" + line[a.upperBound...b.lowerBound] + "\"]"
            guard let plain = (try? JSONSerialization.jsonObject(with: Data(quoted.utf8)) as? [String])?.first else { continue }
            return json(Data(plain.utf8))
        }
        return .absent
    }

    private static func made(_ items: [[String: String]]) -> Ingress {
        var out: [Rule] = []
        for i in items {
            guard let service = i["service"], !service.isEmpty else { return .broken }
            let host = i["hostname"].flatMap { $0.isEmpty || $0 == "*" ? nil : $0.lowercased() }
            if let host, !isHost(host) { return .broken }
            out.append(Rule(host: host, path: i["path"] ?? "", service: service))
        }
        return .rules(out)
    }

    /// A line without its comment and outer spaces; nil when a quote never closes.
    private static func bare(_ raw: String) -> String? {
        var quote: Character?, out = "", last: Character = " ", skip = false
        for c in raw {
            if skip { skip = false; out.append(c); last = c; continue }
            if let q = quote { if q == "\"", c == "\\" { skip = true } else if c == q { quote = nil } }
            else if c == "#", last == " " || last == "\t" { break }
            else if c == "\"" || c == "'", " \t:{,-[".contains(last) { quote = c }   // an apostrophe inside a word is text
            out.append(c); last = c
        }
        return quote == nil ? out.trimmingCharacters(in: .whitespaces) : nil
    }

    private static func pair(_ s: String) -> (String, String)? {
        guard let colon = s.range(of: #":(\s|$)"#, options: .regularExpression) else { return nil }
        guard let k = unquoted(String(s[..<colon.lowerBound])), !k.isEmpty,
              let v = unquoted(String(s[colon.upperBound...])) else { return nil }
        return (k, v)
    }

    private static func unquoted(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let q = t.first, q == "\"" || q == "'" else { return t }
        guard t.count >= 2, t.last == q else { return nil }
        let inner = String(t.dropFirst().dropLast())
        return q == "'" ? inner.replacingOccurrences(of: "''", with: "'")
            : inner.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func flowMap(_ s: String) -> [String: String]? {
        guard s.hasSuffix("}"), !s.dropFirst().contains("{") else { return nil }
        var out: [String: String] = [:]
        for part in s.dropFirst().dropLast().split(separator: ",") {
            guard let (k, v) = pair(part.trimmingCharacters(in: .whitespaces)) else { return nil }
            out[k] = v
        }
        return out
    }
}

/// The parts of a cloudflared command line that say where its rules are. The token's value is skipped, not kept.
struct TunnelArgs: Equatable {
    var config: String?
    var url: String?
    var token = false

    init(_ words: [String]) {
        var i = 0
        func value(_ name: String) -> String? {
            let w = words[i]
            if w.hasPrefix("--\(name)=") { return String(w.dropFirst(name.count + 3)) }
            guard w == "--\(name)" || w == "-\(name)", i + 1 < words.count else { return nil }
            i += 1
            return words[i]
        }
        while i < words.count {
            if value("token") != nil || value("token-file") != nil { token = true }
            else if let v = value("url") { url = v }
            else if let v = value("config") {
                var path = v   // `ps` prints a path with spaces unquoted: go on to the end of the file name
                while !Self.isYAML(path), i + 1 < words.count, !words[i + 1].hasPrefix("-") { i += 1; path += " " + words[i] }
                config = Self.isYAML(path) ? path : v
            }
            i += 1
        }
    }

    static func isYAML(_ p: String) -> Bool { p.hasSuffix(".yml") || p.hasSuffix(".yaml") }

    /// A command line as it may be shown: without the value of a token.
    static func redacted(_ command: String) -> String {
        command.replacingOccurrences(of: #"(--?(?:token|authtoken|auth-token|token-file))([ =])\S+"#, with: "$1$2…", options: .regularExpression)
    }
}

/// A running container, as far as finding what is behind a tunnel needs it.
struct ContainerBox: Equatable {
    var id = "", name = "", image = "", path = "", project = "", started = ""
    var nets: [String: Set<String>] = [:]      // network → the names this container answers to there
    var published: [Int] = []                  // ports on this Mac

    var isCloudflared: Bool { tool == "cloudflared" }
    var isNgrok: Bool { tool == "ngrok" }
    private var tool: String {
        let program = path.split(separator: "/").last.map(String.init) ?? ""
        if ["cloudflared", "ngrok"].contains(program) { return program }
        let repo = image.split(separator: "@").first?.split(separator: "/").last?.split(separator: ":").first.map(String.init) ?? ""
        return repo
    }

    /// What `docker inspect` is asked for: no environment, no command line.
    static let format = #"{"id":{{json .Id}},"name":{{json .Name}},"image":{{json .Config.Image}},"path":{{json .Path}},"started":{{json .State.StartedAt}},"nets":{{json .NetworkSettings.Networks}},"ports":{{json .NetworkSettings.Ports}},"project":{{json (index .Config.Labels "com.docker.compose.project")}}}"#

    static func list(_ text: String) -> [ContainerBox] {
        text.split(separator: "\n").compactMap { line in
            guard let j = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let id = j["id"] as? String else { return nil }
            var b = ContainerBox(id: id, image: j["image"] as? String ?? "", path: j["path"] as? String ?? "",
                        project: j["project"] as? String ?? "", started: j["started"] as? String ?? "")
            b.name = (j["name"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            for (net, v) in j["nets"] as? [String: [String: Any]] ?? [:] {
                b.nets[net] = Set([b.name] + (v["Aliases"] as? [String] ?? []) + (v["DNSNames"] as? [String] ?? []))
            }
            for case let hosts as [[String: Any]] in (j["ports"] as? [String: Any] ?? [:]).values {
                b.published += hosts.compactMap { ($0["HostPort"] as? String).flatMap(Int.init) }
            }
            b.published = Array(Set(b.published)).sorted()
            return b
        }
    }

    /// Fills in what is behind `way.service`, seen from this container.
    func resolve(_ way: WayIn, among boxes: [ContainerBox]) -> WayIn {
        var w = way
        guard let (host, port) = Exposure.endpoint(way.service) else { return w }
        if host == "host.docker.internal" || nets["host"] != nil && Exposure.isLoopback(host) { w.port = port }
        else if Exposure.isLoopback(host) { w.backend = name }
        else { w.backend = boxes.first { b in nets.keys.contains { b.nets[$0]?.contains(host) == true } }?.name }
        return w
    }
}

struct Mount: Equatable {
    var from: String, to: String

    /// The file on this Mac that a container sees at `path`: the closest mount wins.
    static func host(of path: String, in mounts: [Mount]) -> String? {
        let hit = mounts.filter { path == $0.to || path.hasPrefix($0.to.hasSuffix("/") ? $0.to : $0.to + "/") }.max { $0.to.count < $1.to.count }
        guard let hit else { return nil }
        let from = hit.from.hasPrefix("/host_mnt/") ? String(hit.from.dropFirst("/host_mnt".count)) : hit.from
        return from + path.dropFirst(hit.to.count)
    }
}

enum Exposure {
    static func isLoopback(_ h: String) -> Bool { h == "localhost" || h.hasPrefix("127.") || h == "::1" || h == "0.0.0.0" }

    /// Host and port of "http://localhost:3000/x", "tcp://db:5432", "127.0.0.1:8080" or ngrok's bare "8080".
    static func endpoint(_ service: String) -> (host: String, port: Int)? {
        if let p = Int(service) { return ("localhost", p) }
        guard let c = URLComponents(string: service.contains("://") ? service : "tcp://\(service)"), let h = c.host, !h.isEmpty else { return nil }
        let port = c.port ?? ["http": 80, "https": 443, "ssh": 22, "rdp": 3389][c.scheme ?? ""]
        return port.map { (h.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased(), $0) }
    }

    /// The rules as ways in. A tunnel whose only real rule has no hostname still answers for some address.
    static func ways(_ rules: [Ingress.Rule], like base: WayIn) -> [WayIn] {
        let real = rules.filter { !$0.answersItself }, named = real.filter { $0.host != nil }
        return (named.isEmpty ? Array(real.prefix(1)) : named).map {
            var w = base; w.host = $0.host; w.path = $0.path; w.service = $0.service; return w
        }
    }

    /// The address a quick tunnel was given, from its log.
    static func quickHost(_ log: String) -> String? {
        var last: String?, from = log.startIndex
        while let r = log.range(of: #"https://[a-z0-9-]+\.trycloudflare\.com"#, options: .regularExpression, range: from..<log.endIndex) {
            let host = String(log[r].dropFirst(8))
            if host != "api.trycloudflare.com" { last = host }
            from = r.upperBound
        }
        return last
    }

    /// `tailscale serve status --json`: funnel is the internet, the rest only the user's own Tailscale devices.
    static func tailscale(_ data: Data) -> [WayIn] {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let parts = [top] + ((top["Foreground"] as? [String: [String: Any]]).map { Array($0.values) } ?? [])
        var out: [WayIn] = []
        func shown(_ hp: String) -> String { hp.hasSuffix(":443") ? String(hp.dropLast(4)) : hp }
        for p in parts {
            let funnel = p["AllowFunnel"] as? [String: Bool] ?? [:]
            let web = p["Web"] as? [String: [String: Any]] ?? [:]
            for (hp, v) in web {
                for (path, h) in v["Handlers"] as? [String: [String: Any]] ?? [:] {
                    let to = h["Proxy"] as? String ?? h["Path"] as? String ?? ""
                    out.append(onMac(WayIn(via: .tailscale, host: shown(hp), path: path == "/" ? "" : path, service: to, through: "Tailscale", net: funnel[hp] == true)))
                }
            }
            for (port, v) in p["TCP"] as? [String: [String: Any]] ?? [:] {
                guard let to = v["TCPForward"] as? String else { continue }
                let hp = funnel.first { $0.value && $0.key.hasSuffix(":\(port)") }?.key
                out.append(onMac(WayIn(via: .tailscale, host: hp ?? (v["TerminateTLS"] as? String).map { "\($0):\(port)" }, service: to, through: "Tailscale", net: hp != nil)))
            }
        }
        return out.sorted { $0.id < $1.id }
    }

    /// ngrok's own local page: /api/tunnels.
    static func ngrok(_ data: Data) -> [WayIn] {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return (top["tunnels"] as? [[String: Any]] ?? []).compactMap { t in
            guard let c = (t["public_url"] as? String).flatMap({ URLComponents(string: $0) }), let h = c.host else { return nil }
            return onMac(WayIn(via: .ngrok, host: c.port.map { "\(h):\($0)" } ?? h, service: (t["config"] as? [String: Any])?["addr"] as? String ?? "", through: "ngrok"))
        }
    }

    /// The same, for something that runs on this Mac itself: a loopback target is one of its ports.
    static func onMac(_ way: WayIn) -> WayIn {
        var w = way
        if let (h, p) = endpoint(way.service), isLoopback(h) { w.port = p }
        return w
    }

    /// Two connectors of one tunnel give the same addresses: once is enough. Known addresses first.
    static func tidy(_ ways: [WayIn]) -> [WayIn] {
        var seen = Set<String>()
        let once = ways.filter { w in w.host == nil || seen.insert("\(w.host!)|\(w.path)|\(w.net)").inserted }
        return once.filter { $0.host != nil } + once.filter { $0.host == nil }
    }
}
