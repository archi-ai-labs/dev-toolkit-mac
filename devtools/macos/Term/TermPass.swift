import CryptoKit
import Darwin
import Foundation

// Fills in a server's password when `ssh` asks for it. No helper program and nothing in the environment: ssh asks on the terminal, as it
// always does, and it is answered there. What a server prints can look like that question, so the words alone never count. ssh must have
// said on its own private pipe that this server's key is the known one and that it is signing in with a password now, the terminal must
// be hiding what is typed, and the program in front must be macOS's own ssh. Once the shell is open nothing is filled in any more.

/// A private key file on this Mac, only as far as it is needed to know whether it has a password, and whether it is still the same file.
/// Nothing of it is kept but a hash, sealed in with its password.
struct TermKeyFile: Equatable {
    let isLocked: Bool, stamp: String
    init?(_ path: String) {
        let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, s.st_size <= 1 << 18, let d = try? h.readToEnd() else { return nil }
        stamp = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
        isLocked = Self.locked(String(decoding: d, as: UTF8.self))
    }
    static func locked(_ text: String) -> Bool {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let i = lines.firstIndex(where: { $0.hasPrefix("-----BEGIN ") && $0.hasSuffix("PRIVATE KEY-----") }) else { return false }
        if lines[i] == "-----BEGIN ENCRYPTED PRIVATE KEY-----" { return true }
        guard lines[i] == "-----BEGIN OPENSSH PRIVATE KEY-----" else { return lines[i...].contains { $0.hasPrefix("Proc-Type:") && $0.hasSuffix("ENCRYPTED") } }
        // Its first words are in the open: a mark, then the name of the cipher.
        let body = lines[(i + 1)...].prefix { !$0.hasPrefix("-----") }.joined(), mark = Array("openssh-key-v1".utf8) + [0]
        guard let d = Data(base64Encoded: String(body.prefix(64))).map(Array.init), d.count > mark.count + 8, d.starts(with: mark) else { return false }
        return !d[mark.count...].starts(with: [0, 0, 0, 4] + Array("none".utf8))
    }
}

/// Whose password it is.
struct TermPassKey: Equatable {
    var id: String
    /// Where it is for: the address, user and port of a saved server. Empty for a name of ~/.ssh/config, whose place only ssh knows.
    var place = ""
    /// The password of a key file, whichever server it is for. It is for the file as it is now: another one in its place does not get it.
    init(file path: String, stamp: String) { id = Self.id(file: path); place = stamp }
    static func id(file path: String) -> String {
        let real = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath().path
        return "key:" + (real.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? real)
    }
    fileprivate var server: TermServer?
    var file: String { server.map { ($0.key as NSString).expandingTildeInPath } ?? "" }
    init?(_ k: TermSession.Kind) {
        switch k {
        case .local: return nil
        case .server: id = k.id
        case .saved(let s): id = k.id; place = s.place; server = s
        }
    }
    /// ssh is going to the very place that the form has, and ~/.ssh/config has not led it elsewhere.
    func same(_ t: TermSign.Target) -> Bool {
        guard let s = server else { return false }
        return t.host == s.address.lowercased() && (s.user.isEmpty || s.user == t.user) && (s.port.isEmpty || s.port == t.port)
    }
}

/// How the signing in goes, from the lines ssh writes to its pipe.
struct TermSign: Equatable {
    struct Target: Equatable { var user = "", host = "", port = ""; var words: String { user + "@" + host + ":" + port } }
    enum Way: Equatable { case none, password, asked, key, other }
    /// Why the key file that the form has did not let the person in.
    enum KeyFault: Equatable { case refused, open, unread, phrase, missing, unwanted }
    /// ssh's own number: a server can have its words told on the pipe, but does not know this.
    var pid: pid_t?
    private(set) var target: Target?, known = false, new = false, way = Way.none, partly = false
    /// Signed in, and how. From here on nothing is ssh's question.
    private(set) var over = false, by = ""
    private(set) var key: KeyFault?
    /// ssh is about to open the key file, so a question for its password is ssh's own; how often one was wrong; and a key has let the person in.
    private(set) var opens = false, bad = 0, keyed = false
    /// The key file as ssh was given it. ssh also tries others by itself, and those are no news.
    var file = "" { didSet { if !file.isEmpty, !FileManager.default.fileExists(atPath: file) { key = .missing } } }   // ssh says so before it has its pipe

    mutating func follow(_ file: String, _ function: String, _ pid: pid_t?, _ s: String) {
        // Any sign of a key that is new or not right counts, whoever says it.
        if ["Permanently added", "authenticity of host", "Failed to add", "HOST IDENTIFICATION HAS CHANGED", "man-in-the-middle"].contains(where: s.contains) { new = true }
        guard self.pid == nil || pid == self.pid else { return }
        switch (file, function) {
        case ("sshconnect.c", "ssh_login") where s.hasPrefix("Authenticating to "):
            // `web.example:22 as 'deploy'`
            let rest = s.dropFirst(18)
            guard target == nil, let a = rest.range(of: " as '", options: .backwards), rest.hasSuffix("'"), let c = rest[..<a.lowerBound].lastIndex(of: ":") else { return }
            target = Target(user: String(rest[a.upperBound...].dropLast()), host: String(rest[..<c]), port: String(rest[rest.index(after: c)..<a.lowerBound]))
        case ("sshconnect.c", "verify_host_key") where s.hasPrefix("Server host key: "): known = false   // what was said before the key came is worth nothing
        case ("sshconnect.c", "check_host_key") where s.hasPrefix("Host '") && s.contains("' is known and matches the "): known = true
        case ("sshconnect2.c", "authmethod_get") where s.hasPrefix("Next authentication method: "):
            way = switch s.dropFirst(28) { case "password": .password; case "keyboard-interactive": .asked; case "publickey": .key; default: .other }
        case ("sshconnect2.c", _), ("sshconnect.c", _):
            if s.hasPrefix("Authenticated using "), s.hasSuffix("with partial success.") { if s.contains("\"publickey\"") { keyed = true } else { partly = true } } else if s.hasPrefix("Authenticated to ") {
                over = true
                by = s.components(separatedBy: " using \"").last.map { String($0.prefix { $0 != "\"" }) } ?? ""
                if by == "publickey" { keyed = true }
            }
        default: break
        }
        follow(key: function, s)
    }
    private mutating func follow(key function: String, _ s: String) {
        guard !file.isEmpty, !over else { opens = false; return }
        if s.hasPrefix("Server accepts key: \(file) ") || s == "Trying private key: \(file)" { opens = way == .key
        } else if ["Server accepts key: ", "Trying private key: ", "Offering public key: ", "Next authentication method: ", "Authentications that can continue: ", "Authenticated using "].contains(where: s.hasPrefix) { opens = false }
        if function == "load_identity_file", s.hasPrefix("bad passphrase given") { bad += 1; key = .phrase }
        if s.hasPrefix("Load key \"\(file)\": ") {
            key = s.hasSuffix("bad permissions") ? .open : s.contains("incorrect passphrase") ? .phrase : .unread
        } else if s.hasPrefix("Offering public key: \(file) ") { key = .refused   // until the server says otherwise
        } else if s.hasPrefix("Server accepts key: \(file) ") { key = nil
        } else if key == nil, s.hasPrefix("Authentications that can continue: "), !s.contains("publickey"), !partly, !keyed { key = .unwanted }
    }
    /// The line the cursor is on is ssh's question for this server's password: its own words, or the usual ones of a server that asks
    /// by itself. A code, a new password, or the passphrase of a key is asked in other words.
    func asks(_ line: String) -> Bool {
        guard !over, let t = target else { return false }
        switch way {
        case .password: return line == "\(t.user)@\(t.host)'s password: "
        case .asked: return ["(\(t.user)@\(t.host)) password:", "(\(t.user)@\(t.host)) password: "].contains { $0.caseInsensitiveCompare(line) == .orderedSame }
        case .none, .key, .other: return false
        }
    }
    /// ssh's question for the password of the key file, in its own words: of a long path it shows the first hundred bytes.
    func isPhrase(_ line: [UInt8]) -> Bool { !file.isEmpty && line == Array("Enter passphrase for key '".utf8) + file.utf8.prefix(100) + Array("': ".utf8) }
}

/// Listens to one connection until its shell is there. Everything on the queue the program is read on, but `on…`, which are called on the
/// main thread.
final class TermPass {
    enum News: Equatable { case wrong, stranger, elsewhere, locked
        /// A password is asked for although a key was chosen: why, and for which user.
        case key(TermSign.KeyFault, user: String)
        /// It is the key file that has a password, not the server.
        case phrase
        /// Why the one that is kept for the file was not used.
        case phraseWrong, phraseChanged, phraseStranger
    }
    static let most = 512
    /// The program that asks is macOS's own ssh. A test has another one.
    nonisolated(unsafe) static var isSSH: (pid_t) -> Bool = { pid in
        var path = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &path, UInt32(path.count)) > 0 && String(cString: path) == "/usr/bin/ssh"
    }
    let key: TermPassKey
    private let queue: DispatchQueue
    private weak var pty: TermPty?
    private var line: [UInt8] = [], sign = TermSign()
    /// Counts the questions, so that an answer that comes late is not given to another one.
    private var asked = 0, tried = false, sent = false, told = false, over = false, phrased = false
    /// The one that was filled in was right, and the server wants another one after it: that one is the person's to type, each time.
    private var half = false
    private var typed: TermTyped?, ready: [UInt8]?
    /// The same for the password of the key file. `inFile`: it is what was asked for last.
    private var file = (tried: false, sent: false, told: false), word: [UInt8]?, inFile = false
    /// Why the password that is kept was not used.
    var onNews: (News) -> Void = { _ in }
    /// The person typed one, and the server took it. `said`: where that was, in ssh's words.
    var onTyped: (_ password: [UInt8], _ said: String) -> Void = { _, _ in }
    /// The person typed the password of the key file, and it opened it.
    var onPhrase: (_ password: [UInt8], _ file: TermPassKey) -> Void = { _, _ in }
    /// The question is for the person after all.
    var onShow: () -> Void = {}
    /// Nobody is there to answer: the first question that is not filled in is the end.
    var onStuck: (() -> Void)?

    init(_ key: TermPassKey, _ queue: DispatchQueue) { self.key = key; self.queue = queue }
    func watch(_ p: TermPty) { pty = p }
    var pid: pid_t? { pty?.pid }

    func follow(_ s: TermSign) {
        guard !over else { return }
        let bad = s.bad > sign.bad
        sign = s
        if bad { TermTyped.wipe(&word); if file.sent, !file.told { refusedFile() } }
        guard s.over else { return }
        over = true; line = []
        if s.keyed, let w = word, let f = TermKeyFile(s.file) { let k = TermPassKey(file: s.file, stamp: f.stamp); DispatchQueue.main.async { [self] in onPhrase(w, k) } }
        TermTyped.wipe(&word)
        if !half, let p = ready, ["password", "keyboard-interactive"].contains(s.by), let t = s.target { DispatchQueue.main.async { [self] in onTyped(p, t.words) } }
        forget()
    }
    private func forget() { typed?.wipe(); typed = nil; TermTyped.wipe(&ready) }

    /// Told of what the program shows. True: a question that is being answered here, so there is nothing for the person to do.
    func heard(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard !over else { return false }
        if let i = bytes.lastIndex(where: { $0 == 10 || $0 == 13 }) { line = Array(bytes[(i + 1)...].suffix(1024)) } else { line = Array((line + bytes).suffix(1024)) }
        guard !line.isEmpty else { return false }
        guard let pty, pty.isHiding, TermPass.isSSH(pty.pid) else { return false }
        guard sign.asks(String(decoding: line, as: UTF8.self)) else {
            if sign.isPhrase(line) {
                if sign.opens { line = []; return askFile() }
                sayFile(.phrase)   // another ssh, on the way to this server
            }
            if let onStuck { onStuck() }   // hidden, and not the password: a passphrase, a code
            return false
        }
        line = []
        return ask()
    }
    private func ask() -> Bool {
        asked += 1; inFile = false
        forget()
        if sent, !told { if sign.partly { half = true; told = true } else { refused() } }
        typed = TermTyped()
        guard !tried else { onStuck?(); return false }
        tried = true
        guard TermSafe.has(key.id), !TermSafe.isRefused(key.id) else { return no(nil) }
        guard sign.known, !sign.new, let t = sign.target else { return no(.stranger) }
        let n = asked, key = key
        TermSafe.queue.async { [weak self] in
            var found = TermSafe.read(key.id, place: key.place, said: t.words, same: key.same(t))
            guard let self else { return found.wipe() }
            self.queue.async { self.give(&found, n) }
        }
        return true
    }
    private func give(_ f: inout TermSafe.Found, _ n: Int) {
        defer { f.wipe() }
        guard n == asked, !over, !told else { return }
        switch f {
        case .value(let p):
            sent = pty?.fill(p) == true
            if sent { typed = nil } else { _ = no(nil); onShow() }
        case .none: _ = no(nil); onShow()
        case .elsewhere: _ = no(.elsewhere); onShow()
        case .locked: _ = no(.locked); onShow()
        }
    }
    private func no(_ n: News?) -> Bool {
        told = true
        if let n = n ?? sign.key.map({ .key($0, user: sign.target?.user ?? "") }) { DispatchQueue.main.async { [self] in onNews(n) } }
        onStuck?(); return false
    }
    private func refused() { told = true; TermSafe.refuse(key.id); DispatchQueue.main.async { [self] in onNews(.wrong) } }

    // The key file: ssh opens it here on this Mac, and its password goes no further than that.

    private func sayFile(_ n: News) { guard !phrased || n != .phrase else { return }; phrased = true; DispatchQueue.main.async { [self] in onNews(n) } }
    private func refusedFile() { file.told = true; TermSafe.refuse(TermPassKey.id(file: sign.file)); sayFile(.phraseWrong) }
    private func askFile() -> Bool {
        asked += 1; inFile = true
        forget(); TermTyped.wipe(&word)
        if file.sent, !file.told { refusedFile() }
        typed = TermTyped()
        guard !file.tried else { return noFile(nil) }
        file.tried = true
        let id = TermPassKey.id(file: sign.file)
        guard TermSafe.has(id), !TermSafe.isRefused(id) else { return noFile(.phrase) }
        guard sign.known, !sign.new else { return noFile(.phraseStranger) }
        readFile()
        return true
    }
    private func readFile() {
        let n = asked, path = sign.file
        TermSafe.queue.async { [weak self] in
            var found = TermKeyFile(path).map { let k = TermPassKey(file: path, stamp: $0.stamp); return TermSafe.read(k.id, place: k.place, said: "", same: true) } ?? .none
            guard let self else { return found.wipe() }
            self.queue.async { self.giveFile(&found, n) }
        }
    }
    private func giveFile(_ f: inout TermSafe.Found, _ n: Int) {
        defer { f.wipe() }
        guard n == asked, !over, !file.told, typed?.isEmpty == true, sign.opens, let pty, TermPass.isSSH(pty.pid) else { return }
        let why: News
        switch f {
        case .value(let p):
            file.sent = pty.fill(p)
            if file.sent { typed = nil; return }
            why = .phrase
        case .none: why = .phrase
        case .elsewhere: why = .phraseChanged
        case .locked: why = .locked
        }
        if !noFile(why) { onShow() }
    }
    /// It is the person's to type. Where nobody is there, ssh goes on without the key if the server's own password is kept.
    private func noFile(_ n: News?) -> Bool {
        file.told = true
        if let n { sayFile(n) }
        guard let onStuck else { return false }
        if TermSafe.has(key.id), !TermSafe.isRefused(key.id), pty?.fill([]) == true { typed = nil; return true }
        onStuck(); return false
    }
    /// Its password is kept now: a question for it that still stands open, with nothing typed, is answered.
    func again(_ id: String) {
        queue.async { [self] in
            guard !over, inFile, typed?.isEmpty == true, !file.sent, sign.opens, sign.known, !sign.new, TermPassKey.id(file: sign.file) == id else { return }
            asked += 1; file.told = false
            readFile()
        }
    }
    /// There is something to answer with where nobody can be asked.
    static func canAnswer(_ k: TermPassKey) -> Bool { ([k.id] + (k.file.isEmpty ? [] : [TermPassKey.id(file: k.file)])).contains { TermSafe.has($0) && !TermSafe.isRefused($0) } }

    /// What the person types at that question, and only there: kept until the server has said yes or no.
    func typed(_ bytes: [UInt8]) {
        guard !over, typed != nil else { return }
        // They were quicker than the keychain.
        if inFile { if !file.sent, !file.told { file.told = true; onShow() } } else if !sent, !told { told = true; onShow() }
        if typed!.add(bytes) { if inFile { word = typed!.word } else { ready = typed!.word }; typed!.wipe(); typed = nil }
    }
    /// ssh is gone. `denied`: the server took nothing that it was given.
    func end(denied: Bool) {
        if !over, denied, sent, !told { refused() }
        over = true; line = []; forget(); TermTyped.wipe(&word)
    }
}

/// A line typed where nothing is shown, as the terminal hands it on.
struct TermTyped {
    private var bytes: [UInt8] = [], spoiled = false
    var isEmpty: Bool { bytes.isEmpty && !spoiled }
    /// nil: nothing that could be kept.
    var word: [UInt8]? { spoiled || bytes.isEmpty || bytes.count > TermPass.most || String(validating: bytes, as: UTF8.self) == nil ? nil : bytes }
    /// True: the line is finished.
    mutating func add(_ b: [UInt8]) -> Bool {
        for c in b {
            switch c {
            case 10, 13: return true
            case 127, 8: while let l = bytes.popLast(), l & 0xC0 == 0x80 {}   // a whole letter
            case 21: Self.wipe(&bytes)
            case 0..<32: spoiled = true
            default: if bytes.count <= TermPass.most { bytes.append(c) }
            }
        }
        return false
    }
    mutating func wipe() { Self.wipe(&bytes) }
    static func wipe(_ b: inout [UInt8]) { b.withUnsafeMutableBytes { if let p = $0.baseAddress { _ = memset_s(p, $0.count, 0, $0.count) } }; b = [] }
    static func wipe(_ b: inout [UInt8]?) { if b != nil { var x: [UInt8] = []; swap(&x, &b!); wipe(&x); b = nil } }
}
extension TermSafe.Found { mutating func wipe() { if case .value(var p) = self { self = .none; TermTyped.wipe(&p) } } }
