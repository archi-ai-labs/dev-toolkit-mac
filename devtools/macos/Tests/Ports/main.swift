import Foundation

// Tests for the open-ports advice (Tools/PortAdvice.swift): pure rules, no live system.

var failures = 0, checks = 0
Lang.override = .vi   // the assertions below are the Vietnamese text; English is covered at the end
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

func facts(port: Int = 3000, name: String = "node", local: Bool = true, system: Bool = false, dev: Bool = true,
           service: String? = nil, orphan: Bool = false, cwdMissing: Bool = false, uptime: Int? = 600,
           connections: Int = 0, app: String? = nil) -> PortFacts {
    PortFacts(port: port, name: name, local: local, system: system, dev: dev, service: service, orphan: orphan,
              cwdMissing: cwdMissing, uptime: uptime, connections: connections, app: app)
}
let day = PortAdvice.day

check(PortAdvice.seconds(fromElapsed: "15:06") == 906, "mm:ss")
check(PortAdvice.seconds(fromElapsed: "04:05:06") == 4 * 3600 + 5 * 60 + 6, "hh:mm:ss")
check(PortAdvice.seconds(fromElapsed: "01-23:26:49") == day + 23 * 3600 + 26 * 60 + 49, "dd-hh:mm:ss")
check(PortAdvice.seconds(fromElapsed: "x") == nil && PortAdvice.seconds(fromElapsed: "") == nil, "garbage")
check(PortAdvice.duration(2 * day + 3 * 3600) == "2 ngày 3 giờ", "duration days")
check(PortAdvice.duration(720) == "12 phút" && PortAdvice.duration(40) == "40 giây", "duration short")

// NOW-like row: a launchd agent running node on 127.0.0.1:4400, idle and old → never "close".
let now = PortAdvice.assess(facts(port: 4400, service: "io.github.archi-ai-labs.now-dash", orphan: false, uptime: 10 * day))
check(now.level == .keep, "launchd service kept: \(now)")
check(now.ifStopped.contains("launchd sẽ bật lại"), "says launchd restarts it")
let exposedService = PortAdvice.assess(facts(port: 4400, local: false, service: "x.y", uptime: 10 * day))
check(exposedService.level == .review, "LAN service only reviewed, never close")

// macOS parts.
let airplay = PortAdvice.assess(facts(port: 7000, name: "ControlCenter", local: false, system: true, dev: false))
check(airplay.level == .review && !airplay.stoppable && airplay.ifStopped.contains("Bộ thu AirPlay"), "AirPlay: how to turn off")
check(PortAdvice.assess(facts(port: 49200, name: "rapportd", system: true, dev: false)).level == .keep, "system kept")

// Apps.
check(PortAdvice.assess(facts(port: 51000, name: "Cursor Helper", dev: false, app: "Cursor")).level == .keep, "app on high port kept")
check(PortAdvice.assess(facts(port: 5433, local: false, dev: false, app: "Docker")).level == .review, "app open to LAN reviewed")

// Dev servers.
check(PortAdvice.assess(facts(uptime: 600)).level == .keep, "fresh idle dev server kept")
check(PortAdvice.assess(facts(uptime: 5 * day, connections: 2)).level == .keep, "old but used: kept")
check(PortAdvice.assess(facts(uptime: 2 * day)).level == .review, "idle for 2 days: review")
check(PortAdvice.assess(facts(uptime: 30 * day)).level == .review, "old and idle right now is not enough to close")
check(PortAdvice.assess(facts(orphan: true, uptime: 2 * day)).level == .close, "orphan idle a day: close")
check(PortAdvice.assess(facts(orphan: true, uptime: 600)).level == .review, "fresh orphan: review")
check(PortAdvice.assess(facts(cwdMissing: true, uptime: 60, connections: 3)).level == .close, "deleted folder: close")
let lanDev = PortAdvice.assess(facts(port: 3100, local: false, uptime: 2 * day, connections: 1))
check(lanDev.level == .review && lanDev.reasons.contains { $0.hasPrefix("Mở ra cả mạng") }, "LAN dev server reviewed with reason")
check(PortAdvice.assess(facts(uptime: nil)).level == .keep, "unknown age: no guess")
check(PortAdvice.assess(facts(uptime: 4 * day)).reasons.contains("Không có kết nối nào lúc này."), "idle is stated")

// English text.
Lang.override = .en
check(PortAdvice.duration(2 * day + 3 * 3600) == "2 days 3 h" && PortAdvice.duration(720) == "12 min" && PortAdvice.duration(40) == "40 s", "English duration")
check(PortAdvice.assess(facts(uptime: nil)).reasons.contains("No connections right now."), "English reasons")
check(PortAdvice.assess(facts(port: 4400, service: "x.y", uptime: 10 * day)).ifStopped.contains("launchd will start it again"), "English ifStopped")
Lang.override = .vi

// MARK: Whose port it is (Tools/PortGroup.swift). Made-up projects.

func owner(_ port: Int, _ name: String, _ command: String = "", cwd: String = "/", system: Bool = false, service: String? = nil,
           app: String? = nil, own: String? = nil, repo: String? = nil) -> PortOwner.Facts {
    .init(port: port, name: name, command: command, cwd: cwd, home: "/Users/me", system: system, service: service, app: app, ownApp: own, repo: repo)
}
let owners = PortOwner.list([
    owner(3000, "node", cwd: "/Users/me/code/web-app", app: "Claude Code", repo: "web-app"),         // 0 a dev server a session started
    owner(51000, "workerd", cwd: "/Users/me/code/web-app", app: "Claude Code", repo: "web-app"),     // 1 its helper
    owner(49208, "claude", cwd: "/Users/me/code/web-app", app: "Claude", repo: "web-app"),           // 2 a session in the same folder
    owner(52000, "node", cwd: "/Users/me/code/shop", app: "Claude Code", repo: "shop"),              // 3 a session's own helper
    owner(52001, "node", cwd: "/Users/me/code/blog", app: "Terminal", repo: "blog"),                 // 4 a server on a random port
    owner(5433, "com.docker.backend", cwd: "/Users/me/Library/Containers/x", own: "Docker"),         // 5
    owner(49160, "rapportd", system: true),                                                          // 6
    owner(4400, "now-server", cwd: "/Users/me/code/kit/now", service: "io.example.now-dash", repo: "kit"),   // 7
    owner(11434, "ollama", own: "Ollama"), owner(62181, "llama-server", own: "Ollama"),              // 8, 9
    owner(5432, "postgres", cwd: "/opt/homebrew/var/postgresql"),                                    // 10
    owner(44950, "Figma Helper", own: "Figma"),                                                      // 11
    owner(8000, "python3", cwd: "/Users/me/scripts"),                                                // 12 no repository: the folder names it
    owner(8123, "python3.11", "omlx-server", service: "io.example.omlx"),                                 // 13 oMLX runs as Python
    owner(8001, "python3.11", "/opt/homebrew/bin/omlx-server --port 8001"),                          // 14
    owner(8002, "python3", "python3 -m http.server --directory notes-omlx-server", cwd: "/Users/me/scripts"),   // 15 only mentions it
])
check(owners[0] == .init(kind: .dev, name: "web-app") && owners[1] == owners[0], "helper port joins its server: \(owners[1])")
check(owners[2].kind == .claude && owners[3].kind == .claude, "a session's ports are Claude's")
check(owners[4] == .init(kind: .dev, name: "blog"), "a random port someone started is a server")
check(owners[5].kind == .docker && owners[6].kind == .macos && owners[7] == .init(kind: .buddy, name: "Dev Buddy"), "Docker, macOS, Dev Buddy")
check(owners[8] == owners[9] && owners[8].kind == .ai && owners[10] == .init(kind: .db, name: "PostgreSQL"), "AI and database")
check(owners[13] == .init(kind: .ai, name: "oMLX") && owners[14] == owners[13] && owners[15].kind == .dev, "oMLX beside Ollama: \(owners[13...15])")
check(owners[11] == .init(kind: .app, name: "Figma") && owners[12] == .init(kind: .dev, name: "scripts"), "app, folder without a repository")
let many = PortOwner.list((0..<49).map { owner(49200 + $0, "claude", cwd: "/Users/me/code/p\($0)") })
check(Set(many.map(\.name)).count == 1, "49 sessions are one line")

// MARK: Which hostnames a tunnel serves (Tools/Exposure.swift)

typealias Rule = Ingress.Rule
check(Ingress.yaml("""
tunnel: 6ff42ae2-0000-0000-0000-000000000000
credentials-file: /run/secrets/tunnel.json   # never opened
ingress:
  # the site
  - hostname: "app.example.com"
    service: http://gateway:8750   # the gateway
    originRequest:
      httpHostHeader: inner.example.com
      access:
        audTag:
          - abc
  - service: 'https://api:9000'
    path: /v1/.*
    hostname: 'API.example.com'

  - hostname: "*.preview.example.com"
    service: http://localhost:3000
  - service: http_status:404
warp-routing:
  enabled: true
""") == .rules([Rule(host: "app.example.com", service: "http://gateway:8750"), Rule(host: "api.example.com", path: "/v1/.*", service: "https://api:9000"),
                Rule(host: "*.preview.example.com", service: "http://localhost:3000"), Rule(host: nil, service: "http_status:404")]), "quotes, order, wildcard, catch-all, nested settings")
check(Ingress.yaml("ingress:\n- hostname: app.example.com\n  service: http://web:80\n- service: http_status:404\n") ==
      .rules([Rule(host: "app.example.com", service: "http://web:80"), Rule(host: nil, service: "http_status:404")]), "list at the margin")
check(Ingress.yaml("ingress:\r\n  - {hostname: app.example.com, service: \"http://web:80\"}\r\n") == .rules([Rule(host: "app.example.com", service: "http://web:80")]), "one-line item, CRLF")
check(Ingress.yaml("ingress:\n  -\n    hostname: app.example.com\n    service: http://web:80\n") == .rules([Rule(host: "app.example.com", service: "http://web:80")]), "dash alone")
check(Ingress.yaml("tunnel: x\nwarp-routing:\n  enabled: true\n") == .absent && Ingress.yaml("") == .absent, "no ingress")
for (bad, why) in [("ingress:\n  - hostname: \"app.example.com\n    service: http://web:80\n", "open quote"), ("ingress:\n  - hostname app.example.com\n", "no colon"),
                   ("ingress:\n\t- hostname: a.example.com\n", "tab"), ("ingress:\n  - hostname: app.example.com\n", "no service"), ("ingress: nonsense\n", "not a list"),
                   ("ingress:\n  - hostname: <script>\n    service: http://web:80\n", "not a hostname"), ("ingress:\n    hostname: a.example.com\n", "no dash"),
                   ("ingress:\n  - hostname: a.example.com\n   service: http://web:80\n", "crooked indent")] {
    check(Ingress.yaml(bad) == .broken, "broken: \(why) → \(Ingress.yaml(bad))")
}
let base = WayIn(via: .cloudflare, through: "tunnel-1", docker: true)
check(Exposure.ways([Rule(host: nil, service: "http_status:404")], like: base).isEmpty, "only a 404: nothing is open")
let bareRule = Exposure.ways([Rule(host: nil, service: "http://web:80")], like: base)
check(bareRule.count == 1 && bareRule[0].host == nil && bareRule[0].target == "web:80", "a target without a hostname: address unknown")

// Rules kept at Cloudflare, as cloudflared reports them.
let config = #"{"version":3,"config":{"ingress":[{"hostname":"app.example.com","originRequest":{},"service":"http://localhost:3000"},{"service":"http_status:404"}],"warp-routing":{"enabled":false}}}"#
let kept = Ingress.rules([Rule(host: "app.example.com", service: "http://localhost:3000"), Rule(host: nil, service: "http_status:404")])
check(Ingress.json(Data(config.utf8)) == kept && Ingress.json(Data("{}".utf8)) == .absent && Ingress.json(Data("no".utf8)) == .broken, "metrics JSON")
let logText = #"2026-12-23T10:00:00Z INF Updated to new configuration config="{\"ingress\":[{\"hostname\":\"old.example.com\",\"service\":\"http://a:1\"}]}" version=1"# + "\n"
    + #"2026-12-23T11:00:00Z INF Updated to new configuration config="{\"ingress\":[{\"hostname\":\"app.example.com\",\"service\":\"http://localhost:3000\"},{\"service\":\"http_status:404\"}]}" version=2"# + "\n2026-12-23T11:00:01Z INF Registered tunnel connection\n"
check(Ingress.log(logText) == kept && Ingress.log("nothing here") == .absent, "log: the newest rules win: \(Ingress.log(logText))")
check(Exposure.quickHost("see https://api.trycloudflare.com\n|  https://quiet-river-demo.trycloudflare.com  |") == "quiet-river-demo.trycloudflare.com", "quick tunnel address")

// The command line: where the config is, never the token.
let words = TunnelArgs(["tunnel", "--config", "/Users/me/My", "Files/config.yml", "run", "home"])
check(words.config == "/Users/me/My Files/config.yml" && !words.token, "a path with spaces from ps")
check(TunnelArgs(["tunnel", "run", "--token", "SECRET"]).token && !"\(TunnelArgs(["tunnel", "run", "--token", "SECRET", "--token=SECRET"]))".contains("SECRET"), "token dropped")
check(TunnelArgs(["tunnel", "--url=http://localhost:3000"]).url == "http://localhost:3000", "quick url")
check(TunnelArgs.redacted("cloudflared tunnel run --token abc --metrics x") == "cloudflared tunnel run --token … --metrics x" && !TunnelArgs.redacted("x --token=abc").contains("abc"), "shown without its token")

// Docker: which container is behind it.
let inspect = """
{"id":"a1","name":"/shop-tunnel-1","image":"cloudflare/cloudflared:2026.12.2","path":"cloudflared","started":"2026-12-23T10:00:00Z","nets":{"shop_out":{"Aliases":["tunnel"]},"shop_in":{"Aliases":null}},"ports":{},"project":"shop"}
{"id":"b2","name":"/shop-gateway-1","image":"shop","path":"node","started":"","nets":{"shop_in":{"Aliases":["gateway"],"DNSNames":["shop-gateway-1","gateway"]}},"ports":{"8750/tcp":null},"project":"shop"}
{"id":"c3","name":"/blog-gateway-1","image":"registry.example.com:5000/ngrok/ngrok@sha256:00","path":"/entrypoint.sh","started":"","nets":{"blog":{"Aliases":["gateway"]}},"ports":{"5432/tcp":[{"HostIp":"127.0.0.1","HostPort":"5433"},{"HostIp":"::1","HostPort":"5433"}]},"project":null}
garbage
"""
let boxes = ContainerBox.list(inspect)
check(boxes.count == 3 && boxes[0].isCloudflared && !boxes[1].isCloudflared && boxes[2].isNgrok && boxes[2].published == [5433], "containers read")
func behind(_ service: String) -> WayIn { var w = base; w.service = service; return boxes[0].resolve(w, among: boxes) }
check(behind("http://gateway:8750").backend == "shop-gateway-1", "the gateway on the shared network, not the other project's")
check(behind("http://host.docker.internal:3000").port == 3000 && behind("http://localhost:80").backend == "shop-tunnel-1" && behind("http://nowhere:1").backend == nil, "host, itself, unknown")
check(Mount.host(of: "/etc/cloudflared/config.yml", in: [Mount(from: "/a", to: "/etc"), Mount(from: "/Users/me/shop/tunnel.yml", to: "/etc/cloudflared/config.yml")]) == "/Users/me/shop/tunnel.yml", "file mount")
check(Mount.host(of: "/etc/cloudflared/config.yml", in: [Mount(from: "/host_mnt/Users/me/cf", to: "/etc/cloudflared")]) == "/Users/me/cf/config.yml" && Mount.host(of: "/etcx/a.yml", in: [Mount(from: "/a", to: "/etc")]) == nil, "folder mount")
check(!ContainerBox.format.contains("Env") && !ContainerBox.format.contains("Args"), "no environment, no arguments asked for")

// Tailscale and ngrok.
let serve = Exposure.tailscale(Data(#"{"TCP":{"443":{"HTTPS":true},"8443":{"HTTPS":true},"5432":{"TCPForward":"127.0.0.1:5432"}},"Web":{"mac.tail0000.ts.net:443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:3000"}}},"mac.tail0000.ts.net:8443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:8080"}}}},"AllowFunnel":{"mac.tail0000.ts.net:443":true}}"#.utf8))
check(serve.count == 3 && serve.first { $0.net }?.host == "mac.tail0000.ts.net" && serve.first { $0.net }?.port == 3000, "funnel is public: \(serve)")
check(serve.filter { !$0.net }.count == 2 && Exposure.tailscale(Data("{}".utf8)).isEmpty, "serve is not")
let grok = Exposure.ngrok(Data(#"{"tunnels":[{"public_url":"https://demo.ngrok.example.com","config":{"addr":"http://localhost:8080"}},{"public_url":"tcp://0.tcp.example.com:12345","config":{"addr":"localhost:22"}}]}"#.utf8))
check(grok.map(\.host) == ["demo.ngrok.example.com", "0.tcp.example.com:12345"] && grok[0].port == 8080, "ngrok")

var known = base; known.host = "app.example.com"
check(Exposure.tidy([base, known, known]).map(\.host) == ["app.example.com", nil], "replicas once, known first")
var wild = base; wild.host = "*.example.com"
check(known.url?.absoluteString == "https://app.example.com" && wild.url == nil && base.url == nil, "what can be opened")

print(failures == 0 ? "OK — \(checks) port checks passed" : "\(failures)/\(checks) port checks FAILED")
exit(failures == 0 ? 0 : 1)
