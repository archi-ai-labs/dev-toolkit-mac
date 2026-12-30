import AppKit
import CryptoKit
import Foundation

// Share one local port on the internet through Cloudflare's cloudflared, the idea of local-deploy-kit without Docker.
// Two kinds:
//   quick  `cloudflared tunnel --url http://localhost:PORT`: no account, a random https://….trycloudflare.com address
//          that lives as long as the process.
//   named  `cloudflared tunnel run` with the user's tunnel token: a fixed hostname; which local port it reaches is
//          set in the Cloudflare dashboard, so the app only starts and stops it.
// cloudflared is not shipped: it is downloaded on the first use from Cloudflare's GitHub release, pinned by SHA-256,
// into ~/.now-dashboard/tunnel. One tunnel at a time, stopped when Dev Buddy quits. Every start asks first, in a
// macOS alert raised here, so a page cannot open the Mac to the internet on its own.
//
// Cloudflare prints a quick tunnel's address within seconds, but the name can stay out of DNS for many minutes
// (github.com/cloudflare/cloudflared/issues/1835). So the address is kept back (stage `opening`) until LinkCheck has
// seen the link answer.

/// Does a quick tunnel's link open yet? The decisions are here, without network; LinkProbe asks.
enum LinkCheck {
    /// What DNS over HTTPS says about the name. `unreachable`: no resolver answered, which says nothing about the name.
    enum DNS: Equatable { case record(String), none, unreachable }

    /// The first IPv4 address in a `application/dns-json` answer. nil: not such an answer.
    static func dns(_ data: Data) -> DNS? {
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let status = j["Status"] as? Int else { return nil }
        guard status == 0 || status == 3 else { return nil }   // 3 is NXDOMAIN; anything else is the resolver's own trouble
        let a = (j["Answer"] as? [[String: Any]] ?? []).first { $0["type"] as? Int == 1 }?["data"] as? String
        return a.map { .record($0) } ?? DNS.none
    }

    /// `edge` is the HTTP status of the link itself, nil when nothing answered. 530 is Cloudflare saying it has no
    /// tunnel for the name; any other status came through the tunnel, also a 404 or 500 of the user's own server.
    static func opens(_ dns: DNS, edge: Int?) -> Bool {
        guard dns != .none, let edge else { return false }
        return (100...599).contains(edge) && edge != 530
    }

    /// Seconds until the next look: often at first, gently later.
    static func pause(waited: TimeInterval) -> TimeInterval { waited < 120 ? 5 : waited < slowAfter ? 15 : 30 }

    /// Waited this long since the address came, or since the user chose to keep waiting: time to offer another way.
    static let slowAfter: TimeInterval = 15 * 60
    static func isSlow(waited: TimeInterval) -> Bool { waited >= slowAfter }
}

/// Asks for LinkCheck. Never through this Mac's own resolver while DNS over HTTPS works: a lookup that comes too early
/// would leave "no such name" in its cache, and the link would stay dead here after it opened for everyone else.
enum LinkProbe {
    static func dns(_ host: String) async -> LinkCheck.DNS {
        for resolver in ["https://cloudflare-dns.com/dns-query", "https://dns.google/resolve"] {
            var r = URLRequest(url: URL(string: "\(resolver)?name=\(host)&type=A")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            r.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            if let (data, _) = try? await URLSession.shared.data(for: r), let answer = LinkCheck.dns(data) { return answer }
            if Task.isCancelled { break }
        }
        return .unreachable
    }

    /// curl rather than URLSession, which cannot be told the IP. Only when no DNS over HTTPS resolver could be reached
    /// is the name left to this Mac's resolver.
    static func edgeArguments(_ host: String, _ dns: LinkCheck.DNS) -> [String] {
        var a = ["-q", "-s", "-o", "/dev/null", "-w", "%{http_code}", "--max-time", "10"]
        if case .record(let ip) = dns { a += ["--resolve", "\(host):443:\(ip)"] }
        return a + ["https://\(host)/"]
    }

    static func edge(_ host: String, _ dns: LinkCheck.DNS) async -> Int? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = edgeArguments(host, dns)
        p.environment = [:]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                p.terminationHandler = { _ in
                    c.resume(returning: Int(String(decoding: out.fileHandleForReading.availableData, as: UTF8.self)).flatMap { $0 == 0 ? nil : $0 })
                }
                do { try p.run() } catch { p.terminationHandler = nil; c.resume(returning: nil) }
            }
        } onCancel: { if p.isRunning { p.terminate() } }
    }
}

/// What cloudflared's log says about its connections, read a whole line at a time: a read can end in the middle of one.
/// Pure. Written against cloudflared 2026.12.2 (supervisor/tunnel.go, supervisor.go, connection_exit.go), where
///   "Registered tunnel connection"               a connection is up; `connIndex` says which (a quick tunnel has only 0)
///   "Retrying connection in up to …" and errors  it is down, and cloudflared tries again by itself
///   "Register tunnel error from server side"     Cloudflare answered no. When the answer is "Unauthorized", cloudflared
///                                                tries again for as long as it runs, so its own exit never comes.
/// Only the message counts, never the fields after it: they can carry a visitor's URL.
struct TunnelLog {
    enum News: Equatable { case address(String), connected, lost, refused }

    private var partial = ""
    private var active: Set<Int> = []
    private(set) var refusals = 0
    private var firstRefusal: Date?, lastRefusal: Date?
    private var recent: [String] = [], atLoss: [String] = []

    /// How long Cloudflare has kept saying no, with no connection in between. Between two answers, so a Mac that slept
    /// or was offline since the last one does not count.
    var refusedFor: TimeInterval { firstRefusal.flatMap { a in lastRefusal.map { $0.timeIntervalSince(a) } } ?? 0 }

    /// A quick tunnel's link is not coming back. Our own limit, not Cloudflare's: a no can also be short, while new
    /// credentials spread.
    var linkIsGone: Bool { refusals >= 5 && refusedFor >= 5 * 60 }
    /// The token of a named tunnel is really refused, again and again.
    var tokenIsRefused: Bool { refusals >= 3 && refusedFor >= 10 }

    mutating func take(_ chunk: String, now: Date) -> [News] {
        var lines = (partial + chunk).components(separatedBy: "\n")
        partial = String(lines.removeLast().suffix(4096))
        return lines.flatMap { line(String($0.prefix(4096)), now) }
    }

    private static let losses = ["Retrying connection in up to", "Connection terminated", "Register tunnel error from server side", "Serve tunnel error",
                                 "Unable to establish connection", "Failed to dial a quic connection", "Lost connection with the edge", "Unregistered tunnel connection"]

    private mutating func line(_ line: String, _ now: Date) -> [News] {
        guard !line.isEmpty else { return [] }
        if line.range(of: #" INF (\||\+-|precheck )"#, options: .regularExpression) == nil { recent = (recent + [line]).suffix(25) }   // not its start-up tables
        guard let level = line.range(of: #"^\S+ (DBG|INF|WRN|ERR|FTL) "#, options: .regularExpression) else { return [] }
        let said = line[level.upperBound...]
        // The address stands alone in a box drawn with bars; elsewhere a URL is Cloudflare's API or a visitor's request.
        if let r = said.range(of: #"^\| +https://[a-z0-9-]+\.trycloudflare\.com +\|"#, options: .regularExpression) {
            return [.address(said[r].trimmingCharacters(in: CharacterSet(charactersIn: "| ")))]
        }
        let index = said.range(of: #" connIndex=\d+"#, options: [.regularExpression, .backwards]).flatMap { Int(said[$0].dropFirst(11)) } ?? 0
        if said.hasPrefix("Registered tunnel connection") {
            active.insert(index)
            refusals = 0; firstRefusal = nil; lastRefusal = nil
            return [.connected]
        }
        if said.hasPrefix("Account region changed") { active = [] }
        else if Self.losses.contains(where: said.hasPrefix) { active.remove(index) }
        else { return [] }
        guard active.isEmpty else { return [] }
        guard said.hasPrefix("Register tunnel error from server side"),
              said.range(of: #" error="?(Unauthorized|Invalid tunnel secret)"#, options: .regularExpression) != nil else { return [.lost] }
        refusals += 1; lastRefusal = now
        if firstRefusal == nil { firstRefusal = now }
        return [.lost, .refused]
    }

    // MARK: The record of how sharing ended

    /// Keep the lines that led to the loss: a long wait would push them out.
    mutating func markLoss() { atLoss = recent }

    /// The last lines, without what may be private: visitors' paths, and anything long enough to be a token.
    func record(_ why: String, at: Date, secret: String? = nil) -> String {
        let before = atLoss.isEmpty || atLoss == recent ? [] : ["-- when the connection was lost"] + atLoss + ["-- at the end"]
        return (["=== \(at.ISO8601Format()) \(why)"] + (before + recent).map { Self.plain($0, secret: secret) }).joined(separator: "\n") + "\n"
    }

    static func plain(_ line: String, secret: String? = nil) -> String {
        var s = line
        if let secret, !secret.isEmpty { s = s.replacingOccurrences(of: secret, with: "…") }
        s = s.replacingOccurrences(of: #"(https?://[^\s"/\\?#]+)[/?#][^\s"\\]*"#, with: "$1/…", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?=[+/_-]*[A-Za-z0-9])[A-Za-z0-9+/_-]{40,}=*"#, with: "…", options: .regularExpression)
        return String(s.prefix(400))
    }

    /// The last three endings are kept, newest last.
    static func append(_ record: String, to old: String) -> String {
        let kept = old.components(separatedBy: "\n=== ").enumerated().map { $0.offset == 0 ? $0.element : "=== " + $0.element }
            .map { $0.trimmingCharacters(in: .newlines) }.filter { !$0.isEmpty }.suffix(2)
        return kept.map { $0 + "\n" }.joined() + record
    }
}

@MainActor
final class Tunnel {
    static let shared = Tunnel()

    nonisolated static let version = "2026.12.2"
    nonisolated static let url = URL(string: "https://github.com/cloudflare/cloudflared/releases/download/\(version)/cloudflared-darwin-arm64.tgz")!
    nonisolated static let sha256 = "9a01239dc2fbdb1af4b7ea7230db612069ae2e6a2ca4466ee70e18b04b7156e3"
    nonisolated static let size: Int64 = 20_120_113

    enum Kind: String { case quick, named }
    enum Stage: String { case off, installing, starting, opening, up, lost, failed }

    private(set) var stage: Stage = .off
    private(set) var kind: Kind?
    private(set) var port: Int?
    /// Something would stop with the app: a port that is shared, or about to be.
    var isOpen: Bool { port != nil && [.starting, .opening, .up, .lost].contains(stage) }
    private var address: String?
    /// The address, once it opens. Nothing else hands it out.
    var link: String? { stage == .up ? address : nil }
    private(set) var error: String?
    /// When the port became reachable from outside: the tunnel runs, also while its link does not open yet.
    private(set) var since: Date?
    /// The wait that LinkCheck.slowAfter counts: starts over when the user chooses to keep waiting.
    private var patience: Date?
    private var watch: Task<Void, Never>?
    /// A quick tunnel's link just opened, on this port. The user may be elsewhere by then.
    var onOpen: (Int) -> Void = { _ in }
    private(set) var installDone: Int64 = 0
    private var process: Process?
    /// NOW's own port, as the app's settings have it. NOW refuses what comes through a tunnel (now/src/origin.js).
    var ownPort: () -> Int? = { nil }
    /// Tests answer the question here instead of in an alert.
    var asks: ((Kind, Int?) -> Bool)?
    /// And give the network's answers and the time here.
    var askDNS: (String) async -> LinkCheck.DNS = LinkProbe.dns
    var askEdge: (String, LinkCheck.DNS) async -> Int? = LinkProbe.edge
    var pause: (TimeInterval) -> TimeInterval = LinkCheck.pause
    var now: () -> Date = Date.init
    private var log = TunnelLog()
    private var lostSince: Date?
    /// This link has opened before: coming back after a lost connection is not news.
    private var told = false
    private var download: URLSessionDownloadTask?
    private var progress: NSKeyValueObservation?

    nonisolated static var dir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".now-dashboard/tunnel", isDirectory: true)
    }
    nonisolated static var binary: URL { dir.appendingPathComponent("cloudflared") }
    var installed: Bool { FileManager.default.isExecutableFile(atPath: Self.binary.path) && marker() == Self.version }

    // MARK: Named tunnel settings: the token in the Keychain, the hostname (shown only) in UserDefaults

    static let tokenAccount = "cloudflare-tunnel-token"
    static var hostname: String { UserDefaults.standard.string(forKey: "tunnelHostname") ?? "" }
    static var hasToken: Bool { KeyStore.read(account: tokenAccount)?.isEmpty == false }

    /// A token from the Cloudflare dashboard is base64 JSON with the account, tunnel id and secret. Checked for shape
    /// only: Cloudflare says whether it works.
    static func saveNamed(token: String, hostname: String) -> String? {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !t.isEmpty {
            guard t.count >= 40, t.count <= 4096, t.allSatisfy({ $0.isLetter || $0.isNumber || "+/=_-".contains($0) }) else {
                return L("That doesn't look like a tunnel token. Copy it from Cloudflare › Zero Trust › Networks › Tunnels › your tunnel.",
                         "Chuỗi này không giống token của tunnel. Chép nó ở Cloudflare › Zero Trust › Networks › Tunnels › tunnel của bạn.")
            }
            guard KeyStore.save(t, account: tokenAccount) else { return L("The Keychain refused to keep the token.", "Keychain không lưu được token.") }
        }
        guard host.isEmpty || host.range(of: #"^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$"#, options: .regularExpression) != nil else {
            return L("The hostname should look like app.example.com.", "Tên miền phải có dạng app.example.com.")
        }
        UserDefaults.standard.set(host, forKey: "tunnelHostname")
        return nil
    }

    static func forgetNamed() {
        KeyStore.delete(account: tokenAccount)
        UserDefaults.standard.removeObject(forKey: "tunnelHostname")
    }

    // MARK: State for the page

    var json: [String: Any] {
        var j: [String: Any] = [
            "stage": stage.rawValue, "installed": installed, "version": Self.version,
            "downloadBytes": Self.size, "done": installDone,
            "named": ["token": Self.hasToken, "hostname": Self.hostname],
        ]
        if let kind { j["kind"] = kind.rawValue }
        if let port { j["port"] = port }
        if let link { j["address"] = link }
        if let error { j["error"] = error }
        if let since { j["since"] = Int(now().timeIntervalSince(since)) }
        if stage == .opening, let patience { j["slow"] = LinkCheck.isSlow(waited: now().timeIntervalSince(patience)) }
        if stage == .lost {
            if let lostSince { j["lost"] = Int(now().timeIntervalSince(lostSince)) }
            j["gone"] = kind == .quick && log.linkIsGone
        }
        return j
    }

    // MARK: Start and stop

    /// Asks in a macOS alert, then downloads cloudflared if needed and starts. `done` gets nil once it is starting,
    /// or a message (also when the user says no).
    func start(_ kind: Kind, port: Int?, done: @escaping (String?) -> Void) {
        guard process == nil, stage != .installing, stage != .starting else {
            return done(L("A tunnel is already running. Stop it first.", "Đang có một tunnel chạy. Dừng nó trước đã."))
        }
        if kind == .quick { guard let port, (1...65535).contains(port) else { return done(L("No such port.", "Không có cổng này.")) } }
        if kind == .quick, port == ownPort() {
            return done(L("Dev Buddy's own port can't be shared: it only answers programs on this Mac.",
                          "Không chia sẻ được cổng của chính Dev Buddy: cổng này chỉ trả lời chương trình trên máy này."))
        }
        if kind == .named, !Self.hasToken { return done(L("Add your tunnel token first.", "Thêm token của tunnel trước đã.")) }
        guard asks?(kind, port) ?? confirm(kind, port: port) else { return done(L("Not shared.", "Chưa chia sẻ.")) }
        begin(kind, port: port)
        done(nil)
    }

    /// Another link for the same port, for when this one takes too long, lost its connection or has ended. Asks like
    /// any start; the old link goes only after a yes.
    func renew(done: @escaping (String?) -> Void) {
        var replaceable: Bool { kind == .quick && [.opening, .lost, .failed].contains(stage) }
        guard replaceable, let port else { return done(L("Nothing is waiting for a link.", "Không có link nào đang chờ.")) }
        guard asks?(.quick, port) ?? confirm(.quick, port: port) else {
            return done(stage == .failed ? L("Not shared.", "Chưa chia sẻ.") : L("Still waiting for the same link.", "Vẫn đang chờ link cũ."))
        }
        guard replaceable else { return done(L("The link changed while you were asked. Nothing was replaced.", "Link đã thay đổi trong lúc hỏi. Chưa thay link nào.")) }
        stop()
        begin(.quick, port: port)
        done(nil)
    }

    /// The user would rather wait: say nothing about slowness for another while.
    func keepWaiting() { if stage == .opening { patience = now(); changed() } }

    private func begin(_ kind: Kind, port: Int?) {
        self.kind = kind; self.port = kind == .quick ? port : nil
        address = nil; error = nil; since = nil; lostSince = nil; told = false
        if installed { return launch() }
        install { [weak self] problem in
            guard let self else { return }
            if let problem { self.fail(problem) } else { self.launch() }
        }
    }

    func stop() {
        if stage == .lost { keepRecord("stopped by the user, or with the app, while the connection was lost") }
        download?.cancel(); download = nil
        halt()
        stage = .off; kind = nil; port = nil; address = nil; since = nil; lostSince = nil; error = nil
        changed()
    }

    private func halt() {
        endWatch()
        if let p = process, p.isRunning {
            p.terminate()
            let pid = p.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if kill(pid, 0) == 0 { kill(pid, SIGKILL) } }
        }
        process = nil
        try? FileManager.default.removeItem(at: Self.pidFile)
    }

    /// Sharing is over and the user did not ask for it: say so, and keep what cloudflared said last. The kind and port
    /// stay, so the page can offer another link.
    private func end(_ message: String, _ why: String) {
        keepRecord(why)
        halt()
        address = nil
        fail(message)
    }

    nonisolated static var recordFile: URL { dir.appendingPathComponent("last-end.log") }

    /// On this Mac only, readable by this user only.
    private func keepRecord(_ why: String) {
        let old = (try? String(contentsOf: Self.recordFile, encoding: .utf8)) ?? ""
        let text = TunnelLog.append(log.record("\(kind?.rawValue ?? "?") tunnel, \(stage.rawValue): \(why)", at: now(),
                                               secret: kind == .named ? KeyStore.read(account: Self.tokenAccount) : nil), to: old)
        let fd = Darwin.open(Self.recordFile.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return }
        fchmod(fd, 0o600)
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try? h.write(contentsOf: Data(text.utf8))
    }

    /// The dev server sees the address it knows: Vite and others turn away a Host they were not told about.
    nonisolated static func quickArguments(_ port: Int) -> [String] {
        ["tunnel", "--no-autoupdate", "--http-host-header", "localhost:\(port)", "--url", "http://localhost:\(port)"]
    }

    // MARK: Nothing stays open behind the user's back

    nonisolated static var pidFile: URL { dir.appendingPathComponent("pid") }

    /// A cloudflared this app started and could not stop (a crash, Force Quit) keeps the port open with nothing on screen
    /// to say so. Stopped at the next launch; the path is checked, since the number may belong to another program by now.
    nonisolated static func stopLeftover() {
        defer { try? FileManager.default.removeItem(at: pidFile) }
        guard let pid = (try? String(contentsOf: pidFile, encoding: .utf8)).flatMap({ Int32($0) }), pid > 1 else { return }
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
              let real = realpath(binary.path, nil) else { return }
        defer { free(real) }
        if strcmp(path, real) == 0 { kill(pid, SIGTERM) }
    }

    private func confirm(_ kind: Kind, port: Int?) -> Bool {
        let a = NSAlert()
        a.alertStyle = .warning
        if kind == .quick, let port {
            a.messageText = L("Open port \(port) to the whole internet?", "Mở cổng \(port) ra toàn bộ internet?")
            a.informativeText = L("Anyone who gets the link can reach what runs on localhost:\(port), with no password, until you stop sharing. The link goes through Cloudflare (trycloudflare.com).",
                                  "Ai có link cũng vào được thứ đang chạy ở localhost:\(port), không cần mật khẩu, cho tới khi bạn dừng chia sẻ. Link đi qua Cloudflare (trycloudflare.com).")
        } else {
            let host = Self.hostname.isEmpty ? L("your tunnel's hostname", "tên miền của tunnel") : Self.hostname
            a.messageText = L("Start your Cloudflare tunnel?", "Bật tunnel Cloudflare của bạn?")
            a.informativeText = L("\(host) will reach the local service set for this tunnel in Cloudflare, until you stop it.",
                                  "\(host) sẽ trỏ tới dịch vụ trên máy này mà bạn đã đặt cho tunnel ở Cloudflare, cho tới khi bạn dừng.")
        }
        if !installed {
            a.informativeText += "\n\n" + L("First, cloudflared \(Self.version) (\(Self.size / 1_000_000) MB) is downloaded from Cloudflare's GitHub release and checked.",
                                            "Trước tiên Dev Buddy tải cloudflared \(Self.version) (\(Self.size / 1_000_000) MB) từ bản phát hành GitHub của Cloudflare và kiểm tra.")
        }
        a.addButton(withTitle: L("Share", "Chia sẻ"))
        a.addButton(withTitle: L("Cancel", "Huỷ"))
        a.buttons[1].keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }

    private func launch() {
        guard let kind else { return }
        let p = Process(), err = Pipe()
        p.executableURL = Self.binary
        var env = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        switch kind {
        case .quick:
            p.arguments = Self.quickArguments(port ?? 0)
        case .named:
            // The token goes in the environment, never on the command line, where `ps` would show it.
            guard let token = KeyStore.read(account: Self.tokenAccount) else { return fail(L("The token is gone from the Keychain.", "Token không còn trong Keychain.")) }
            env["TUNNEL_TOKEN"] = token
            p.arguments = ["tunnel", "--no-autoupdate", "run"]
        }
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        // cloudflared logs to stderr: the address of a quick tunnel and, for both, "Registered tunnel connection".
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let text = String(decoding: h.availableData, as: UTF8.self)
            guard !text.isEmpty else { h.readabilityHandler = nil; return }
            Task { @MainActor in if let self, self.process === p { self.read(text) } }   // not the last words of one just replaced
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))   // its last lines may still be on their way
                guard let self, self.process === proc else { return }
                self.end(self.exitMessage(proc.terminationStatus), "cloudflared ended, code \(proc.terminationStatus)")
            }
        }
        do { try p.run() } catch { return fail(L("cloudflared could not start: \(error.localizedDescription)", "Không chạy được cloudflared: \(error.localizedDescription)")) }
        process = p
        try? "\(p.processIdentifier)".write(to: Self.pidFile, atomically: true, encoding: .utf8)
        log = TunnelLog()
        stage = .starting
        changed()
        // A quick tunnel that has no address after 30 s will not get one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.process === p, self.stage == .starting else { return }
            if kind == .named, self.log.refusals > 0 { return self.end(Self.refusedToken, "token refused") }
            self.end(L("Cloudflare did not answer within 30 s. Check the connection and try again.", "Cloudflare không trả lời trong 30 giây. Kiểm tra mạng rồi thử lại."), "not connected within 30 s")
        }
    }

    private static var refusedToken: String { L("Cloudflare refused the token.", "Cloudflare từ chối token.") }

    private func exitMessage(_ code: Int32) -> String {
        guard kind == .quick, let port else { return L("cloudflared stopped (code \(code)).", "cloudflared đã dừng (mã \(code)).") }
        if address == nil { return L("Cloudflare gave no link for port \(port).", "Cloudflare chưa cấp được link cho cổng \(port).") }
        if log.refusals > 0 { return L("Cloudflare closed the link to port \(port).", "Cloudflare đã đóng link cổng \(port).") }
        return L("The link to port \(port) is closed: the connection to Cloudflare ended.", "Link cổng \(port) đã đóng: kết nối tới Cloudflare đã dừng.")
    }

    private func read(_ chunk: String) {
        for news in log.take(chunk, now: now()) {
            switch news {
            case .address(let a):
                if stage == .starting, kind == .quick { address = a; open() }
            case .connected:
                if kind == .named, stage == .starting || stage == .lost {
                    address = Self.hostname.isEmpty ? nil : "https://" + Self.hostname
                    since = since ?? now(); lostSince = nil
                    up()
                } else if stage == .lost {   // the same link again, shown once it answers
                    stage = .opening; lostSince = nil; patience = now()
                    changed()
                    look()
                }
            case .lost:   // cloudflared connects again by itself; until then nobody gets through
                guard stage == .up || stage == .opening else { break }
                endWatch()
                log.markLoss()
                stage = .lost; lostSince = now()
                changed()
            case .refused:
                if kind == .named, log.tokenIsRefused { return end(Self.refusedToken, "token refused") }
            }
        }
    }

    private func up() {
        stage = .up
        changed()
    }

    /// The address is known and the port is reachable through it, once the link opens: look until it does. It never
    /// gives up by itself; the page offers other ways after LinkCheck.slowAfter.
    private func open() {
        stage = .opening; since = now(); patience = since
        changed()
        look()
    }

    private func look() {
        guard let host = address.flatMap({ URL(string: $0)?.host }) else { return }
        endWatch()
        watch = Task { [weak self] in
            while let self, !Task.isCancelled {
                let dns = await self.askDNS(host)
                let edge = dns == .none || Task.isCancelled ? nil : await self.askEdge(host, dns)
                guard !Task.isCancelled, self.stage == .opening else { return }
                if LinkCheck.opens(dns, edge: edge) {
                    self.watch = nil
                    self.up()
                    if !self.told, let port = self.port { self.told = true; self.onOpen(port) }
                    return
                }
                try? await Task.sleep(for: .seconds(self.pause(self.now().timeIntervalSince(self.since ?? self.now()))))
            }
        }
    }

    private func endWatch() { watch?.cancel(); watch = nil }

    private func fail(_ message: String) {
        endWatch()
        stage = .failed; error = message
        changed()
    }

    private func changed() { NotificationCenter.default.post(name: Self.changedNote, object: nil) }
    static let changedNote = Notification.Name("Tunnel.changed")

    // MARK: Download

    private func marker() -> String? { try? String(contentsOf: Self.dir.appendingPathComponent("version"), encoding: .utf8) }

    private func install(_ done: @escaping (String?) -> Void) {
        stage = .installing; installDone = 0
        changed()
        let task = URLSession.shared.downloadTask(with: Self.url) { [weak self] file, response, error in
            // The temporary file is gone once this returns: check and unpack here, off the main thread.
            let problem = Self.unpack(file, response, error)
            Task { @MainActor in
                guard let self else { return }
                self.download = nil; self.progress = nil
                if self.stage != .installing { return }   // stopped meanwhile
                done(problem)
            }
        }
        progress = task.progress.observe(\.completedUnitCount) { [weak self] pr, _ in
            let n = pr.completedUnitCount
            Task { @MainActor in self?.installDone = n }
        }
        download = task
        task.resume()
    }

    nonisolated private static func unpack(_ file: URL?, _ response: URLResponse?, _ error: Error?) -> String? {
        if let error { return (error as NSError).code == NSURLErrorCancelled ? nil : L("Download failed: \(error.localizedDescription)", "Tải không được: \(error.localizedDescription)") }
        guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else { return L("GitHub did not send cloudflared.", "GitHub không trả về cloudflared.") }
        guard let data = try? Data(contentsOf: file), data.count == size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256 else {
            return L("The download does not match the pinned SHA-256: not installed.", "File tải về không khớp SHA-256 định trước nên không cài.")
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tgz = dir.appendingPathComponent(".cloudflared.tgz")
        try? fm.removeItem(at: tgz)
        guard (try? data.write(to: tgz)) != nil else { return L("Could not write to \(dir.path).", "Không ghi được vào \(dir.path).") }
        defer { try? fm.removeItem(at: tgz) }
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xzf", tgz.path, "-C", dir.path, "cloudflared"]
        guard (try? tar.run()) != nil else { return L("Could not unpack cloudflared.", "Không giải nén được cloudflared.") }
        tar.waitUntilExit()
        guard tar.terminationStatus == 0, fm.isExecutableFile(atPath: binary.path) else { return L("Could not unpack cloudflared.", "Không giải nén được cloudflared.") }
        try? version.write(to: dir.appendingPathComponent("version"), atomically: true, encoding: .utf8)
        return nil
    }

    /// Removes cloudflared. The named tunnel's token stays until the user forgets it.
    func remove() {
        stop()
        try? FileManager.default.removeItem(at: Self.dir)
        changed()
    }
}
