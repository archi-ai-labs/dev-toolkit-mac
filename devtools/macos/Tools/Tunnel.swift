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

@MainActor
final class Tunnel {
    static let shared = Tunnel()

    nonisolated static let version = "2026.12.2"
    nonisolated static let url = URL(string: "https://github.com/cloudflare/cloudflared/releases/download/\(version)/cloudflared-darwin-arm64.tgz")!
    nonisolated static let sha256 = "9a01239dc2fbdb1af4b7ea7230db612069ae2e6a2ca4466ee70e18b04b7156e3"
    nonisolated static let size: Int64 = 20_120_113

    enum Kind: String { case quick, named }
    enum Stage: String { case off, installing, starting, up, failed }

    private(set) var stage: Stage = .off
    private(set) var kind: Kind?
    private(set) var port: Int?
    private(set) var address: String?
    private(set) var error: String?
    private(set) var since: Date?
    private(set) var installDone: Int64 = 0
    private var process: Process?
    /// Tests answer the question here instead of in an alert.
    var asks: ((Kind, Int?) -> Bool)?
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
        if let address { j["address"] = address }
        if let error { j["error"] = error }
        if let since { j["since"] = Int(Date().timeIntervalSince(since)) }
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
        self.kind = kind; self.port = kind == .quick ? port : nil
        address = nil; error = nil; since = nil
        if installed { launch(); return done(nil) }
        install { [weak self] problem in
            guard let self else { return }
            if let problem { self.fail(problem) } else { self.launch() }
        }
        done(nil)
    }

    func stop() {
        download?.cancel(); download = nil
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
            address = String(text[r]); up()
        } else if stage == .starting, kind == .named, text.contains("Registered tunnel connection") {
            address = Self.hostname.isEmpty ? nil : "https://" + Self.hostname; up()
        } else if text.contains("Unauthorized") || text.contains("Invalid tunnel secret") {
            stop(); fail(L("Cloudflare refused the token.", "Cloudflare từ chối token."))
        }
    }

    private func up() {
        stage = .up; since = Date()
        changed()
    }

    private func fail(_ message: String) {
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
