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

@MainActor
final class Tunnel {
    static let shared = Tunnel()

    nonisolated static let version = "2026.12.2"
    nonisolated static let url = URL(string: "https://github.com/cloudflare/cloudflared/releases/download/\(version)/cloudflared-darwin-arm64.tgz")!
    nonisolated static let sha256 = "9a01239dc2fbdb1af4b7ea7230db612069ae2e6a2ca4466ee70e18b04b7156e3"
    nonisolated static let size: Int64 = 20_120_113

    enum Kind: String { case quick, named }
    enum Stage: String { case off, installing, starting, opening, up, failed }

    private(set) var stage: Stage = .off
    private(set) var kind: Kind?
    private(set) var port: Int?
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
    /// Tests answer the question here instead of in an alert.
    var asks: ((Kind, Int?) -> Bool)?
    /// And give the network's answers and the time here.
    var askDNS: (String) async -> LinkCheck.DNS = LinkProbe.dns
    var askEdge: (String, LinkCheck.DNS) async -> Int? = LinkProbe.edge
    var pause: (TimeInterval) -> TimeInterval = LinkCheck.pause
    var now: () -> Date = Date.init
    /// The end of cloudflared's log: a line can arrive in two reads.
    private var tail = ""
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
        if kind == .named, !Self.hasToken { return done(L("Add your tunnel token first.", "Thêm token của tunnel trước đã.")) }
        guard asks?(kind, port) ?? confirm(kind, port: port) else { return done(L("Not shared.", "Chưa chia sẻ.")) }
        begin(kind, port: port)
        done(nil)
    }

    /// Another link for the same port, for when this one takes too long. Asks like any start; the old link goes only
    /// after a yes.
    func renew(done: @escaping (String?) -> Void) {
        guard stage == .opening, let port else { return done(L("Nothing is waiting for a link.", "Không có link nào đang chờ.")) }
        guard asks?(.quick, port) ?? confirm(.quick, port: port) else { return done(L("Still waiting for the same link.", "Vẫn đang chờ link cũ.")) }
        guard stage == .opening else { return done(L("The link changed while you were asked. Nothing was replaced.", "Link đã thay đổi trong lúc hỏi. Chưa thay link nào.")) }
        stop()
        begin(.quick, port: port)
        done(nil)
    }

    /// The user would rather wait: say nothing about slowness for another while.
    func keepWaiting() { if stage == .opening { patience = now(); changed() } }

    private func begin(_ kind: Kind, port: Int?) {
        self.kind = kind; self.port = kind == .quick ? port : nil
        address = nil; error = nil; since = nil
        if installed { return launch() }
        install { [weak self] problem in
            guard let self else { return }
            if let problem { self.fail(problem) } else { self.launch() }
        }
    }

    func stop() {
        download?.cancel(); download = nil
        endWatch()
        if let p = process, p.isRunning {
            p.terminate()
            let pid = p.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if kill(pid, 0) == 0 { kill(pid, SIGKILL) } }
        }
        process = nil
        try? FileManager.default.removeItem(at: Self.pidFile)
        stage = .off; kind = nil; port = nil; address = nil; since = nil; error = nil
        changed()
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
            Task { @MainActor in self?.read(text) }
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                guard let self, self.process === proc else { return }
                self.process = nil
                if self.stage != .off { self.fail(L("cloudflared stopped (code \(proc.terminationStatus)).", "cloudflared đã dừng (mã \(proc.terminationStatus)).")) }
            }
        }
        do { try p.run() } catch { return fail(L("cloudflared could not start: \(error.localizedDescription)", "Không chạy được cloudflared: \(error.localizedDescription)")) }
        process = p
        try? "\(p.processIdentifier)".write(to: Self.pidFile, atomically: true, encoding: .utf8)
        tail = ""
        stage = .starting
        changed()
        // A quick tunnel that has no address after 30 s will not get one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.process === p, self.stage == .starting else { return }
            self.stop()
            self.fail(L("Cloudflare did not answer within 30 s. Check the connection and try again.", "Cloudflare không trả lời trong 30 giây. Kiểm tra mạng rồi thử lại."))
        }
    }

    private func read(_ chunk: String) {
        tail = String((tail + chunk).suffix(4096))
        let text = tail
        if stage == .starting, kind == .quick,
           let r = text.range(of: #"https://[a-z0-9-]+\.trycloudflare\.com"#, options: .regularExpression) {
            address = String(text[r]); open()
        } else if stage == .starting, kind == .named, text.contains("Registered tunnel connection") {
            address = Self.hostname.isEmpty ? nil : "https://" + Self.hostname; since = now(); up()
        } else if text.contains("Unauthorized") || text.contains("Invalid tunnel secret") {
            stop(); fail(L("Cloudflare refused the token.", "Cloudflare từ chối token."))
        }
    }

    private func up() {
        stage = .up
        changed()
    }

    /// The address is known and the port is reachable through it, once the link opens: look until it does. It never
    /// gives up by itself; the page offers other ways after LinkCheck.slowAfter.
    private func open() {
        guard let host = address.flatMap({ URL(string: $0)?.host }) else { return }
        stage = .opening; since = now(); patience = since
        changed()
        endWatch()
        watch = Task { [weak self] in
            while let self, !Task.isCancelled {
                let dns = await self.askDNS(host)
                let edge = dns == .none || Task.isCancelled ? nil : await self.askEdge(host, dns)
                guard !Task.isCancelled, self.stage == .opening else { return }
                if LinkCheck.opens(dns, edge: edge) {
                    self.watch = nil
                    self.up()
                    if let port = self.port { self.onOpen(port) }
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
            return L("The download does not match the pinned SHA-256: not installed.", "File tải về không khớp SHA-256 đã ghim nên không cài.")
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
