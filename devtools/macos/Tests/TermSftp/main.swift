import Foundation
import Security
import Synchronization
// Files over SFTP, against macOS's own sftp-server on this Mac (no network), and against made-up answers.

var failures = 0, checks = 0
func check(_ c: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String, line: Int = #line) {
    checks += 1
    do { if try !c() { failures += 1; print("line \(line): \(m())") } } catch { failures += 1; print("line \(line): \(m()) threw \(error)") }
}
func trouble(_ body: () throws -> Void) -> FileTrouble? { do { try body(); return nil } catch { return error as? FileTrouble } }

let fm = FileManager.default, root = fm.temporaryDirectory.resolvingSymlinksInPath().path + "/term-sftp-\(UUID().uuidString)"
let here = root + "/mac", there = root + "/server"
for p in [here, there, there + "/logs/old", here + "/site/img"] { try fm.createDirectory(atPath: p, withIntermediateDirectories: true) }
defer { try? fm.removeItem(atPath: root) }
func put(_ path: String, _ d: Data) { fm.createFile(atPath: path, contents: d) }
func get(_ path: String) -> Data? { fm.contents(atPath: path) }
let big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 9) })
put(there + "/logs/app.log", big); put(there + "/logs/old/một.txt", Data("xin chào".utf8)); put(there + "/logs/empty", Data())
put(here + "/site/index.html", Data("<p>hi</p>".utf8)); put(here + "/site/img/a.bin", big.prefix(100_001)); put(here + "/note.txt", Data("new".utf8))
symlink("/etc/passwd", there + "/logs/secret"); symlink(there + "/logs", there + "/to-logs"); symlink("/nowhere", there + "/broken")

let server = TermLaunch(path: "/usr/libexec/sftp-server", arguments: ["sftp-server"], environment: [:])
func connect(_ l: TermLaunch = server) throws -> SftpLink { let s = SftpLink(l); try s.open(); return s }
func copy(_ way: FileCopy.Way, _ l: SftpLink, _ names: [String], from: String, to: String, over: Bool = false) -> FileCopy.State {
    let c = FileCopy(way, from: from, to: to, names: names.map { ($0, $0) }, over: over); c.run(l); return c.now
}

do {
    let l = try connect()
    check(try l.real(".").hasPrefix("/"), "where it starts")
    let all = try l.list(there).sorted { $0.name < $1.name }
    check(all.map(\.name) == ["broken", "logs", "to-logs"], "the list: \(all.map(\.name))")
    check(all[1].isFolder && !all[1].isLink && all[2].isLink && all[2].isFolder && all[0].isLink && !all[0].isFolder, "folders and links")
    let logs = try l.list(there + "/logs"), app = logs.first { $0.name == "app.log" }
    check(app?.size == 3_000_000 && abs(app!.modified!.timeIntervalSinceNow) < 60 && app!.mode == 0o644, "size, date and permissions")
    check(trouble { _ = try l.list(there + "/none") } == .missing, "a folder that is not there")
    check(trouble { _ = try l.look(there + "/none") } == .missing, "a file that is not there")

    var s = copy(.down, l, ["logs"], from: there, to: here)
    check(s.failed == 0 && s.skipped == 1 && s.files == 3 && s.allFiles == 3 && s.finished && s.bytes == s.all, "a folder came: \(s)")
    check(get(here + "/logs/app.log") == big && get(here + "/logs/old/một.txt") == Data("xin chào".utf8) && get(here + "/logs/empty") == Data(), "whole, with every letter")
    check(LocalFiles.look(here + "/logs/secret") == nil, "a link inside is left out")
    check(LocalFiles.look(here + "/logs/app.log")?.modified == app?.modified, "with its date")
    s = copy(.down, l, ["to-logs", "broken"], from: there, to: here)
    check(s.files == 0 && LocalFiles.look(here + "/to-logs") == nil, "a link to a folder, and one to nothing: \(s)")

    s = copy(.up, l, ["site", "note.txt"], from: here, to: there)
    check(s.failed == 0 && get(there + "/site/img/a.bin") == big.prefix(100_001) && get(there + "/note.txt") == Data("new".utf8), "a folder went: \(s)")
    put(there + "/note.txt", Data("old".utf8)); chmod(there + "/note.txt", 0o640)
    s = copy(.up, l, ["note.txt"], from: here, to: there)
    check(s.failed == 1 && s.why == .exists && get(there + "/note.txt") == Data("old".utf8), "nothing is replaced unasked: \(s)")
    s = copy(.up, l, ["note.txt"], from: here, to: there, over: true)
    check(s.failed == 0 && get(there + "/note.txt") == Data("new".utf8) && LocalFiles.look(there + "/note.txt")?.mode == 0o640, "replaced, with the permissions it had: \(s)")
    symlink(there + "/note.txt", there + "/link.txt"); put(here + "/link.txt", Data("by link".utf8))
    s = copy(.up, l, ["link.txt"], from: here, to: there, over: true)
    check(LocalFiles.look(there + "/link.txt")?.isLink == true && get(there + "/note.txt") == Data("by link".utf8), "a link stays one: \(s)")
    put(here + "/note.txt", Data("mine".utf8))
    s = copy(.down, l, ["note.txt"], from: there, to: here)
    check(s.why == .exists && get(here + "/note.txt") == Data("mine".utf8), "nor here")
    s = copy(.down, l, ["note.txt"], from: there, to: here, over: true)
    check(s.failed == 0 && get(here + "/note.txt") == Data("by link".utf8), "replaced here")
    s = copy(.down, l, ["../mac/note.txt", "a/b", ".."], from: there, to: here)
    check(s.failed == 3 && s.files == 0, "a name is not a path")

    try l.makeFolder(there + "/new"); check(trouble { try l.makeFolder(there + "/new") } != nil, "a folder twice")
    try l.rename(there + "/new", there + "/new 2"); check(LocalFiles.look(there + "/new 2")?.isFolder == true, "renamed")
    check(trouble { try l.rename(there + "/new 2", there + "/logs") } == .exists, "not onto another")
    try l.removeFolder(there + "/new 2"); try l.removeFile(there + "/broken")
    check(LocalFiles.look(there + "/new 2") == nil && LocalFiles.look(there + "/broken") == nil, "removed")
    chmod(there + "/logs/old", 0); check(trouble { _ = try l.list(there + "/logs/old") } == .forbidden, "no permission"); chmod(there + "/logs/old", 0o755)
    let left = ((fm.enumerator(atPath: root)?.allObjects as? [String]) ?? []).filter { $0.hasSuffix(".part") }
    check(left.isEmpty, "nothing half done is left: \(left)")

    // Stopped in the middle, on a slow line.
    let huge = there + "/huge"; fm.createFile(atPath: huge, contents: nil); truncate(huge, 40 << 30)
    let slow = TermLaunch(path: "/bin/sh", arguments: ["sh", "-c", "/usr/libexec/sftp-server | /usr/bin/perl -e 'while (sysread(STDIN, $b, 65536)) { syswrite(STDOUT, $b); select(undef, undef, undef, 0.005) }'"], environment: [:])
    let l2 = try connect(slow), c = FileCopy(.down, from: there, to: here, names: [("huge", "huge")], over: false)
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.8) { c.stop() }
    let t = Date(); c.run(l2)
    check(c.now.why == .stopped && Date().timeIntervalSince(t) < 6 && c.now.bytes > 0 && c.now.speed > 0 && c.now.left ?? 1 > 0, "stopped: \(c.now)")
    check(!((try? fm.contentsOfDirectory(atPath: here)) ?? []).contains { $0.hasPrefix(".huge") || $0 == "huge" }, "and tidied up")
    check(try l2.list(there).count > 2, "that connection is still good"); l2.stop()
    check(try l.list(there).count > 2, "the connection is still good")
    // Cut off from outside.
    let l3 = try connect(slow)
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { l3.stop() }
    s = copy(.down, l3, ["huge"], from: there, to: here); check(s.why == .stopped, "cut off: \(s)")
    // A folder removed with all in it; what its links lead to stays.
    try l.makeFolder(there + "/bin"); symlink(there + "/logs", there + "/bin/link"); put(there + "/bin/a", Data([1])); try l.makeFolder(there + "/bin/in")
    try sftpRemove(there + "/bin", l); check(LocalFiles.look(there + "/bin") == nil && get(there + "/logs/app.log") == big, "removed, and nothing beyond it")
    // Lost, then used again.
    let line = SftpLine(server, "test"); _ = try line.use { try $0.real(".") }; line.drop()
    check(try line.use { try $0.real("/") } == "/", "made again after it was lost")
    line.close(); check(trouble { _ = try line.use { try $0.real("/") } } == .stopped, "not after it was closed"); l.stop()
}

// What ssh is told, and what is made of its last words.
do {
    let a = SftpLink.launch(.server("web-1"), ssh: "/usr/bin/ssh")!, words = a.arguments.last!
    check(words.contains("BatchMode=yes") && words.hasSuffix("-s -- web-1 sftp") || words.hasSuffix("'-s' '--' 'web-1' 'sftp'"), "the command: \(words)")
    check(SftpLink.launch(.server("-oProxyCommand=x"), ssh: "ssh") == nil && SftpLink.launch(.local, ssh: "ssh") == nil, "no option in place of a name")
    func say(_ s: String) -> TermLaunch { TermLaunch(path: "/bin/sh", arguments: ["sh", "-c", s], environment: [:]) }
    if case .gone(let w)? = trouble({ _ = try connect(say("echo 'Host key verification failed.' >&2; exit 255")) }) { check(w == "Host key verification failed.", "why: \(w)") } else { check(false, "a refusal") }
    check(trouble { _ = try connect(TermLaunch(path: "/nowhere", arguments: ["x"], environment: [:])) } == .gone(""), "no ssh")
    // The steps are told apart from the last words, which are ssh's own.
    let lines = Mutex<[TermConnect]>([]), refused = SftpLink(SftpLink.launch(.server("quick-fail-refused.example"), ssh: CommandLine.arguments[1])!)
    refused.onStep = { c in lines.withLock { $0.append(c) } }
    check(trouble { try refused.open() } == .gone("ssh: connect to host quick-fail-refused.example port 22: Connection refused"), "only its last words")
    check(lines.withLock { $0.map(\.step) }.last == .reach && lines.withLock { $0.first?.step } == .unknown, "the steps: \(lines.withLock { $0.map(\.step) })")
    let noisy = try connect(say("echo 'Welcome back'; exec /usr/libexec/sftp-server")); check(try !noisy.list(there).isEmpty, "a login file that prints"); noisy.stop()
}

// A server that lies. Its answers are written ahead: the questions are numbered from 1.
do {
    func u32(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: v >> $0) } }
    func str(_ s: [UInt8]) -> [UInt8] { u32(s.count) + s }
    func pack(_ b: [UInt8]) -> [UInt8] { u32(b.count) + b }
    let hello = pack([2] + u32(3)), handle = { (id: Int) in pack([102] + u32(id) + str([1])) }, ok = { (id: Int, code: Int) in pack([101] + u32(id) + u32(code) + str([]) + str([])) }
    func fake(_ b: [UInt8]) throws -> SftpLink {
        let f = root + "/fake-\(UUID().uuidString)"; put(f, Data(b))
        return try connect(TermLaunch(path: "/bin/sh", arguments: ["sh", "-c", "cat '\(f)'; exec cat >/dev/null"], environment: [:]))
    }
    func names(_ id: Int, _ n: [[UInt8]], mode: Int = 0o100644) -> [UInt8] { pack([104] + u32(id) + u32(n.count) + n.flatMap { str($0) + str([]) + u32(4) + u32(mode) }) }
    let odd: [[UInt8]] = [Array("../../evil".utf8), Array("/etc/x".utf8), [0xFF, 0xFE], Array("a\0b".utf8), Array("ok".utf8), Array(".".utf8), Array("..".utf8), []]
    let l = try fake(hello + handle(1) + names(2, odd) + ok(3, 1) + ok(4, 0)), all = try l.list("/x")
    check(all.count == 6 && all.filter(\.usable).map(\.name) == ["ok"], "only plain names can be used: \(all)")
    l.stop()
    for (what, b) in [("a huge packet", hello + u32(1 << 30) + [104]), ("an empty one", hello + u32(0)), ("cut short", hello + pack([104] + u32(1) + u32(9))),
                      ("another's number", hello + pack([102] + u32(77) + str([1]))), ("more names than there are", hello + handle(1) + pack([104] + u32(2) + u32(0x7FFF_FFFF))),
                      ("a long handle", hello + pack([102] + u32(1) + str([UInt8](repeating: 1, count: 300)))), ("not an answer", hello + pack([105] + u32(1) + u32(0)))] {
        let l = try fake(b)
        check(trouble { _ = try l.list("/x") } == .garbled, what)
        l.stop()
    }
    // More bytes than were asked for.
    let attrs = pack([105] + u32(2) + u32(5) + u32(0) + u32(4) + u32(0o100644)), more = try fake(hello + handle(1) + attrs + pack([103] + u32(3) + str([1, 2, 3, 4, 5, 6])) + ok(4, 0))
    let fd = open(root + "/out", O_RDWR | O_CREAT, 0o600)
    check(trouble { _ = try more.read("/x", into: fd) { _ in true } } == .garbled, "more than was asked for"); more.stop(); close(fd)
    check(FileItem.readable("a\u{202E}gpj.exe\n") == "a\u{FFFD}gpj.exe\u{FFFD}", "a name that would read backwards")
    check(trouble { _ = try fake([UInt8](repeating: 65, count: 100_000)) } == .garbled, "no server at all")
}

check(FileCopy.free("a.txt", among: ["A.txt", "a 2.txt"]) == "a 3.txt" && FileCopy.free(".env", among: [".env"]) == ".env 2" && FileCopy.free("x", among: []) == "x" && FileCopy.free("b.tar.gz", among: ["b.tar.gz"]) == "b.tar 2.gz", "a free name")

// By password: only one that is kept, only once, and it never waits for anybody. A keychain of this run alone, made-up servers.
var own: SecKeychain?
check(SecKeychainCreate(root + "/own.keychain", 4, "test", false, nil, &own) == errSecSuccess, "a keychain of its own")
if let own {
    TermSafe.file = own; TermSafe.service = "local.devtools.test.\(getpid())"; TermPass.isSSH = { _ in true }
    func at(_ host: String, _ password: String?) -> (SftpLink, TermPassKey) {
        let k = TermSession.Kind.saved(TermServer(id: host, name: host, address: "quick-\(host).example", user: "deploy")), key = TermPassKey(k)!
        if let password { check(TermSafe.keep(key.id, Array(password.utf8), place: key.place), "kept") }
        return (SftpLink(SftpLink.launch(k, ssh: CommandLine.arguments[1])!, key: key), key)
    }
    let results = Mutex<[String: String]>([:]), group = DispatchGroup()
    let all = [("ask-password", "demo"), ("ask-server", "demo"), ("ask-password-wrong", "wr0ng-one"), ("ask-password-none", nil), ("ask-phrase", "demo"), ("ask-code", "demo"), ("ask-new", "demo"), ("ask-jump", "demo")].map { ($0.0, at($0.0, $0.1)) }
    let began = Date()
    for (name, a) in all {
        DispatchQueue.global().async(group: group) {
            let t = trouble { try a.0.open(); let list = try a.0.list(there); results.withLock { $0[name] = list.contains { $0.name == "logs" } ? "files" : "empty" } }
            if let t { results.withLock { $0[name] = "\(t)" } }
        }
    }
    check(group.wait(timeout: .now() + 30) == .success, "nobody waits for an answer that does not come: \(results.withLock { $0 })")
    let got = results.withLock { $0 }
    check(got["ask-password"] == "files" && got["ask-server"] == "files", "in, with the password that is kept: \(got)")
    for n in ["ask-password-wrong", "ask-password-none", "ask-phrase", "ask-code", "ask-new", "ask-jump"] { check(got[n]?.hasPrefix("gone") == true && got[n]?.contains("wr0ng") == false, "\(n) is turned down: \(got[n] ?? "no answer")") }
    check(got["ask-password-wrong"]?.lowercased().contains("permission denied") == true && TermSafe.isRefused(all[2].1.1.id) && !TermSafe.isRefused(all[0].1.1.id), "and a wrong one is not tried again")
    check(Date().timeIntervalSince(began) < 20, "soon")
    all.forEach { $0.1.0.stop() }
    // The same with a key file that has a password.
    func keyed(_ host: String, _ phrase: String?, _ password: String?) -> SftpLink {
        let f = root + "/key-" + host; put(f, Data(host.utf8)); if let phrase { check(TermSafe.keep(TermPassKey.id(file: f), Array(phrase.utf8), place: TermKeyFile(f)!.stamp), "kept") }
        var s = TermServer(id: host, name: host, address: "quick-\(host).example", user: "deploy"); s.key = f
        let k = TermSession.Kind.saved(s), key = TermPassKey(k)!; if let password { check(TermSafe.keep(key.id, Array(password.utf8), place: key.place), "kept") }
        return SftpLink(SftpLink.launch(k, ssh: CommandLine.arguments[1])!, key: key)
    }
    let files = [("phrase-a", "key demo", nil), ("phrase-b", "wr0ng-one", nil), ("phrase-c", nil, "demo"), ("phrase-d", "wr0ng-one", "demo"), ("phrase-e", nil, nil), ("phrase-both", "key demo", "demo")].map { ($0.0, keyed($0.0, $0.1, $0.2)) }
    for (name, l) in files { DispatchQueue.global().async(group: group) { let t = trouble { try l.open(); _ = try l.list(there); results.withLock { $0[name] = "files" } }; if let t { results.withLock { $0[name] = "\(t)" } } } }
    check(group.wait(timeout: .now() + 30) == .success, "nobody waits"); let with = results.withLock { $0 }
    for n in ["phrase-a", "phrase-c", "phrase-d", "phrase-both"] { check(with[n] == "files", "\(n): in: \(with[n] ?? "no answer")") }
    for n in ["phrase-b", "phrase-e"] { check(with[n]?.hasPrefix("gone") == true, "\(n): turned down: \(with[n] ?? "no answer")") }
    check(TermSafe.isRefused(TermPassKey.id(file: root + "/key-phrase-b")) && !TermSafe.isRefused(TermPassKey.id(file: root + "/key-phrase-a")), "a wrong one is not tried again")
    files.forEach { $0.1.stop() }
    SecKeychainDelete(own)
}

print(failures == 0 ? "OK — \(checks) file transfer checks passed" : "\(failures)/\(checks) file transfer checks FAILED")
exit(failures == 0 ? 0 : 1)
