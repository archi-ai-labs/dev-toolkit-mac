import Darwin
import Foundation
import Synchronization

// Files of a server, over SFTP (version 3, as OpenSSH speaks it). macOS's own `ssh` makes the connection and signs in; this
// only talks to it through two pipes. It never asks the person for a password. Where one is kept for the server, ssh gets a terminal of its
// own that nobody sees, and is answered there (TermPass.swift); any other question ends the attempt.

/// One file or folder, on either side.
struct FileItem: Equatable {
    var name: String
    var isFolder = false, isLink = false
    var size: UInt64 = 0
    var modified: Date?
    /// Permission bits only.
    var mode: UInt32 = 0
    /// False for a name that cannot be sent back as it came; it is shown and nothing else.
    var usable = true

    /// A name is one step of a path, never more. Names from a server are checked by this before anything is done with them.
    static func isName(_ s: String) -> Bool { !s.isEmpty && s != "." && s != ".." && s.utf8.count <= 255 && !s.utf8.contains(0) && !s.utf8.contains(47) }
    /// To read: nothing in it can turn the line around or press keys.
    static func readable(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { [.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) && $0 != "\u{200D}" ? "\u{FFFD}" : $0 }))
    }
}

enum FileTrouble: Error, Equatable {
    /// The connection could not be made or was lost; with ssh's own last words.
    case gone(String), silent, stopped, garbled
    case missing, forbidden, exists, tooMany, changed, disk(Int32)
    case refused(String)
}

/// A connection. Every call waits for its answer, so it is used from one background queue; `stop` may come from anywhere.
final class SftpLink {
    private let launch: TermLaunch, process = Process(), stderr = Pipe()
    private var input: Int32 = -1, output: Int32 = -1, pipes: [Pipe] = []
    private var buffer = [UInt8](repeating: 0, count: 256 << 10), from = 0, to = 0
    private var id: UInt32 = 0
    private var early: [UInt32: Packet] = [:]
    private var extensions: Set<String> = []
    private let dead = Atomic<Bool>(false)
    private let said = Mutex<[UInt8]>([]), trace = Mutex(TermTraceReader())
    /// How the connection comes along, until it is there. From any thread.
    var onStep: ((TermConnect) -> Void)?
    static let mostPacket = 1 << 20, mostItems = 100_000
    static let patience = 45.0

    /// Whose password may be filled in, and the program and the terminal then.
    private let key: TermPassKey?, asking = DispatchQueue(label: "term.files.ask", qos: .userInitiated)
    private var pty: TermPty?

    init(_ launch: TermLaunch, key: TermPassKey? = nil) { self.launch = launch; self.key = key }
    deinit { stop() }

    /// What `ssh` is started with for this. Nothing is asked, and nothing of the person's forwards is opened twice.
    static func launch(_ kind: TermSession.Kind, ssh: String) -> TermLaunch? {
        let first = ["-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=3",
                     "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no", "-o", "ForwardX11=no", "-o", "PermitLocalCommand=no", "-o", "RemoteCommand=none", "-s"]
        switch kind {
        case .local: return nil
        case .server(let h): return SSHHosts.isPlain(h) ? .server(words: first + ["--", h, "sftp"], ssh: ssh) : nil
        case .saved(let s): return s.arguments.map { .server(words: first + $0 + ["sftp"], ssh: ssh) }
        }
    }

    /// The same start for a server whose password is kept: it may ask, once. A server whose key is not known is still turned down.
    static func asks(_ l: TermLaunch) -> TermLaunch? { l.with { $0 == "BatchMode=yes" ? ["StrictHostKeyChecking=yes", "-o", "NumberOfPasswordPrompts=1"] : [$0] } }

    func open() throws {
        if let key, TermSafe.has(key.id), !TermSafe.isRefused(key.id), let l = Self.asks(launch) { try answering(key, l) } else { try quietly() }
        _ = fcntl(input, F_SETNOSIGPIPE, 1)
        _ = fcntl(input, F_SETFL, O_NONBLOCK); _ = fcntl(output, F_SETFL, O_NONBLOCK)
        try greet()
    }
    private func hear(_ words: Data) { said.withLock { $0 = Array(($0 + words).suffix(4096)) } }
    private func answering(_ key: TermPassKey, _ launch: TermLaunch) throws {
        guard let d = TermDial(queue: asking) else { return try quietly() }
        let a = Pipe(), b = Pipe()
        pipes = [a, b]
        // Each end is somebody's alone: ours stay here, the others are closed once the program has them.
        func own(_ h: FileHandle) -> Int32 { fcntl(h.fileDescriptor, F_DUPFD_CLOEXEC, 10) }
        let theirs = (own(a.fileHandleForReading), own(b.fileHandleForWriting), own(stderr.fileHandleForWriting))
        for h in [a.fileHandleForReading, b.fileHandleForWriting, stderr.fileHandleForWriting] { try? h.close() }
        guard let p = TermPty(d.launch(launch), cols: 80, rows: 24, queue: asking, files: theirs) else { throw FileTrouble.gone("") }
        let w = TermPass(key, asking), told = onStep
        w.onStuck = { [weak self, weak p] in self?.hear(Data("Permission denied (password).\n".utf8)); p?.close() }
        d.answer(with: w, on: p)
        told?(d.first)
        d.onChange = { c in if let c, c.end == nil, c.step != .shell { told?(c) } }
        d.onText = { [weak self] b in self?.hear(Data(b)) }
        p.onData = { x, n in d.drain(); d.heard(x, n) }
        p.onEnd = { c in _ = d.finish(c) }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] h in
            let x = h.availableData
            if x.isEmpty { h.readabilityHandler = nil } else { self?.hear(x) }
        }
        input = a.fileHandleForWriting.fileDescriptor; output = b.fileHandleForReading.fileDescriptor
        pty = p
        d.start(); p.start()
        if isDead { p.close() }
    }
    private func quietly() throws {
        let a = Pipe(), b = Pipe(), traced = launch.isServer, launch = launch.traced(to: nil), told = onStep
        var way = TermConnect()
        if traced { told?(way) }
        pipes = [a, b]
        process.executableURL = URL(fileURLWithPath: launch.path)
        process.arguments = Array(launch.arguments.dropFirst())
        process.environment = launch.environment
        process.standardInput = a; process.standardOutput = b; process.standardError = stderr
        stderr.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { h.readabilityHandler = nil; return }
            guard let self else { return }
            // Of what ssh was asked to tell about its steps only the warnings and errors are its last words.
            var words = d
            if traced {
                let old = way
                self.trace.withLock { t in
                    words = Data(t.read(d).map { $0 + "\n" }.joined().utf8)
                    way.step = t.step; way.through = t.through
                }
                if way != old, way.step != .shell { told?(way) }
            }
            self.hear(words)
        }
        do { try process.run() } catch { throw FileTrouble.gone("") }
        input = a.fileHandleForWriting.fileDescriptor; output = b.fileHandleForReading.fileDescriptor
    }
    private func greet() throws {
        try write([0, 0, 0, 5, 1, 0, 0, 0, 3])
        // A login file that prints something would come before the answer; it is passed over.
        var passed = 0
        while true {
            try need(9)
            if buffer[from] == 0, buffer[from + 1] == 0, buffer[from + 4] == 2, buffer[from + 5] == 0, buffer[from + 6] == 0, buffer[from + 7] == 0, buffer[from + 8] == 3 { break }
            from += 1; passed += 1
            if passed > 64 << 10 { throw FileTrouble.garbled }
        }
        var p = try packet()
        _ = p.byte(); _ = p.int()
        while !p.isEmpty { let name = p.string(); _ = p.string(); if p.bad { break }; extensions.insert(name) }
    }

    /// Ends it, from any thread: whoever waits for an answer gets `.stopped`.
    func stop() {
        guard !dead.exchange(true, ordering: .acquiringAndReleasing) else { return }
        stderr.fileHandleForReading.readabilityHandler = nil
        if let pty { pty.close() } else if process.isRunning { process.terminate() }
    }
    var isDead: Bool { dead.load(ordering: .acquiring) }

    // MARK: What it can do

    func real(_ path: String) throws -> String {
        var p = try ask(16) { $0.put(path) }
        guard p.type == 104, p.int() == 1 else { throw try wrong(&p) }
        let s = p.string()
        guard !p.bad, s.hasPrefix("/"), !s.utf8.contains(0) else { throw FileTrouble.garbled }
        return s
    }
    /// `follow`: what a link points to rather than the link.
    func look(_ path: String, follow: Bool = false) throws -> FileItem {
        var p = try ask(follow ? 17 : 7) { $0.put(path) }
        guard p.type == 105 else { throw try wrong(&p) }
        return Self.item((path as NSString).lastPathComponent, p.attributes())
    }
    func list(_ path: String) throws -> [FileItem] {
        let handle = try open(11) { $0.put(path) }
        defer { _ = try? done(4) { $0.put(handle) } }
        var all: [FileItem] = []
        while true {
            var p = try ask(12) { $0.put(handle) }
            if p.type == 101 { let e = try wrong(&p); if e as? End != nil { break }; throw e }
            guard p.type == 104 else { throw FileTrouble.garbled }
            let n = p.int()
            for _ in 0..<n {
                let raw = p.bytes(); _ = p.bytes(); let a = p.attributes()
                if p.bad { throw FileTrouble.garbled }
                if raw == [46] || raw == [46, 46] { continue }
                let name = String(decoding: raw, as: UTF8.self)
                var i = Self.item(name, a)
                i.usable = Array(name.utf8) == raw && FileItem.isName(name)
                all.append(i)
            }
            if all.count > Self.mostItems { throw FileTrouble.tooMany }
        }
        // Where a link leads decides whether it opens as a folder.
        for i in all.indices.filter({ all[$0].isLink && all[$0].usable }).prefix(200) {
            if let to = try? look(Self.join(path, all[i].name), follow: true) { all[i].isFolder = to.isFolder; all[i].size = to.size } else if isDead { throw lost() }
        }
        return all
    }
    func makeFolder(_ path: String, mode: UInt32 = 0o755) throws { try done(14) { $0.put(path); $0.put(4 as UInt32); $0.put(mode) } }
    func removeFile(_ path: String) throws { try done(13) { $0.put(path) } }
    func removeFolder(_ path: String) throws { try done(15) { $0.put(path) } }
    /// `over`: takes the place of a file that is there, in one step where the server can.
    func rename(_ a: String, _ b: String, over: Bool = false) throws {
        if over, extensions.contains("posix-rename@openssh.com") { return try done(200) { $0.put("posix-rename@openssh.com"); $0.put(a); $0.put(b) } }
        if over { try? removeFile(b) } else if (try? look(b)) != nil { throw FileTrouble.exists }
        try done(18) { $0.put(a); $0.put(b) }
    }

    private static let chunk = 32 << 10, ahead = 64

    /// Reads a file into an open one here. `move` is told of every piece, and answers false to stop.
    func read(_ path: String, into fd: Int32, move: (Int) -> Bool) throws -> FileItem {
        let handle = try open(3) { $0.put(path); $0.put(1 as UInt32); $0.put(0 as UInt32) }
        defer { _ = try? done(4) { $0.put(handle) } }
        var p = try ask(8) { $0.put(handle) }
        guard p.type == 105 else { throw try wrong(&p) }
        let about = Self.item((path as NSString).lastPathComponent, p.attributes())
        if about.isFolder { throw FileTrouble.refused("") }
        // Some files say they are empty and are not (/proc): those are read one piece after another to their end.
        let size = about.size, known = size > 0
        var next: UInt64 = 0, asked: [UInt32: (at: UInt64, n: Int)] = [:], again: [(at: UInt64, n: Int)] = [], order: [UInt32] = []
        var end = false, problem: Error?
        while true {
            while problem == nil, !end, asked.count < (known ? Self.ahead : 1) {
                let part: (at: UInt64, n: Int)
                if let a = again.popLast() { part = a } else if !known || next < size {
                    part = (next, known ? Int(min(UInt64(Self.chunk), size - next)) : Self.chunk)
                    if known { next += UInt64(part.n) }
                } else { break }
                let i = try send(5) { $0.put(handle); $0.put(part.at); $0.put(UInt32(part.n)) }
                asked[i] = part; order.append(i)
            }
            guard !order.isEmpty else { break }
            let i = order.removeFirst(), part = asked.removeValue(forKey: i)!
            var r = try answer(i)
            if r.type == 103 {
                let (a, n) = r.span()
                guard !r.bad, n > 0, n <= part.n else { throw FileTrouble.garbled }
                guard problem == nil else { continue }
                let ok = r.data.withUnsafeBytes { b in
                    var sent = 0
                    while sent < n { let w = pwrite(fd, b.baseAddress! + a + sent, n - sent, off_t(part.at) + off_t(sent)); if w <= 0 { return false }; sent += w }
                    return true
                }
                if !ok { problem = FileTrouble.disk(errno); continue }
                if !known { next += UInt64(n) } else if n < part.n { again.append((part.at + UInt64(n), part.n - n)) }
                if !move(n) { problem = FileTrouble.stopped }
            } else {
                let e = try wrong(&r)
                if e is End { if known { problem = problem ?? FileTrouble.changed } else { end = true } } else { problem = problem ?? e }
            }
        }
        if let problem { throw problem }
        return about
    }

    /// Writes an open file of this Mac to a new one there.
    func write(_ fd: Int32, size: UInt64, to path: String, mode: UInt32, modified: UInt32, move: (Int) -> Bool) throws {
        let handle = try open(3) { $0.put(path); $0.put((2 | 8 | 32) as UInt32); $0.put(4 as UInt32); $0.put(mode) }
        var at: UInt64 = 0, order: [(UInt32, Int)] = [], problem: Error?, piece = [UInt8](repeating: 0, count: Self.chunk), ended = false
        do {
            while true {
                while problem == nil, !ended, order.count < Self.ahead {
                    let n = pread(fd, &piece, Self.chunk, off_t(at))
                    if n < 0 { problem = FileTrouble.disk(errno); break }
                    if n == 0 { ended = true; break }
                    let i = try send(6) { $0.put(handle); $0.put(at); $0.put(piece[0..<n]) }
                    order.append((i, n)); at += UInt64(n)
                }
                guard !order.isEmpty else { break }
                let (i, n) = order.removeFirst()
                var r = try answer(i)
                let e = try wrong(&r)
                if !(e is Fine) { problem = problem ?? e } else if problem == nil, !move(n) { problem = FileTrouble.stopped }
            }
            if problem == nil { try? done(10) { $0.put(handle); $0.put((4 | 8) as UInt32); $0.put(mode); $0.put(modified); $0.put(modified) } }
        } catch { throw error }
        do { try done(4) { $0.put(handle) } } catch { problem = problem ?? error }
        if let problem { throw problem }
    }

    static func join(_ folder: String, _ name: String) -> String { folder.hasSuffix("/") ? folder + name : folder + "/" + name }

    // MARK: Packets

    private struct End: Error {}
    private struct Fine: Error {}

    private func open(_ type: UInt8, _ fill: (inout Out) -> Void) throws -> [UInt8] {
        var p = try ask(type, fill)
        guard p.type == 102 else { throw try wrong(&p) }
        let h = p.bytes()
        guard !p.bad, h.count <= 256 else { throw FileTrouble.garbled }
        return h
    }
    private func done(_ type: UInt8, _ fill: (inout Out) -> Void) throws {
        var p = try ask(type, fill)
        let e = try wrong(&p)
        if !(e is Fine) { throw e }
    }
    /// What a status says. Throws when it is not one at all.
    private func wrong(_ p: inout Packet) throws -> Error {
        guard p.type == 101 else { throw FileTrouble.garbled }
        let code = p.int()
        if p.bad { throw FileTrouble.garbled }
        switch code {
        case 0: return Fine()
        case 1: return End()
        case 2: return FileTrouble.missing
        case 3: return FileTrouble.forbidden
        default: let s = p.string(); return FileTrouble.refused(String(FileItem.readable(p.bad ? "" : s).prefix(200)))
        }
    }
    private func ask(_ type: UInt8, _ fill: (inout Out) -> Void) throws -> Packet { try answer(send(type, fill)) }
    private func send(_ type: UInt8, _ fill: (inout Out) -> Void) throws -> UInt32 {
        id &+= 1
        var o = Out()
        o.data.reserveCapacity(256)
        o.data = [0, 0, 0, 0, type]
        o.put(id); fill(&o)
        let n = UInt32(o.data.count - 4)
        for k in 0..<4 { o.data[k] = UInt8(truncatingIfNeeded: n >> UInt32(24 - k * 8)) }
        try write(o.data)
        return id
    }
    /// Answers may come in another order than they were asked for.
    private func answer(_ i: UInt32) throws -> Packet {
        if let p = early.removeValue(forKey: i) { return p }
        while true {
            var p = try packet()
            let k = p.int()
            guard !p.bad, k <= id else { throw FileTrouble.garbled }
            if k == i { return p }
            guard early.count < Self.ahead * 2 else { throw FileTrouble.garbled }
            early[k] = p
        }
    }
    private func packet() throws -> Packet {
        try need(4)
        let n = (0..<4).reduce(0) { $0 << 8 | Int(buffer[from + $1]) }
        guard n >= 1, n <= Self.mostPacket else { throw FileTrouble.garbled }
        try need(4 + n)
        let p = Packet(data: Array(buffer[from + 4..<from + 4 + n]))
        from += 4 + n
        return p
    }

    private func lost() -> FileTrouble {
        if isDead { return .stopped }
        usleep(50_000)   // ssh's last words come by another pipe
        return .gone(FileItem.readable(said.withLock { String(decoding: $0, as: UTF8.self) }.split(whereSeparator: \.isNewline).suffix(3).joined(separator: " · ")))
    }
    private func wait(_ fd: Int32, _ what: Int32) throws {
        let until = Date().addingTimeInterval(Self.patience)
        while true {
            if isDead { throw FileTrouble.stopped }
            var p = pollfd(fd: fd, events: Int16(what), revents: 0)
            if poll(&p, 1, 200) > 0 { return }
            if Date() > until { throw FileTrouble.silent }
        }
    }
    private func need(_ n: Int) throws {
        if to - from >= n { return }
        if from > 0 { buffer.withUnsafeMutableBytes { b in _ = memmove(b.baseAddress!, b.baseAddress! + from, to - from) }; to -= from; from = 0 }
        if n > buffer.count { buffer += [UInt8](repeating: 0, count: n - buffer.count) }
        while to < n {
            if isDead { throw FileTrouble.stopped }
            let got = buffer.withUnsafeMutableBytes { Darwin.read(output, $0.baseAddress! + to, $0.count - to) }
            if got > 0 { to += got; continue }
            if got < 0, errno == EAGAIN || errno == EINTR { try wait(output, POLLIN); continue }
            throw lost()
        }
    }
    private func write(_ b: [UInt8]) throws {
        var i = 0
        while i < b.count {
            if isDead { throw FileTrouble.stopped }
            let n = b.withUnsafeBytes { Darwin.write(input, $0.baseAddress! + i, b.count - i) }
            if n > 0 { i += n; continue }
            if n < 0, errno == EAGAIN || errno == EINTR { try wait(input, POLLOUT); continue }
            throw lost()
        }
    }

    struct Out {
        var data: [UInt8] = []
        mutating func put(_ v: UInt32) { for k in [24, 16, 8, 0] as [UInt32] { data.append(UInt8(truncatingIfNeeded: v >> k)) } }
        mutating func put(_ v: UInt64) { put(UInt32(v >> 32)); put(UInt32(truncatingIfNeeded: v)) }
        mutating func put(_ b: [UInt8]) { put(UInt32(b.count)); data += b }
        mutating func put(_ b: ArraySlice<UInt8>) { put(UInt32(b.count)); data += b }
        mutating func put(_ s: String) { put(Array(s.utf8)) }
    }
    /// Reads past the end only set `bad`.
    struct Packet {
        let data: [UInt8]
        private(set) var i = 1, bad = false
        init(data: [UInt8]) { self.data = data }
        var type: UInt8 { data[0] }
        var isEmpty: Bool { i >= data.count }
        mutating func byte() -> UInt8 { guard i < data.count, !bad else { bad = true; return 0 }; i += 1; return data[i - 1] }
        mutating func int() -> UInt32 { var v: UInt32 = 0; for _ in 0..<4 { v = v << 8 | UInt32(byte()) }; return bad ? 0 : v }
        mutating func long() -> UInt64 { let a = int(), b = int(); return UInt64(a) << 32 | UInt64(b) }
        mutating func span() -> (Int, Int) {
            let n = Int(int())
            guard !bad, n <= data.count - i else { bad = true; return (0, 0) }
            i += n
            return (i - n, n)
        }
        mutating func bytes() -> [UInt8] { let (a, n) = span(); return Array(data[a..<a + n]) }
        mutating func string() -> String { String(decoding: bytes(), as: UTF8.self) }
        mutating func attributes() -> (size: UInt64, mode: UInt32?, modified: UInt32?) {
            let f = int()
            var size: UInt64 = 0, mode: UInt32?, modified: UInt32?
            if f & 1 != 0 { size = long() }
            if f & 2 != 0 { _ = long() }
            if f & 4 != 0 { mode = int() }
            if f & 8 != 0 { _ = int(); modified = int() }
            if f & 0x8000_0000 != 0 { let n = int(); for _ in 0..<n { _ = span(); _ = span(); if bad { break } } }
            return (size, mode, modified)
        }
    }
    private static func item(_ name: String, _ a: (size: UInt64, mode: UInt32?, modified: UInt32?)) -> FileItem {
        let kind = (a.mode ?? 0) & 0o170000
        return FileItem(name: name, isFolder: kind == 0o040000, isLink: kind == 0o120000, size: min(a.size, UInt64(Int64.max)), modified: a.modified.map { Date(timeIntervalSince1970: Double($0)) }, mode: (a.mode ?? 0) & 0o7777)
    }
}
