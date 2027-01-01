import Darwin
import Foundation

// A private key on its way into the server form: what it is, whether macOS's own ssh can read it, whether a password opens it, and where the
// app keeps one that was pasted. All of it on this Mac; no server is asked.
//
// ssh-keygen does the reading, so that the answer is the one ssh will give. The password is typed at its question on a terminal of its own:
// not an argument (other programs can read those), not in the environment, not in a file. The key goes to it through a pipe with a name in
// a folder only this user can enter, and one that gets its password here comes back the same way, so the open text is never on the disk.

/// What a text or a file is, by its first words. Works on the bytes: nothing of the key is turned into words, which could not be wiped.
enum TermKeyText {
    enum Kind: Equatable { case key(locked: Bool), pub, putty, none }
    static let most = 1 << 18

    static func kind(_ b: [UInt8]) -> Kind {
        let lines = b.split(maxSplits: 400, whereSeparator: { $0 == 10 || $0 == 13 }).map(trim)
        if lines.contains(where: { has($0, "PuTTY-User-Key-File-") }) { return .putty }
        guard let i = lines.firstIndex(where: isHead) else {
            let marks = ["ssh-", "ecdsa-sha2-", "sk-ssh-", "sk-ecdsa-", "-----BEGIN PUBLIC KEY-----", "-----BEGIN RSA PUBLIC KEY-----", "---- BEGIN SSH2 PUBLIC KEY ----"]
            return lines.first.map { l in marks.contains { has(l, $0) } } == true ? .pub : .none
        }
        if has(lines[i], "-----BEGIN ENCRYPTED ") { return .key(locked: true) }
        guard has(lines[i], "-----BEGIN OPENSSH ") else {
            return .key(locked: lines[i...].prefix(6).contains { has($0, "Proc-Type:") && $0.suffix(9).elementsEqual("ENCRYPTED".utf8) })
        }
        // Its first words are in the open: a mark, then the name of the cipher.
        let mark = Array("openssh-key-v1".utf8) + [0], body = Array(lines[(i + 1)...].prefix { !has($0, "-----") }.joined().prefix(64))
        guard let d = Data(base64Encoded: Data(body.prefix(body.count & ~3))).map(Array.init), d.count > mark.count + 8, d.starts(with: mark) else { return .key(locked: false) }
        return .key(locked: !d[mark.count...].starts(with: [0, 0, 0, 4] + Array("none".utf8)))
    }
    /// The key alone, as ssh wants it: nothing before or after it, no spaces round a line, a Return at the end. nil: there is no whole one.
    static func tidied(_ b: [UInt8]) -> [UInt8]? {
        var lines = b.split(whereSeparator: { $0 == 10 || $0 == 13 }).map(trim).filter { !$0.isEmpty }[...]
        guard let i = lines.firstIndex(where: isHead), let end = lines[i...].firstIndex(where: { has($0, "-----END ") && $0.suffix(16).elementsEqual("PRIVATE KEY-----".utf8) }) else { return nil }
        lines = lines[i...end]
        var out: [UInt8] = []
        out.reserveCapacity(b.count + 2)
        for l in lines {
            out += l; out.append(10)
            // The old kind has an empty line after its heading, and is not read without it.
            if has(l, "DEK-Info:") { out.append(10) }
        }
        return out
    }
    private static func trim(_ l: ArraySlice<UInt8>) -> ArraySlice<UInt8> { l.drop { $0 == 32 || $0 == 9 }.dropLast(l.reversed().prefix { $0 == 32 || $0 == 9 }.count) }
    private static func has(_ l: ArraySlice<UInt8>, _ s: String) -> Bool { l.starts(with: s.utf8) }
    private static func isHead(_ l: ArraySlice<UInt8>) -> Bool { has(l, "-----BEGIN ") && l.suffix(16).elementsEqual("PRIVATE KEY-----".utf8) }

    /// A plain file of a sensible size, whole.
    static func read(_ path: String) -> [UInt8]? {
        let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, s.st_size <= most else { return nil }
        var b = [UInt8](repeating: 0, count: Int(s.st_size)), at = 0
        while at < b.count {
            let n = b.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress! + at, $0.count - at) }
            guard n > 0 else { TermTyped.wipe(&b); return nil }
            at += n
        }
        return b
    }
    /// ssh passes over a key that others on this Mac can read.
    static func isOpen(_ path: String) -> Bool { var s = stat(); return stat(path, &s) == 0 && s.st_uid == getuid() && s.st_mode & 0o077 != 0 }
    static func shut(_ path: String) -> Bool { chmod(path, 0o600) == 0 }

    /// A place things do not stay in: another disk, a folder for things of the moment, the Bin.
    nonisolated(unsafe) static var isPassing: (String) -> Bool = { path in
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path, home = NSHomeDirectory()
        // The links above are taken out of /private too.
        if ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/", "/Volumes/", home + "/.Trash/", home + "/Library/Caches/"].contains(where: real.hasPrefix) { return true }
        var a = stat(), b = stat()
        return stat(real, &a) == 0 && stat(home, &b) == 0 && a.st_dev != b.st_dev
    }
}

/// A key held in memory between the paste and Save. Wiped when it is let go.
final class TermKeyHeld {
    private(set) var bytes: [UInt8]
    let name: String, locked: Bool
    init(_ b: [UInt8], name: String, locked: Bool) { bytes = b; self.name = name; self.locked = locked }
    deinit { TermTyped.wipe(&bytes) }
}

/// Asks macOS's ssh-keygen.
enum TermKeyCheck {
    /// `failed`: there was no answer at all.
    enum Answer: Equatable { case fits, wrong, unread, failed }
    private static let queue = DispatchQueue(label: "term.key", qos: .userInitiated)
    nonisolated(unsafe) static var patience = 20.0

    /// Whether this password opens it. An empty one tells whether ssh can read such a key at all: then the answer is `wrong` for a locked one.
    static func ask(_ key: TermKeyHeld, _ password: [UInt8], _ then: @escaping @MainActor (Answer) -> Void) {
        var word = password
        queue.async {
            let a = check(key.bytes, word)
            TermTyped.wipe(&word)
            DispatchQueue.main.async { MainActor.assumeIsolated { then(a) } }
        }
    }
    /// The same key with this password on it; nil: it did not work out.
    static func lock(_ key: TermKeyHeld, _ password: [UInt8], _ then: @escaping @MainActor (TermKeyHeld?) -> Void) {
        var word = password
        queue.async {
            let b = lock(key.bytes, word)
            TermTyped.wipe(&word)
            let new = b.map { TermKeyHeld($0, name: key.name, locked: true) }
            DispatchQueue.main.async { MainActor.assumeIsolated { then(new) } }
        }
    }
    static func check(_ key: [UInt8], _ password: [UInt8]) -> Answer {
        guard let r = run(["-y"], key, [password], back: false) else { return .failed }
        return r.code == 0 ? .fits : r.said.contains("incorrect passphrase") ? .wrong : .unread
    }
    static func lock(_ key: [UInt8], _ password: [UInt8]) -> [UInt8]? {
        guard !password.isEmpty, let r = run(["-p"], key, [password, password], back: true), r.code == 0 else { return nil }
        var made = r.made
        // Looked at before anything is kept: it is locked, and this password opens it.
        guard TermKeyText.kind(made) == .key(locked: true), check(made, password) == .fits else { TermTyped.wipe(&made); return nil }
        return made
    }

    /// `back`: what it writes to the file is wanted.
    private static func run(_ words: [String], _ key: [UInt8], _ answers: [[UInt8]], back: Bool) -> (code: Int32, said: String, made: [UInt8])? {
        var name = Array((NSTemporaryDirectory() + "term-key-XXXXXXXX").utf8CString)
        guard mkdtemp(&name) != nil else { return nil }   // only this user can enter it
        let folder = String(cString: name), pipe = folder + "/key"
        defer { unlink(pipe); rmdir(folder) }
        guard mkfifo(pipe, 0o600) == 0 else { return nil }
        let io = DispatchQueue(label: "term.key.io")
        nonisolated(unsafe) var said: [UInt8] = [], end: Int32?
        guard let p = TermPty(TermLaunch(path: "/usr/bin/ssh-keygen", arguments: ["ssh-keygen"] + words + ["-f", pipe], environment: ["PATH": "/usr/bin:/bin", "LC_ALL": "C"], folder: "/"), cols: 500, rows: 24, queue: io) else { return nil }
        p.onData = { b, n in if said.count < 1 << 16 { said += UnsafeBufferPointer(start: b, count: n) } }
        p.onEnd = { end = $0 }
        p.start()
        var serving = true, given = 0, seen = 0, made: [UInt8] = [], reader: Int32 = -1
        defer { if reader >= 0 { Darwin.close(reader) } }
        func drain() {
            guard reader >= 0 else { return }
            var b = [UInt8](repeating: 0, count: 4096)
            while case let n = Darwin.read(reader, &b, b.count), n > 0, made.count <= TermKeyText.most { made += b[..<n] }
        }
        let until = Date().addingTimeInterval(patience)
        while Date() < until {
            let (now, code) = io.sync { (said, end) }
            if let code { drain(); return (code, String(decoding: now, as: UTF8.self), made) }
            if serving, serve(pipe, key) { serving = false }
            drain()
            // Its question, each once, and only while nothing typed is shown.
            if given < answers.count, now.count > seen, now.suffix(2) == [58, 32], p.isHiding {
                // It opens the file anew after the answer: to read it again, or to write.
                if !back { serving = true } else if given == answers.count - 1, reader < 0 { reader = Darwin.open(pipe, O_RDONLY | O_NONBLOCK | O_CLOEXEC) }
                if p.fill(answers[given]) { given += 1; seen = now.count } else if !back { serving = false }
            }
            usleep(2000)
        }
        p.hangUpNow()
        TermTyped.wipe(&made)
        return nil
    }
    /// Hands the key to whoever has opened the pipe to read. False: nobody has yet.
    private static func serve(_ pipe: String, _ key: [UInt8]) -> Bool {
        let fd = Darwin.open(pipe, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        var at = 0, idle = 0
        while at < key.count, idle < 500 {
            let n = key.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + at, $0.count - at) }
            if n > 0 { at += n; idle = 0 } else if errno == EAGAIN || errno == EINTR { idle += 1; usleep(2000) } else { break }
        }
        return true
    }
}

/// The keys that were pasted, or came from a place things do not stay in. ssh takes a key only from a file, so each is one: in a folder of
/// the app's own, for this user alone, and left out of backups. Files of the person's own are never written here.
struct TermKeyVault {
    let folder: URL
    init(beside file: URL) { folder = file.deletingLastPathComponent().appendingPathComponent("terminal-keys", isDirectory: true) }

    private static func whole(_ path: String) -> String { (path as NSString).expandingTildeInPath }
    func isMine(_ path: String) -> Bool { !path.isEmpty && (Self.whole(path) as NSString).deletingLastPathComponent == folder.path }
    var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
            .map { (folder.appendingPathComponent($0).path as NSString).abbreviatingWithTildeInPath }
    }

    /// Its path, or nil: nothing was kept.
    func put(_ key: [UInt8], name: String) -> String? {
        guard ready() else { return nil }
        let plain = name.unicodeScalars.map { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0)) ? Character($0) : "-" }
        let word = String(String(plain).drop { $0 == "." || $0 == "-" }.prefix(60)), base = word.isEmpty ? "key" : word
        for n in 1...200 {
            let path = folder.appendingPathComponent(n == 1 ? base : "\(base)-\(n)").path
            if write(key, path) { return (path as NSString).abbreviatingWithTildeInPath }
            guard errno == EEXIST else { return nil }
        }
        return nil
    }
    private func ready() -> Bool {
        if mkdir(folder.path, 0o700) != 0 {
            guard errno == ENOENT || errno == EEXIST else { return false }
            if errno == ENOENT { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        }
        var s = stat()
        guard lstat(folder.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR, s.st_uid == getuid() else { return false }   // not a link to somewhere else
        guard s.st_mode & 0o077 == 0 || chmod(folder.path, 0o700) == 0 else { return false }
        var u = folder, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return true
    }
    /// Never over a file that is there.
    private func write(_ key: [UInt8], _ path: String) -> Bool {
        let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        let ok = key.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) } == key.count && fsync(fd) == 0
        Darwin.close(fd)
        if !ok { unlink(path); errno = EIO }
        return ok
    }

    /// Removes one of the app's own. What is answered brings it back, for as long as it is held.
    final class Gone {
        fileprivate let path: String
        fileprivate var key: [UInt8]
        fileprivate init(_ p: String, _ k: [UInt8]) { path = p; key = k }
        deinit { TermTyped.wipe(&key) }
    }
    func remove(_ path: String) -> Gone? {
        guard isMine(path), let k = TermKeyText.read(Self.whole(path)), unlink(Self.whole(path)) == 0 else { return nil }
        return Gone(Self.whole(path), k)
    }
    func restore(_ g: Gone) -> Bool { ready() && write(g.key, g.path) }
}
