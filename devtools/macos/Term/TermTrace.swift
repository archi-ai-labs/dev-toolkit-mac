import Darwin
import Foundation
import Synchronization

// How far `ssh` has come with a connection, in its own words. It is asked for a few of its messages (LogVerbose, which leaves the
// person's own LogLevel as it is) and writes them, with all it would have logged on the screen, to a pipe only this user can open. What
// it would have shown anyway goes on to the screen; the rest is read here, kept in memory while the connection is made, and dropped.

/// The steps of a connection. `unknown`: ssh said nothing that is known, so only that it is connecting.
enum TermStep: Int, Comparable {
    case unknown, address, reach, answer, key, sign, shell
    static func < (a: TermStep, b: TermStep) -> Bool { a.rawValue < b.rawValue }

    func words(through: Bool = false) -> String {
        switch self {
        case .unknown: L("Connecting", "Đang kết nối")
        case .address: L("Finding the server's address", "Đang tìm địa chỉ của server")
        case .reach: through ? L("Going through another machine", "Đang đi qua máy trung gian") : L("Reaching the server", "Đang gọi tới server")
        case .answer: L("Waiting for the server's answer", "Đang đợi server trả lời")
        case .key: L("Checking the server's key", "Đang kiểm tra khoá của server")
        case .sign: L("Signing in", "Đang đăng nhập")
        case .shell: L("Opening the shell", "Đang mở shell")
        }
    }
    /// What is most likely holding it up.
    func slow(through: Bool = false) -> String {
        switch self {
        case .address: L("The name has not been found yet. The network or the VPN may be off, or the name is wrong.", "Chưa tìm thấy địa chỉ. Có thể mạng hoặc VPN đang tắt, hoặc tên server bị sai.")
        case .reach where through: L("The machine in between, or the server behind it, does not answer yet.", "Máy trung gian hoặc server phía sau chưa trả lời.")
        case .unknown, .reach: L("No answer yet. The VPN may be off, the server down, or the port wrong.", "Server chưa trả lời. Có thể VPN chưa bật, server đang tắt hoặc sai cổng.")
        case .answer: L("The port is open but ssh does not answer. The server may be overloaded, or the port belongs to something else.", "Cổng đã mở nhưng ssh chưa trả lời. Có thể server đang quá tải, hoặc cổng này của dịch vụ khác.")
        case .key: L("The server answers slowly. The network may be weak.", "Server trả lời chậm. Có thể mạng đang yếu.")
        case .sign: L("The server has not let you in yet. If an app keeps your key, see whether it is waiting for you.", "Server chưa cho vào. Nếu có app giữ key của bạn, hãy xem app đó có đang đợi bạn xác nhận không.")
        case .shell: L("You are signed in. The server is slow to open the shell.", "Đã đăng nhập xong. Server mở shell chậm hơn thường lệ.")
        }
    }
}

/// Why there is no connection.
enum TermFault: Equatable {
    case address, silent, refused, noRoute, keyChanged, keyRefused, denied, tooMany, closed, config, between, other

    init(_ said: [String], through: Bool, changed: Bool) {
        for line in said.reversed() {
            let s = line.lowercased()
            func has(_ w: String...) -> Bool { w.contains { s.contains($0) } }
            if has("host key verification failed", "host identification has changed") { self = changed ? .keyChanged : .keyRefused; return }
            if through, has("unknown port") { self = .between; return }
            if has("could not resolve hostname") { self = .address; return }
            if has("connection refused") { self = .refused; return }
            if has("no route to host", "network is unreachable", "host is down", "network is down") { self = .noRoute; return }
            if has("timed out", "timeout") { self = .silent; return }
            if has("too many authentication failures") { self = .tooMany; return }
            if has("permission denied (") { self = .denied; return }
            if has("bad configuration option", "bad owner or permissions", "terminating,") { self = .config; return }
            if has("connection closed by", "connection reset by", "connection to ", "closed by remote host", "broken pipe") { self = .closed; return }
        }
        self = .other
    }
    var words: String {
        switch self {
        case .address: L("The server's address was not found.", "Không tìm thấy địa chỉ của server.")
        case .silent: L("The server did not answer.", "Server không trả lời.")
        case .refused: L("The server refused this port.", "Server từ chối kết nối ở cổng này.")
        case .noRoute: L("There is no way to the server.", "Không có đường mạng tới server.")
        case .keyChanged: L("The server's key has changed.", "Khoá của server đã đổi.")
        case .keyRefused: L("The server's key was not accepted.", "Khoá của server chưa được chấp nhận.")
        case .denied: L("The server did not take the key or the password.", "Server không nhận key hoặc mật khẩu.")
        case .tooMany: L("Too many keys were tried.", "Đã thử quá nhiều key.")
        case .closed: L("The server closed the connection.", "Server đã đóng kết nối.")
        case .config: L("ssh cannot use your ~/.ssh/config.", "ssh không dùng được file ~/.ssh/config.")
        case .between: L("The machine in between gave no connection.", "Không đi qua được máy trung gian.")
        case .other: L("Could not connect.", "Không kết nối được.")
        }
    }
    /// What to look at. Empty where the first sentence says it all.
    var advice: String {
        switch self {
        case .address: L("Check the name, the network and the VPN.", "Hãy kiểm tra tên server, mạng và VPN.")
        case .silent: L("The VPN may be off, the server down, or the port wrong.", "Có thể VPN chưa bật, server đang tắt hoặc sai cổng.")
        case .refused: L("The port may be wrong, or ssh is not running there.", "Có thể sai cổng, hoặc server chưa chạy ssh.")
        case .noRoute: L("Check the network and the VPN.", "Hãy kiểm tra mạng và VPN.")
        case .keyChanged: L("It may have been set up anew, or it is another machine. Ask who runs it before you go on.", "Có thể server vừa được cài lại, hoặc đây là một máy khác. Hãy hỏi người quản lý server trước khi vào tiếp.")
        case .denied: L("Check the user name and the key.", "Hãy kiểm tra tên người dùng và key.")
        case .tooMany: L("Choose one key for this server.", "Hãy chọn riêng một key cho server này.")
        case .closed: L("It may be overloaded, or it does not allow this Mac.", "Có thể server đang quá tải, hoặc không cho máy này vào.")
        case .between: L("Check the machine in between, the network and the VPN.", "Hãy kiểm tra máy trung gian, mạng và VPN.")
        case .keyRefused, .config, .other: ""
        }
    }
}

/// What the window shows of a connection on its way.
struct TermConnect: Equatable {
    enum End: Equatable { case failed(TermFault), stopped }
    var began = ProcessInfo.processInfo.systemUptime
    var step = TermStep.unknown, through = false
    /// The server, or ssh, has put something on the screen: it is to be read, and answered, there.
    var spoke = false
    var end: End?
    /// ssh's own last words, and all it said.
    var line = "", log: [String] = []
    /// From here on it counts as slow.
    static let patience = 8.0
}

/// Takes ssh's messages apart. The bytes may be cut anywhere.
struct TermTraceReader {
    private(set) var step = TermStep.unknown, through = false, changed = false
    /// ssh has begun to speak.
    private(set) var seen = false
    /// What is not a detail: warnings and errors, the latest last.
    private(set) var said: [String] = []
    private(set) var log: [String] = []
    private var part: [UInt8] = [], theirs = 0
    /// What there is to know before a password is filled in.
    var sign = TermSign()
    static let mostLine = 8192, mostLog = 400

    /// The files of ssh that tell of the steps. Nothing that goes on once the shell is there, so an open terminal costs nothing.
    static let asks = "LogVerbose=ssh.c:*,sshconnect.c:*,sshconnect2.c:*,kex.c:*,mux.c:mux_client_request_session():*"

    /// And of the packets, which ones go and come, but for those with what is typed and shown: in an open terminal two lines at each question.
    static let beats = ",packet.c:ssh_packet_send2_wrapped():*,packet.c:ssh_packet_read_poll2():*"
    enum Beat { case asked, came }
    /// What those said since this was emptied.
    var pulse: [Beat] = []

    /// Answers with the lines ssh would have put on the screen.
    mutating func read(_ bytes: some Sequence<UInt8>) -> [String] {
        var out: [String] = []
        for b in bytes {
            if b == 10 { take(&out) } else { part.append(b); if part.count >= Self.mostLine { take(&out) } }
        }
        return out
    }
    /// What is left when ssh is gone.
    mutating func rest() -> [String] { var out: [String] = []; if !part.isEmpty { take(&out) }; return out }
    /// The connection is made: what was told on the way is not needed any more.
    mutating func forget() { said = []; log = [] }

    private mutating func take(_ out: inout [String]) {
        while part.last == 13 { part.removeLast() }
        let raw = String(decoding: part, as: UTF8.self)
        part.removeAll(keepingCapacity: true)
        guard !raw.isEmpty else { return }
        seen = true
        let (level, rest) = Self.level(raw), tag = Self.tag(rest), text = tag?.text ?? rest
        if tag == nil { theirs = max(theirs, level) }
        // Without a mark it is what the person's own LogLevel lets through. With one it was asked for here: of those the warnings and
        // errors belong on the screen, but not the good news, which ssh shows only when it is asked to talk more.
        let good = level == 0 && tag != nil && text.hasPrefix("Authenticated ")
        if tag == nil { out.append(raw) } else if level <= theirs, !good || theirs > 0 { out.append(level == 0 ? text : "debug\(level): \(text)") }
        if level <= 1 { log.append(text); if log.count > Self.mostLog { log.removeFirst(log.count - Self.mostLog) } }
        if level == 0, !good, !text.hasPrefix("Warning: Permanently added") {
            if text.hasPrefix("@@@") { changed = true }
            said.append(text); if said.count > 40 { said.removeFirst() }
        }
        if tag?.file == "packet.c", text.hasPrefix("send packet: ") { if text.hasSuffix(" 80") { pulse.append(.asked) }; return }
        if tag?.file == "packet.c", text.hasPrefix("receive packet: ") { return pulse.append(.came) }
        sign.follow(tag?.file ?? "", tag?.function ?? "", tag?.pid, text)
        if let tag { follow(tag.file, tag.function, text) }
    }
    /// `debug1: ` in front of a line.
    private static func level(_ s: String) -> (Int, String) {
        guard s.hasPrefix("debug"), let n = s.dropFirst(5).first?.wholeNumberValue, (1...3).contains(n), s.dropFirst(6).hasPrefix(": ") else { return (0, s) }
        return (n, String(s.dropFirst(8)))
    }
    /// `kex.c:kex_send_newkeys():433 (bin=ssh, pid=1): words`
    private static func tag(_ s: String) -> (file: String, function: String, text: String, pid: pid_t?)? {
        guard let bin = s.range(of: " (bin="), let end = s.range(of: "): ", range: bin.upperBound..<s.endIndex) else { return nil }
        let head = s[..<bin.lowerBound].split(separator: ":", omittingEmptySubsequences: false)
        guard head.count == 3, head[0].hasSuffix(".c"), head[1].hasSuffix("()"), Int(head[2]) != nil else { return nil }
        let pid = s[bin.upperBound..<end.lowerBound].components(separatedBy: "pid=").last.flatMap { pid_t($0) }
        return (String(head[0]), String(head[1].dropLast(2)), String(s[end.upperBound...]), pid)
    }

    /// Only words that are known move it on. Where another part of ssh is at work than the step would have, the step is not known.
    private mutating func follow(_ file: String, _ function: String, _ s: String) {
        switch file {
        case "sshconnect.c" where s.hasPrefix("Connecting to "): step = s.contains(" [") ? .reach : .address
        case "sshconnect.c" where s.hasPrefix("Executing proxy "): step = .reach; through = true
        case "sshconnect.c" where s.hasPrefix("Connection established"): step = .answer
        case "kex.c" where s.hasPrefix("Remote protocol version "): step = .key
        case "kex.c" where s.hasPrefix("SSH2_MSG_NEWKEYS received"): step = max(step, .sign)
        case "sshconnect2.c" where s.hasPrefix("Authenticated "), "sshconnect.c" where s.hasPrefix("Authenticated "): step = .shell
        case "mux.c" where s.contains("master session id"): step = .shell
        default:
            var least = TermStep.unknown
            if file == "kex.c", function != "kex_exchange_identification" { least = .key }
            if file == "sshconnect2.c", ["input_userauth", "userauth", "authmethod_get", "pubkey_prepare", "sign_and_send"].contains(where: function.hasPrefix) { least = .sign }
            if file == "ssh.c", function.hasPrefix("ssh_session2") { least = .shell }
            if step < least { step = .unknown }
        }
    }
}

/// Tells letters from what only moves the cursor or sets a title, in pieces cut anywhere.
struct TermEars {
    private enum At { case text, escape, sequence, string, stringEscape }
    private var at = At.text
    mutating func hears(_ bytes: some Sequence<UInt8>) -> Bool {
        var any = false
        for b in bytes {
            switch at {
            case .text: if b == 27 { at = .escape } else if b > 32, b != 127 { any = true }
            case .escape: at = b == 91 ? .sequence : [93, 80, 88, 94, 95].contains(b) ? .string : (32...47).contains(b) ? .escape : .text
            case .sequence: if (64...126).contains(b) { at = .text }
            case .string: if b == 7 { at = .text } else if b == 27 { at = .stringEscape }
            case .stringEscape: at = b == 92 ? .text : .string
            }
        }
        return any
    }
}

/// What was typed before anybody asked comes back from the terminal itself, not from the server.
struct TermEcho {
    private var due: [UInt8] = []
    mutating func typed(_ bytes: [UInt8]) {
        guard due.count < 4096 else { return }
        for b in bytes { switch b { case 13, 10: due += [13, 10]; case 9: due.append(9); case 0..<32, 127: due += [94, b ^ 64]; default: due.append(b) } }
    }
    /// Without what was expected back.
    mutating func strip(_ bytes: [UInt8]) -> ArraySlice<UInt8> {
        var n = 0
        while n < bytes.count, n < due.count, bytes[n] == due[n] { n += 1 }
        due.removeFirst(n)
        return bytes[n...]
    }
}

/// Follows one start of ssh. Everything but `typed` and `stop` happens on the queue the program is read on.
final class TermDial {
    private let queue: DispatchQueue, path: String
    private var fd: Int32, hold: Int32, source: DispatchSourceRead?, linked = true
    private var reader = TermTraceReader(), ears = TermEars(), echo = TermEcho()
    private var now = TermConnect(), done = false, waiting = false, stopped = false, told = TermStep.unknown
    /// Fills in the password; let go of once the shell is there.
    private var pass: TermPass?
    /// Bytes for the screen.
    var onText: ([UInt8]) -> Void = { _ in }
    /// Main thread. nil: it is made, or there is nothing more to tell.
    var onChange: (TermConnect?) -> Void = { _ in }
    /// Main thread, once the shell is there: it does not answer; nil when it does again.
    var onLink: (TermLink?) -> Void = { _ in }
    private var pulse: TermPulse?
    /// A shell that says nothing at all is there too.
    static let silence = 30.0

    /// nil when there can be no pipe; ssh is started as ever then.
    init?(queue: DispatchQueue) {
        self.queue = queue
        path = (NSTemporaryDirectory() as NSString).appendingPathComponent("devbuddy-ssh-" + UUID().uuidString)
        guard mkfifo(path, 0o600) == 0 else { return nil }
        fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        hold = fd < 0 ? -1 : Darwin.open(path, O_WRONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)   // so that it has no end before ssh has opened it
        guard fd >= 0, hold >= 0 else { if fd >= 0 { Darwin.close(fd) }; unlink(path); return nil }
    }
    deinit { release() }
    /// The same start, with its messages sent here.
    func launch(_ l: TermLaunch, pulse: Bool = false) -> TermLaunch { l.traced(to: path, pulse: pulse) }
    var first: TermConnect { now }

    func answer(with p: TermPass, on t: TermPty) {
        p.watch(t); reader.sign.pid = t.pid; reader.sign.file = p.key.file; pass = p
        p.onShow = { [weak self] in self?.spoke() }
    }
    /// Watches over the connection from when it is made.
    func mind(_ t: TermPty) {
        let pid = t.pid
        pulse = TermPulse(queue, isCut: { Self.isCut(pid) }) { [weak self] l in DispatchQueue.main.async { self?.onLink(l) } }
    }
    /// A test has a network of its own.
    static var isCut: (pid_t) -> Bool = { TermRoute.isCut($0) }
    func network(woke: Bool) { queue.async { [self] in if done { pulse?.network(woke: woke) } } }
    func start() {
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        s.setEventHandler { [weak self] in self?.drain() }
        s.setCancelHandler { [fd, hold] in Darwin.close(fd); Darwin.close(hold) }
        fd = -1; hold = -1; self.source = s
        s.resume()
    }
    private func release() {
        if linked { unlink(path); linked = false }
        if let source { source.cancel(); self.source = nil } else if fd >= 0 { Darwin.close(fd); Darwin.close(hold); fd = -1 }
    }

    /// Reads what ssh has said so far. Before each piece of the screen, so that a warning stands above the question it belongs to.
    func drain() {
        guard let source else { return }
        let from = Int32(source.handle)
        var b = [UInt8](repeating: 0, count: 16384)
        while true {
            let n = Darwin.read(from, &b, b.count)
            guard n > 0 else { break }
            if linked { unlink(path); linked = false }   // ssh has it open: nobody needs its name any more
            show(reader.read(b[..<n]))
            pass?.follow(reader.sign); if reader.sign.over { pass = nil }
            if done { reader.forget(); for b in reader.pulse { b == .asked ? pulse?.ask() : pulse?.heard() } }
            reader.pulse = []
        }
        tell()
    }
    private func show(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        onText(Array((lines.joined(separator: "\r\n") + "\r\n").utf8))
        if !done, reader.changed { now.spoke = true }   // a warning of many lines is to be read where it stands
    }
    private func tell() {
        guard !done else { return }
        var n = now
        n.step = reader.step; n.through = reader.through; n.line = reader.said.last ?? ""; n.log = reader.log
        guard n != now else { return }
        now = n
        if n.step == .shell, told != .shell { queue.asyncAfter(deadline: .now() + Self.silence) { [weak self] in self?.made() } }
        told = n.step
        say(n)
    }
    private func say(_ n: TermConnect?) { DispatchQueue.main.async { [weak self] in self?.onChange(n) } }
    private func made() {
        guard !done else { return }
        done = true; reader.forget(); now.log = []
        say(nil)
    }

    /// The program's own output, after it went to the screen.
    func heard(_ bytes: UnsafePointer<UInt8>, _ n: Int) {
        if done { pulse?.heard() }
        if pass?.heard(UnsafeBufferPointer(start: bytes, count: n)) == true { return }
        guard !done, ears.hears(echo.strip(Array(UnsafeBufferPointer(start: bytes, count: n)))) else { return }
        // Before ssh has said a word it is the person's own login files that speak. Not for long: a stranger in ssh's place says nothing to us.
        if !reader.seen {
            guard !waiting else { return }
            waiting = true
            return queue.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, !self.reader.seen { self.spoke() } }
        }
        spoke()
    }
    private func spoke() {
        guard !done else { return }
        if reader.step == .shell || !reader.seen { now.spoke = true; return made() }
        guard !now.spoke else { return }
        now.spoke = true
        say(now)
    }
    func typed(_ bytes: [UInt8]) { queue.async { [self] in if bytes == [3] { stopped = true }; pass?.typed(bytes); if !done { echo.typed(bytes) } else { pulse?.typed(bytes) } } }
    func stop() { queue.async { [self] in stopped = true } }

    /// ssh is gone. Answers with what there is to say about a connection that was never made.
    func finish(_ code: Int32) -> TermConnect? {
        drain()
        show(reader.rest())
        tell()
        pulse?.stop(); pulse = nil
        pass?.end(denied: code != 0 && TermFault(reader.said, through: reader.through, changed: reader.changed) == .denied); pass = nil
        defer { done = true; release() }
        guard !done, stopped || code != 0 && reader.step != .shell else { return nil }
        now.end = stopped ? .stopped : .failed(TermFault(reader.said, through: reader.through, changed: reader.changed))
        return now
    }
}
