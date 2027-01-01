import Darwin
import Foundation

/// What a tab runs. Nothing here holds a key or a password, on the command line or in the environment: `ssh` does its own talking, in the
/// terminal, and a password that is kept is typed there (TermPass.swift).
struct TermLaunch: Equatable {
    var path: String, arguments: [String]
    var environment: [String: String]
    var folder = NSHomeDirectory()
    /// `ssh` and what follows it, when that is what is started.
    private var ssh: [String]?
    var isServer: Bool { ssh != nil }

    init(path: String, arguments: [String], environment: [String: String], folder: String = NSHomeDirectory()) {
        self.path = path; self.arguments = arguments; self.environment = environment; self.folder = folder
    }

    /// The person's own login shell, started as Terminal starts it.
    static func shell() -> TermLaunch {
        let path = loginShell
        return TermLaunch(path: path, arguments: ["-" + (path as NSString).lastPathComponent], environment: environment())
    }

    /// `ssh <host>`, by way of a login shell that is gone at once: it knows the PATH a ProxyCommand may need, which an app
    /// opened from the Finder does not. nil when the name could be read as anything but a name.
    static func server(_ host: String, ssh: String = "/usr/bin/ssh") -> TermLaunch? {
        SSHHosts.isPlain(host) ? server(words: ["--", host], ssh: ssh) : nil
    }
    /// The same for a server saved in the app.
    static func server(_ s: TermServer, ssh: String = "/usr/bin/ssh") -> TermLaunch? { s.arguments.map { server(words: $0, ssh: ssh) } }

    static func server(words: [String], ssh: String) -> TermLaunch {
        let path = loginShell, name = (path as NSString).lastPathComponent
        var l: TermLaunch
        if ["zsh", "bash", "fish", "sh"].contains(name) {
            l = TermLaunch(path: path, arguments: [name, "-l", "-c", "exec " + ([ssh] + words).map(LogCommand.quote).joined(separator: " ")], environment: environment())
        } else { l = TermLaunch(path: ssh, arguments: ["ssh"] + words, environment: environment()) }
        l.ssh = [ssh] + words
        return l
    }
    /// The same with some words changed. nil: it is not ssh, or none of them is there.
    func with(_ change: (String) -> [String]) -> TermLaunch? {
        guard let ssh else { return nil }
        let words = ssh.dropFirst().flatMap(change)
        guard words != Array(ssh.dropFirst()) else { return nil }
        var l = Self.server(words: words, ssh: ssh[0])
        l.environment = environment; l.folder = folder
        return l
    }
    /// The same connection, with ssh telling how it comes along: into that file with all else it logs, or where it always writes.
    /// `pulse`: and later on, when it asks whether the server is still there and is answered.
    func traced(to log: String?, pulse: Bool = false) -> TermLaunch {
        guard let ssh else { return self }
        var l = Self.server(words: (log.map { ["-E", $0] } ?? []) + ["-o", TermTraceReader.asks + (pulse ? TermTraceReader.beats : "")] + ssh.dropFirst(), ssh: ssh[0])
        l.environment = environment; l.folder = folder
        return l
    }

    /// The same connection, where ssh asks now and then whether the server is still there.
    func minding(_ file: String? = TermManners.file()) -> TermLaunch {
        guard let ssh, let file else { return self }
        var l = Self.server(words: ["-F", file] + ssh.dropFirst(), ssh: ssh[0])
        l.environment = environment; l.folder = folder
        return l
    }

    static var loginShell: String {
        if let p = getpwuid(getuid()), let s = p.pointee.pw_shell { let path = String(cString: s); if FileManager.default.isExecutableFile(atPath: path) { return path } }
        return "/bin/zsh"
    }

    /// Only what a shell needs to start, not the app's own surroundings.
    static func environment(_ from: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var e = from.filter { ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "SSH_AUTH_SOCK", "LANG", "__CF_USER_TEXT_ENCODING"].contains($0.key) || $0.key.hasPrefix("LC_") }
        e["PATH"] = "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        e["TERM"] = "xterm-256color"; e["COLORTERM"] = "truecolor"; e["TERM_PROGRAM"] = "DevBuddy"
        e["SHELL"] = loginShell
        if e["LANG"] == nil, e["LC_ALL"] == nil { e["LANG"] = "en_US.UTF-8" }   // or letters with accents come out as ?
        return e
    }
}

/// A program on a pseudo-terminal. Reading is non-blocking and stops while its bytes are being worked on, so a program that
/// writes faster waits in the kernel, as it would for a slow terminal: nothing piles up here.
final class TermPty {
    let pid: pid_t
    /// The terminal device its programs sit on; 0 when it is not known.
    let device: dev_t
    private let master: Int32
    private let queue: DispatchQueue, writing: DispatchQueue
    private var reader: DispatchSourceRead?, exit: DispatchSourceProcess?
    private var writer: DispatchSourceWrite?, writerOn = false
    private var waiting: [UInt8] = [], waitingFrom = 0
    private var closed = false, ended = false
    /// It did not end by itself. Good from `onEnd` on.
    private(set) var wasKilled = false
    /// On `queue`. The bytes are only good during the call.
    var onData: (UnsafePointer<UInt8>, Int) -> Void = { _, _ in }
    /// On `queue`, once, after the last output. The exit code, or 128 + the signal.
    var onEnd: (Int32) -> Void = { _ in }

    static let mostWaiting = 16 << 20
    /// 0: not to be collected yet. A test answers late.
    static var ask: (pid_t, UnsafeMutablePointer<Int32>) -> pid_t = { waitpid($0, $1, WNOHANG) }
    private static let chunk = 64 * 1024

    /// Our own end of the terminal, for a program that has other files than the terminal: it is only asked for a password there, and the
    /// terminal would be gone before the program has opened it.
    private var hold: Int32 = -1

    /// `files`: what the program reads, writes and complains to, in place of the terminal. They are closed here.
    init?(_ launch: TermLaunch, cols: Int, rows: Int, queue: DispatchQueue, files: (Int32, Int32, Int32)? = nil) {
        defer { if let files { for f in [files.0, files.1, files.2] { Darwin.close(f) } } }
        self.queue = queue
        writing = DispatchQueue(label: "term.write", qos: .userInteractive)
        guard FileManager.default.isExecutableFile(atPath: launch.path) else { return nil }
        // posix_spawn alone cannot make the terminal the program's own (its new session comes after the files are opened), and
        // without that there is no Ctrl-C. So: forkpty, then posix_spawn in the child as a plain exec that hands nothing on.
        // Between the two only calls that are safe there, on memory made ready before.
        var actions: posix_spawn_file_actions_t?, attr: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attr)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attr) }
        for fd: Int32 in 0...(files == nil ? 2 : 3) { posix_spawn_file_actions_addinherit_np(&actions, fd) }
        if FileManager.default.fileExists(atPath: launch.folder) { posix_spawn_file_actions_addchdir(&actions, launch.folder) }
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none); sigfillset(&all)
        posix_spawnattr_setsigmask(&attr, &none); posix_spawnattr_setsigdefault(&attr, &all)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETEXEC | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        func list(_ s: [String]) -> UnsafeMutablePointer<UnsafeMutablePointer<CChar>?> {
            let p = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: s.count + 1)
            for (i, w) in s.enumerated() { p[i] = strdup(w) }
            p[s.count] = nil
            return p
        }
        func free(_ p: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) { var i = 0; while let w = p[i] { Darwin.free(w); i += 1 }; p.deallocate() }
        let path = strdup(launch.path)!, argv = list(launch.arguments), envp = list(launch.environment.map { "\($0.key)=\($0.value)" })
        defer { Darwin.free(path); free(argv); free(envp) }
        var size = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
        var t = termios(), side: Int32 = -1, name = [CChar](repeating: 0, count: 1024)
        let child = forkpty(&side, &name, nil, &size)
        if child == 0 {
            if let files { dup2(0, 3); dup2(files.0, 0); dup2(files.1, 1); dup2(files.2, 2) }
            if files == nil, tcgetattr(0, &t) == 0 { t.c_iflag |= tcflag_t(IUTF8); tcsetattr(0, TCSANOW, &t) }   // Backspace takes a whole letter
            posix_spawn(nil, path, &actions, &attr, argv, envp)
            _exit(127)
        }
        guard child > 0 else { return nil }
        master = side
        pid = child
        var info = stat()
        device = stat(name, &info) == 0 ? info.st_rdev : 0
        if files != nil { hold = Darwin.open(name, O_RDWR | O_NOCTTY | O_CLOEXEC) }
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(master, F_SETFL, O_NONBLOCK)
    }

    func start() {
        let fd = master
        let r = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.chunk)
        r.setEventHandler { [weak self] in self?.drain(buffer, most: 16) }
        r.setCancelHandler { [self] in   // keeps this alive until the last use of the descriptor
            buffer.deallocate()
            writing.async { [self] in
                closed = true
                let end = { [self] in Darwin.close(fd); waiting = [] }
                if let writer { if !writerOn { writer.resume() }; writer.setCancelHandler(handler: end); writer.cancel(); self.writer = nil } else { end() }
            }
        }
        reader = r
        let e = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        e.setEventHandler { [self] in collect() }   // the source holds this until the program has been collected
        exit = e
        r.resume(); e.resume()
    }

    /// macOS tells of the end once, and now and then a moment before the program can be collected. Then it is asked again, or the tab
    /// would never know.
    private func collect() {
        guard exit != nil else { return }
        var status: Int32 = 0
        let got = Self.ask(pid, &status)
        if got == 0 { return queue.asyncAfter(deadline: .now() + 0.01) { [self] in collect() } }
        guard got == pid else { return }
        exit?.cancel(); exit = nil
        if reader != nil {
            let last = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.chunk)
            drain(last, most: 4096)
            last.deallocate()
        }
        wasKilled = status & 0x7F != 0
        finish(status & 0x7F == 0 ? status >> 8 & 0xFF : 128 + (status & 0x7F))
    }

    private func drain(_ buffer: UnsafeMutablePointer<UInt8>, most: Int) {
        let began = TermWork.now()
        defer { TermWork.add(since: began) }
        for _ in 0..<most {
            let n = Darwin.read(master, buffer, Self.chunk)
            if n > 0 { onData(buffer, n); continue }
            if n == 0 || (errno != EAGAIN && errno != EINTR) { stopReading() }
            return
        }
    }
    private func stopReading() { reader?.cancel(); reader = nil }

    private func finish(_ code: Int32) {
        guard !ended else { return }
        ended = true
        if hold >= 0 { Darwin.close(hold); hold = -1 }
        stopReading()
        onEnd(code)
    }

    // MARK: Writing

    /// `urgent` (Ctrl-C and the like) goes ahead of a paste still on its way, and drops the rest of it.
    func write(_ bytes: [UInt8], urgent: Bool = false) {
        writing.async { [self] in
            guard !closed else { return }
            if urgent { waiting = []; waitingFrom = 0 }
            guard waiting.count - waitingFrom + bytes.count <= Self.mostWaiting else { return }
            waiting += bytes
            push()
        }
    }
    /// Nothing that is typed is shown: a program asks for a secret.
    var isHiding: Bool { writing.sync { hides } }
    private var hides: Bool { var t = termios(); return !closed && tcgetattr(master, &t) == 0 && t.c_lflag & tcflag_t(ECHO) == 0 && t.c_lflag & tcflag_t(ICANON) != 0 }
    /// Types a password and Return for the program the tab started, if it still asks that way. Looked at and written in one go, ahead of nothing
    /// and after nothing, so that it cannot end up where it would be shown.
    func fill(_ password: [UInt8]) -> Bool {
        writing.sync {
            guard hides, waitingFrom == waiting.count, tcgetpgrp(master) == pid else { return false }
            var b = password + [10]
            defer { b.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) } }
            return Darwin.write(master, b, b.count) == b.count
        }
    }
    /// A short answer to a program's question. Dropped when the program is not reading, so it cannot ask without end.
    func answer(_ s: String) {
        writing.async { [self] in
            guard !closed, waiting.count - waitingFrom < 4096 else { return }
            waiting += Array(s.utf8)
            push()
        }
    }
    private func push() {
        while waitingFrom < waiting.count {
            let n = waiting.withUnsafeBufferPointer { Darwin.write(master, $0.baseAddress! + waitingFrom, min(4096, waiting.count - waitingFrom)) }
            if n > 0 { waitingFrom += n; continue }
            if n < 0 && errno == EINTR { continue }
            if n < 0 && errno == EAGAIN { return wait(true) }
            break
        }
        waiting = []; waitingFrom = 0
        wait(false)
    }
    private func wait(_ on: Bool) {
        if on, writer == nil {
            let w = DispatchSource.makeWriteSource(fileDescriptor: master, queue: writing)
            w.setEventHandler { [weak self] in self?.push() }
            writer = w
        }
        guard on != writerOn, let writer else { return }
        writerOn = on
        on ? writer.resume() : writer.suspend()
    }

    // MARK: Size, state, end

    func resize(cols: Int, rows: Int) {
        writing.async { [self] in
            guard !closed else { return }
            var size = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
            _ = ioctl(master, TIOCSWINSZ, &size)
        }
    }

    /// Name of the program in front when it is not the one the tab started: `vim`, `npm`.
    var foreground: String? {
        let group = writing.sync { closed ? -1 : tcgetpgrp(master) }
        guard group > 0, group != pid else { return nil }
        var name = [CChar](repeating: 0, count: 256)
        guard proc_name(group, &name, UInt32(name.count)) > 0 else { return nil }
        return String(cString: name)
    }

    /// Ends the program and what it started, as closing a terminal does: a hang-up, and a kill for what is left a second later.
    func close() {
        queue.async { [self] in
            guard !ended else { return }
            let front = writing.sync { closed ? -1 : tcgetpgrp(master) }
            if front > 0, front != pid { killpg(front, SIGHUP) }
            killpg(pid, SIGHUP)
            stopReading()   // closes our side: the kernel hangs up on whoever is left
            queue.asyncAfter(deadline: .now() + 1) { [self] in
                if front > 0, front != pid, getsid(front) == pid { killpg(front, SIGKILL) }
                if !ended { killpg(pid, SIGKILL) }
            }
        }
    }
    /// At quit there is no later: hang up now.
    func hangUpNow() { if !ended { killpg(pid, SIGHUP) } }
}
