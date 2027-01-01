import Foundation
import Security

// Passwords of servers: kept in a keychain file made for this run (never the login keychain), and filled in where a pretend ssh asks
// (Tests/TermPty/fake-ssh.sh). All of them are made up. No network.

setvbuf(stdout, nil, _IOLBF, 0)
var failures = 0, checks = 0
let patience = Double(ProcessInfo.processInfo.environment["PATIENCE"] ?? "") ?? 12
let part = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""   // one part alone; all of them when none is named
func check(_ c: @autoclosure () -> Bool, _ m: @autoclosure () -> String, line: Int = #line) { checks += 1; if !c() { failures += 1; print("FAIL (line \(line)): \(m())") } }
func until(_ seconds: Double = patience, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if done() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return done()
}
func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }
let fm = FileManager.default, home = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("term-pass-\(UUID().uuidString)")
try! fm.createDirectory(at: home, withIntermediateDirectories: true)
func leave() -> Never {
    if let k = TermSafe.file { SecKeychainDelete(k) }
    try? fm.removeItem(at: home)
    print(failures == 0 ? "OK — \(checks) terminal password checks passed" : "\(failures)/\(checks) terminal password checks FAILED")
    exit(failures == 0 ? 0 : 1)
}
let lockWord = "only-for-this-run"
var made: SecKeychain?
check(SecKeychainCreate(home.appendingPathComponent("own.keychain").path, UInt32(lockWord.utf8.count), lockWord, false, nil, &made) == errSecSuccess, "a keychain of its own")
guard let made else { leave() }   // the login keychain is never used in its place
TermSafe.file = made; TermSafe.service = "local.devtools.test.\(getpid())"
func unlock() { SecKeychainUnlock(made, UInt32(lockWord.utf8.count), lockWord, true) }

// What is kept, and for where.
if part.isEmpty || part == "1" {
let web = "saved:web", place = "deploy@web.example:22"
for enclave in Set([TermSafe.hasEnclave, false]) {
    TermSafe.hasEnclave = enclave
    check(!TermSafe.has(web) && TermSafe.read(web, place: place, said: "x", same: true) == .none, "nothing yet")
    check(TermSafe.keep(web, bytes("món quà 1"), place: place) && TermSafe.has(web) && TermSafe.kept() == [web], "kept")
    check(TermSafe.read(web, place: place, said: "x", same: true) == .value(bytes("món quà 1")), "and read")
    check(TermSafe.read(web, place: "deploy@evil.example:22", said: "x", same: true) == .elsewhere, "not for another place")
    check(TermSafe.read(web, place: place, said: "x", same: false) == .elsewhere, "nor where ssh was led elsewhere")
    check(TermSafe.keep(web, bytes("two"), place: place, said: "deploy@10.0.0.1:22") && TermSafe.kept().count == 1, "in place of the first")
    check(TermSafe.read(web, place: place, said: "deploy@10.0.0.1:22", same: false) == .value(bytes("two")) && TermSafe.read(web, place: place, said: "deploy@10.0.0.2:22", same: true) == .elsewhere, "where it was typed")
    TermSafe.refuse(web); check(TermSafe.isRefused(web), "refused"); _ = TermSafe.keep(web, bytes("three"), place: place); check(!TermSafe.isRefused(web), "a new one is tried again")
    let gone = TermSafe.remove(web); check(gone != nil && !TermSafe.has(web), "removed")
    check(TermSafe.restore(gone!) && TermSafe.read(web, place: place, said: "", same: true) == .value(bytes("three")), "and back")
    SecKeychainLock(made)
    check(TermSafe.read(web, place: place, said: "", same: true) == .locked && !TermSafe.keep(web, bytes("four"), place: place), "locked: no answer, no dialog")
    unlock(); check(TermSafe.read(web, place: place, said: "", same: true) == .value(bytes("three")), "the old one is as it was")
    let raw = (try? Data(contentsOf: home.appendingPathComponent("own.keychain-db"))) ?? (try? Data(contentsOf: home.appendingPathComponent("own.keychain"))) ?? Data()
    check(!raw.isEmpty && raw.range(of: Data("three".utf8)) == nil, "not to be read in the file")
    TermSafe.remove(web)
}
}

// How a typed line becomes a password.
do {
    func typed(_ s: [UInt8]...) -> String? { var t = TermTyped(); for b in s { if t.add(b) { return t.word.map { String(decoding: $0, as: UTF8.self) } } }; return "unfinished" }
    check(typed(bytes("ab"), bytes("c\r")) == "abc" && typed(bytes("ặb"), [127, 127], bytes("x\r")) == "x" && typed(bytes("no\u{15}yes\r")) == "yes", "letters, Backspace, Ctrl-U")
    check(typed(bytes("\r")) == nil && typed(bytes("a\u{1b}[Ab\r")) == nil && typed([0xFF, 13]) == nil && typed([UInt8](repeating: 65, count: 600) + [13]) == nil && typed(bytes("a")) == "unfinished", "nothing, an arrow, no text, too long")
}

// ssh asks.
let ssh = home.appendingPathComponent("fake-ssh.sh").path, spy = ssh + ".spy"
try! fm.copyItem(atPath: CommandLine.arguments[1], toPath: ssh); chmod(ssh, 0o755); fm.createFile(atPath: spy, contents: nil)
let real = TermPass.isSSH
check(!real(getpid()), "this is not ssh")
TermPass.isSSH = { _ in true }

final class Seen { var news: [TermPass.News] = [], typed: [(String, String)] = [], phrases: [(String, TermPassKey)] = [], spoke = false, ran: [String] = [] }
var open: [TermSession] = []
extension TermSession { var all: String { with { TermSelection(from: TermSpot(row: $0.firstRow, col: 0), to: TermSpot(row: $0.screenTop + $0.rows - 1, col: $0.cols)) }.pipe(text) } }
extension TermSelection { func pipe(_ f: (TermSelection) -> String) -> String { f(self) } }
/// `password`: what is kept for it; the pretend server takes `demo`.
func dial(_ host: String, _ password: String? = "demo", config: Bool = false, change: ((inout TermServer) -> Void)? = nil) -> (TermSession, Seen) {
    var s = TermServer(id: "\(open.count)", name: host, address: "quick-\(host).example", user: "deploy")
    let old = TermSession.Kind.saved(s); change?(&s)
    let kind = config ? TermSession.Kind.server(s.address) : .saved(s)
    if let password { check(TermSafe.keep(kind.id, bytes(password), place: config ? "" : TermPassKey(old)!.place, said: config ? "demo@\(s.address):22" : nil), "kept for \(host)") }
    let t = TermSession(kind, config ? TermLaunch.server(s.address, ssh: ssh)! : TermLaunch.server(s, ssh: ssh)!), seen = Seen()
    t.onNews = { seen.news.append($0) }; t.onTyped = { seen.typed.append((String(decoding: $0, as: UTF8.self), $1)) }; t.onPhrase = { seen.phrases.append((String(decoding: $0, as: UTF8.self), $1)) }; t.records = true; t.onRan = { seen.ran.append($0) }
    t.onChange = { [weak t] in if t?.connect?.spoke == true { seen.spoke = true } }
    open.append(t)
    check(t.start(), "\(host) starts")
    return (t, seen)
}
func prompts(_ s: TermSession) -> Int { s.all.components(separatedBy: "assword:").count - 1 }
func isIn(_ s: TermSession) -> Bool { s.connect == nil && s.all.contains("demo$") }
/// Nothing was sent: an empty line of ours is all it gets.
func untouched(_ s: TermSession, _ what: String, line: Int = #line) {
    check(until { ["assword:", " code:", "':", "for deploy:"].contains(where: s.all.contains) }, "\(what) asks: \(s.all)", line: line)
    _ = until(0.4) { false }
    s.send("\r"); check(until { s.all.contains("got:[]") }, "\(what): \(s.all)", line: line)
}

if part.isEmpty || part == "1" {   // side by side
    let right = dial("ask-password"), kbd = dial("ask-server"), config = dial("ask-password-config", config: true), wrong = dial("ask-password-wrong", "wr0ng-one"), code = dial("ask-code")
    let none = dial("ask-password-none", nil), new = dial("ask-new"), moved = dial("ask-password-moved") { $0.port = "2222" }, sudo = dial("say-sudo"), jump = dial("ask-jump")

    for (s, n) in [(right, "a password"), (kbd, "a server that asks by itself"), (config, "a name of ~/.ssh/config")] {
        check(until { isIn(s.0) } && s.1.news.isEmpty && s.1.typed.isEmpty && !s.1.spoke && prompts(s.0) == 1, "\(n) is filled in, nothing to do: \(s.0.all) \(s.1.news)")
    }
    // Wrong: once, then the person, whose own is offered.
    check(until { prompts(wrong.0) == 2 && wrong.1.news == [.wrong] }, "wrong, once: \(wrong.0.all) \(wrong.1.news)"); _ = until(0.4) { false }
    check(prompts(wrong.0) == 2 && wrong.1.spoke && TermSafe.isRefused(wrong.0.kind.id), "and not again: \(wrong.0.all)")
    wrong.0.send("dem"); wrong.0.send("ox\u{7f}\r"); check(until { isIn(wrong.0) && wrong.1.typed.count == 1 } && wrong.1.typed[0] == ("demo", "deploy@quick-ask-password-wrong.example:22"), "the one that was typed: \(wrong.1.typed)")
    wrong.0.send("exit\r"); check(until { wrong.0.ended != nil } && wrong.0.start() && until { prompts(wrong.0) == 3 }, "the next time"); _ = until(0.4) { false }
    check(prompts(wrong.0) == 3 && wrong.1.news.count == 1, "it is not even tried: \(wrong.0.all)")
    // A code after it is the person's.
    check(until { code.0.all.contains("Verification code:") }, "then a code: \(code.0.all)"); _ = until(0.3) { false }
    check(code.1.spoke && code.0.isConnecting, "which waits for the person"); code.0.send("123456\r"); check(until { isIn(code.0) } && code.1.typed.isEmpty && code.1.news.isEmpty, "and is not offered: \(code.1.typed)")
    // Nothing kept.
    check(until { none.1.spoke }, "asked as ever"); none.0.send("nope\r"); check(until { prompts(none.0) == 2 }, "wrong"); none.0.paste("demo"); none.0.send("\r")
    check(until { none.1.typed.count == 1 } && none.1.typed[0].0 == "demo" && none.1.news.isEmpty, "only the one that worked: \(none.1.typed)")
    // A server that was not known.
    check(until { new.0.all.contains("(yes/no") }, "a new key"); new.0.send("yes\r"); check(until { prompts(new.0) == 1 && new.1.news == [.stranger] }, "nothing for a stranger: \(new.1.news)"); _ = until(0.3) { false }
    check(prompts(new.0) == 1, "still asking"); new.0.send("demo\r"); check(until { isIn(new.0) }, "in")
    // Another port than it was kept for.
    check(until { moved.1.news == [.elsewhere] }, "not to another place: \(moved.1.news) \(moved.0.all)"); _ = until(0.3) { false }; check(prompts(moved.0) == 1 && moved.1.spoke, "asked: \(moved.0.all)")
    // Not sudo.
    untouched(sudo.0, "sudo")
    // The machine in between.
    check(until { jump.0.all.contains("jump.example's password:") }, "the one in between asks"); _ = until(0.3) { false }; jump.0.send("other\r")
    check(until { jump.0.all.contains("jump:[other]") && prompts(jump.0) == 2 }, "is the person's to answer: \(jump.0.all)"); _ = until(0.3) { false }
    jump.0.send("\r"); check(until { jump.0.all.contains("jump2:[]") }, "also in the server's words: \(jump.0.all)")
    check(until { isIn(jump.0) } && jump.1.typed.isEmpty && prompts(jump.0) == 3, "then the server's own: \(jump.0.all) \(jump.1.typed)")
}
if part.isEmpty || part == "2" {
    let banner = dial("say-banner"), shell = dial("say-shell"), forged = dial("ask-forged"), other = dial("ask-elsewhere"), phrase = dial("ask-phrase"), only = dial("ask-onlycode"), changed = dial("fail-changed"), expired = dial("ask-expired"), both = dial("ask-both")
    for (s, n) in [(banner, "a banner"), (shell, "a shell"), (forged, "forged words"), (other, "another name"), (phrase, "a passphrase"), (only, "a code")] { untouched(s.0, n) }
    check(until { changed.0.ended == 255 } && prompts(changed.0) == 0, "a key that has changed: nothing is asked")
    for (s, w) in [(expired, "Current password:"), (both, "Password:")] { check(until { s.0.all.contains(w) && prompts(s.0) == 2 }, "asks for more: \(s.0.all)"); untouched(s.0, w) }
    check(both.1.news.isEmpty && !TermSafe.isRefused(both.0.kind.id), "half way in is not refused: \(both.1.news)")
}
if part.isEmpty || part == "3" {   // a key was chosen, and still a password is asked for: why
    let file = home.appendingPathComponent("id_made_up").path
    fm.createFile(atPath: file, contents: Data("made up".utf8))
    func keyed(_ host: String, _ password: String? = nil, _ path: String = file) -> (TermSession, Seen) { dial(host, password) { $0.key = path } }
    let refused = keyed("key-refused"), wide = keyed("key-open"), unread = keyed("key-unread"), phrase = keyed("key-phrase"), missing = keyed("key-missing", nil, file + "-gone"), unwanted = keyed("key-unwanted")
    let taken = keyed("key-taken"), filled = keyed("key-refused-filled", "demo"), other = dial("key-refused-other", nil)
    for (s, why, n) in [(refused, TermSign.KeyFault.refused, "not taken"), (wide, .open, "read by others"), (unread, .unread, "no key"), (missing, .missing, "gone"), (unwanted, .unwanted, "no keys here")] {
        check(until { !s.1.news.isEmpty } && s.1.news == [.key(why, user: "deploy")] && until { s.1.spoke }, "\(n): \(s.1.news) \(s.0.all)")
    }
    check(until { phrase.1.news == [.phrase] }, "the key's own password: \(phrase.1.news) \(phrase.0.all)"); phrase.0.send("no\r")
    check(until { phrase.1.news == [.phrase, .key(.phrase, user: "deploy")] }, "and it was wrong: \(phrase.1.news) \(phrase.0.all)")
    check(until { isIn(taken.0) } && taken.1.news.isEmpty, "a key that is taken is no news: \(taken.1.news)")
    check(until { isIn(filled.0) } && filled.1.news.isEmpty, "nor one that a kept password makes up for: \(filled.1.news)")
    check(until { prompts(other.0) == 1 && other.1.spoke } && other.1.news.isEmpty, "nor the keys that ssh tries by itself")
    refused.0.send("demo\r"); check(until { isIn(refused.0) && refused.1.typed.count == 1 } && refused.1.news.count == 1, "typed, in, and said once")
}
if part.isEmpty || part == "3" {   // the keychain is locked
    let a = dial("ask-password-locked"); SecKeychainLock(made)
    check(until { a.1.news == [.locked] && a.1.spoke }, "locked: \(a.1.news)"); unlock(); a.0.send("demo\r"); check(until { isIn(a.0) }, "typed, and in")
    TermPass.isSSH = real; let b = dial("ask-password-program"); check(until { prompts(b.0) == 1 }, "asks"); _ = until(0.4) { false }
    check(prompts(b.0) == 1 && b.0.isConnecting, "a program that is not macOS's ssh gets nothing: \(b.0.all)")
}

if part.isEmpty || part == "4" {   // the password of a key file
    TermPass.isSSH = { _ in true }
    func lockedText(_ s: String) -> Bool { TermKeyText.kind(Array(s.utf8)) == .key(locked: true) }
    func file(_ n: String, _ text: String = "one") -> String { let p = home.appendingPathComponent(n).path; try! Data(text.utf8).write(to: URL(fileURLWithPath: p)); return p }
    func id(_ p: String) -> String { TermPassKey.id(file: p) }
    func keep(_ p: String, _ w: String = "key demo") { check(TermSafe.keep(id(p), bytes(w), place: TermKeyFile(p)!.stamp), "kept for \(p)") }
    func with(_ host: String, _ p: String, _ password: String? = nil) -> (TermSession, Seen) { dial(host, password) { $0.key = p } }
    func asks(_ s: TermSession) -> Int { s.all.components(separatedBy: "Enter passphrase").count - 1 }
    // Which files have one.
    let head = "-----BEGIN OPENSSH PRIVATE KEY-----\n", foot = "\n-----END OPENSSH PRIVATE KEY-----\n"
    func open(_ cipher: String) -> String { Data(bytes("openssh-key-v1") + [0, 0, 0, 0, UInt8(cipher.count)] + bytes(cipher) + [0, 0, 0, 6] + bytes("bcrypt and more")).base64EncodedString() }
    check(lockedText(head + open("aes256-ctr") + foot) && !lockedText(head + open("none") + foot) && lockedText("-----BEGIN ENCRYPTED PRIVATE KEY-----\nAA\n"), "locked, open, locked")
    check(lockedText("-----BEGIN RSA PRIVATE KEY-----\r\nProc-Type: 4,ENCRYPTED\r\n") && !lockedText("-----BEGIN RSA PRIVATE KEY-----\nMIIE\n") && !lockedText("ssh-ed25519 AAAA") && !lockedText(head) && !lockedText(""), "older ones, and no keys at all")
    check(TermKeyFile(home.path) == nil && TermKeyFile(home.path + "/none") == nil && TermKeyFile("/dev/zero") == nil, "a folder, nothing, a device")
    try! fm.createSymbolicLink(atPath: home.path + "/link", withDestinationPath: file("real")); check(id(home.path + "/link") == id(home.path + "/real") && !id(home.path + "/a 2").contains(" "), "one file, one password")

    let a = file("k-right"), long = file("k-" + String(repeating: "long", count: 40)), b = file("k-wrong"), c = file("k-changed"), n = file("k-none"), t = file("k-two"), l = file("k-lie"), x = file("k-both"), nw = file("k-new"), mv = file("k-moved"), j = file("k-jump")
    keep(a); keep(long); keep(b, "wr0ng-one"); keep(c); keep(l); keep(nw); keep(mv); keep(j); try! Data("two".utf8).write(to: URL(fileURLWithPath: c))
    let right = with("phrase-right", a), far = with("phrase-long", long), wrong = with("phrase-wrong", b), changed = with("phrase-changed", c), none = with("phrase-none", n), both = with("phrase-both", x, "demo"), new = with("phrase-new", nw), moved = with("phrase-moved", mv), jump = with("phrase-jump", j)
    let two = [with("phrase-two-1", t), with("phrase-two-2", t)]
    let lies = ["lie-banner", "lie-asked", "lie-early", "lie-forged", "lie-other", "lie-shell"].map { ($0, with($0, l)) }
    for (s, w) in [(right, "a key file"), (far, "one with a long path")] { check(until { isIn(s.0) } && s.1.news.isEmpty && s.1.phrases.isEmpty && !s.1.spoke && asks(s.0) == 1, "\(w) is opened, nothing to do: \(s.0.all) \(s.1.news)") }
    check(until { asks(wrong.0) == 2 && wrong.1.news == [.phraseWrong] } && TermSafe.isRefused(id(b)), "wrong, once: \(wrong.1.news) \(wrong.0.all)"); _ = until(0.4) { false }; check(asks(wrong.0) == 2 && wrong.1.spoke, "and not again")
    wrong.0.send("key demo\r"); check(until { isIn(wrong.0) && wrong.1.phrases.count == 1 } && wrong.1.phrases[0].0 == "key demo" && wrong.1.phrases[0].1 == TermPassKey(file: b, stamp: TermKeyFile(b)!.stamp), "the one that was typed, for this file: \(wrong.1.phrases)")
    wrong.0.send("exit\r"); check(until { wrong.0.ended != nil } && wrong.0.start() && until { asks(wrong.0) == 3 }, "the next time"); _ = until(0.4) { false }; check(asks(wrong.0) == 3 && wrong.1.news.last == .phrase, "it is not tried: \(wrong.1.news)")
    check(until { changed.1.news == [.phraseChanged] && changed.1.spoke } && asks(changed.0) == 1, "another file in its place: \(changed.1.news)")
    check(until { isIn(new.0) } && new.1.news.isEmpty && asks(new.0) == 1 && !new.1.spoke, "a server met for the first time: the file is opened here, so it is filled in: \(new.0.all) \(new.1.news)")
    check(until { moved.1.news == [.phraseStranger] } && asks(moved.0) == 1, "nothing where the server's key is not the one it had: \(moved.1.news)")
    check(until { none.1.news == [.phrase] && none.1.spoke }, "asked as ever"); none.0.send("nope\r"); check(until { asks(none.0) == 2 }, "wrong"); none.0.send("key demo\r")
    check(until { isIn(none.0) && none.1.phrases.count == 1 } && none.1.phrases[0].0 == "key demo" && none.1.typed.isEmpty, "only the one that opened it, and not as the server's: \(none.1.phrases) \(none.1.typed)")
    check(until { asks(both.0) == 1 && both.1.spoke }, "the file first"); both.0.send("key demo\r"); check(until { isIn(both.0) && both.1.phrases.count == 1 } && prompts(both.0) == 1 && both.1.typed.isEmpty, "then the server's own, each its own: \(both.0.all) \(both.1.typed)")
    check(until { jump.1.news == [.phrase] }, "the one in between asks"); _ = until(0.3) { false }; check(asks(jump.0) == 1, "and is not answered: \(jump.0.all)"); jump.0.send("\r"); check(until { isIn(jump.0) } && jump.0.all.contains("jump:[]"), "then the server's: \(jump.0.all)")
    // Two at once with one file: typed in one, kept, and the other goes on by itself.
    check(until { two.allSatisfy { $0.1.spoke && asks($0.0) == 1 } }, "both ask"); two[0].0.send("key demo\r"); check(until { two[0].1.phrases.count == 1 }, "typed in one"); keep(t); two.forEach { $0.0.again(id(t)) }
    check(until { isIn(two[1].0) } && asks(two[1].0) == 1 && two[1].1.phrases.isEmpty, "the other one is asked no more: \(two[1].0.all)")
    // Words that only look like it.
    for (what, s) in lies { check(until { s.0.all.contains("Enter passphrase") }, "\(what) asks: \(s.0.all)") }
    _ = until(0.5) { false }
    for (what, s) in lies { s.0.send("\r"); check(until { s.0.all.contains("got:[]") } && s.1.phrases.isEmpty, "\(what) gets nothing: \(s.0.all)") }
    // Locked, then forgotten.
    let k = file("k-locked"); keep(k); SecKeychainLock(made); let shut = with("phrase-locked", k); check(until { shut.1.news == [.locked] }, "locked: \(shut.1.news)"); unlock()
    TermSafe.remove(id(a)); let gone = with("phrase-gone", a); check(until { gone.1.news == [.phrase] && gone.1.spoke }, "forgotten: asked again")
    TermPass.isSSH = real; let odd = with("phrase-program", { keep(a); return a }()); check(until { asks(odd.0) == 1 }, "asks"); _ = until(0.4) { false }; check(asks(odd.0) == 1 && odd.0.isConnecting, "a program that is not macOS's ssh")
    TermPass.isSSH = { _ in true }
}

if part.isEmpty || part == "5" {   // a key brought into the form
    func gen(_ n: String, _ word: String, _ more: [String] = ["-t", "ed25519"]) -> [UInt8] {
        let p = Process(), path = home.appendingPathComponent(n).path
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen"); p.arguments = ["-q", "-N", word, "-C", "made for a test", "-f", path] + more; p.standardOutput = FileHandle.nullDevice
        try! p.run(); p.waitUntilExit()
        return TermKeyText.read(path) ?? []
    }
    let bare = gen("n-open", ""), word = "l0cal-only mật khẩu", shut = gen("n-shut", "of the test"), pem = gen("n-pem", "of the test", ["-t", "rsa", "-b", "2048", "-m", "PEM"]), pk8 = gen("n-pk8", "of the test", ["-t", "rsa", "-b", "2048", "-m", "PKCS8"])
    let pub = TermKeyText.read(home.path + "/n-open.pub")!
    check(TermKeyText.kind(bare) == .key(locked: false) && [shut, pem, pk8].allSatisfy { TermKeyText.kind($0) == .key(locked: true) } && TermKeyText.kind(pub) == .pub, "told apart")
    check(TermKeyText.kind(bytes("PuTTY-User-Key-File-3: ssh-ed25519\r\n")) == .putty && TermKeyText.kind(bytes("hello")) == .none && TermKeyText.kind([]) == .none && TermKeyText.kind([255, 0, 10, 13]) == .none, "and what is none")
    for (n, k) in [("OpenSSH", shut), ("PEM", pem), ("PKCS8", pk8)] {
        check(TermKeyCheck.check(k, bytes("of the test")) == .fits && TermKeyCheck.check(k, bytes("not it")) == .wrong && TermKeyCheck.check(k, []) == .wrong, "\(n): right, wrong, none")
        let messy = bytes("Here:\r\n\r\n") + k.flatMap { $0 == 10 ? [32, 13, 10] : [$0] } + bytes("\r\nThanks")
        check(TermKeyText.tidied(messy).map { TermKeyCheck.check($0, bytes("of the test")) } == .fits, "\(n): pasted with words and spaces round it")
        check(TermKeyText.tidied(Array(k.prefix(k.count / 2))) == nil, "\(n): half of it")
    }
    check(TermKeyCheck.check(bare, []) == .fits && TermKeyCheck.check(bytes("-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----\n"), []) == .unread, "one that is damaged")
    // Given a password. Meanwhile nothing of it is in the arguments, the environment or a file.
    let temp = NSTemporaryDirectory(), secret = Array(bare.split(separator: 10)[2])
    var given: [TermKeyHeld?] = [], looked = 0, modes = Set<mode_t>()
    MainActor.assumeIsolated { for _ in 0..<6 { TermKeyCheck.lock(TermKeyHeld(bare, name: "x", locked: false), bytes(word)) { given.append($0) } } }
    check(until {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "for p in $(/usr/bin/pgrep -P \(getpid()) -x ssh-keygen); do /bin/ps -Eww -o command= -p $p; done"]; p.standardOutput = out
        try! p.run(); let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if said.contains("ssh-keygen") { looked += 1 }
        check(!said.contains("l0cal-only") && !said.contains(String(decoding: secret, as: UTF8.self)), "not in the arguments or the environment")
        for d in (try? fm.contentsOfDirectory(atPath: temp)) ?? [] where d.hasPrefix("term-key-") {
            var s = stat(); if stat(temp + d, &s) == 0 { modes.insert(s.st_mode & 0o777) }
            for f in (try? fm.contentsOfDirectory(atPath: temp + d)) ?? [] { if lstat(temp + d + "/" + f, &s) == 0 { check(s.st_mode & S_IFMT == S_IFIFO, "a pipe, not a file: \(f)") } }
        }
        return given.count == 6
    }, "done")
    check(looked > 0 && modes == [0o700], "it was looked at while it went on: \(looked) \(modes)")
    let done = given.compactMap { $0 }
    check(done.count == 6 && done.allSatisfy { $0.locked && TermKeyText.kind($0.bytes) == .key(locked: true) && $0.bytes.firstRange(of: secret) == nil }, "locked, and the open text is not in it")
    check(done.first.map { TermKeyCheck.check($0.bytes, bytes(word)) == .fits && TermKeyCheck.check($0.bytes, bytes("no")) == .wrong } == true, "by this password")
    check((try? fm.contentsOfDirectory(atPath: temp))?.contains { $0.hasPrefix("term-key-") } == false, "nothing is left behind")
    // Agents, the buddy, exports and the pages of the panel have no way to any of it: outside the terminal only the start of the app names it, to
    // hand over the copy that opens with a finger.
    let source = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    var files = 0
    for f in fm.enumerator(at: source, includingPropertiesForKeys: nil)! {
        guard let u = f as? URL, ["swift", "js", "mjs", "html", "py", "sh"].contains(u.pathExtension), !["/Tests/", "/macos/Term/", "/node_modules/"].contains(where: u.path.contains), let t = try? String(contentsOf: u, encoding: .utf8) else { continue }
        files += 1
        for l in t.components(separatedBy: "\n") where ["TermSafe", "TermKeyVault", "TermKeyCheck", "TermKeyHeld", "TermPassKey", "terminal-keys"].contains(where: l.contains) && !l.contains("$here") {
            check(u.lastPathComponent == "DevTools.swift" && l.contains("TermSafe.second = "), "\(u.lastPathComponent) knows of it: \(l)")
        }
    }
    check(files > 50, "the sources were read: \(files)")
    // Where the app keeps one.
    let base = home.appendingPathComponent("vault"); let v = TermKeyVault(beside: base.appendingPathComponent("terminal.json"))
    func mode(_ p: String) -> mode_t { var s = stat(); return stat((p as NSString).expandingTildeInPath, &s) == 0 ? s.st_mode & 0o777 : 0 }
    let one = v.put(shut, name: "../we ird/%$näme") ?? "", two = v.put(pem, name: "../we ird/%$näme") ?? ""
    check(v.isMine(one) && v.isMine(two) && one != two && TermServer.isKeyPath(one) && mode(one) == 0o600 && mode(v.folder.path) == 0o700 && TermKeyText.read((one as NSString).expandingTildeInPath) == shut, "for this user alone, never over another: \(one) \(two)")
    check((try? v.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true, "left out of backups")
    let g = v.remove(one); check(g != nil && v.files == [two] && !fm.fileExists(atPath: (one as NSString).expandingTildeInPath), "removed")
    check(v.restore(g!) && v.files.count == 2 && mode(one) == 0o600 && !v.restore(g!), "and back, once")
    check(v.remove(home.path + "/n-shut") == nil && fm.fileExists(atPath: home.path + "/n-shut"), "a file of the person's own is never removed")
    let away = home.appendingPathComponent("away"); try! fm.createDirectory(at: away, withIntermediateDirectories: true); try! fm.createDirectory(at: home.appendingPathComponent("linked"), withIntermediateDirectories: true)
    let bent = TermKeyVault(beside: home.appendingPathComponent("linked/x")); try! fm.createSymbolicLink(at: bent.folder, withDestinationURL: away)
    check(bent.put(shut, name: "k") == nil && (try! fm.contentsOfDirectory(atPath: away.path)).isEmpty, "a folder that leads elsewhere gets nothing")
    chmod(home.path + "/n-shut", 0o644); check(TermKeyText.isOpen(home.path + "/n-shut") && TermKeyText.shut(home.path + "/n-shut") && !TermKeyText.isOpen(home.path + "/n-shut"), "too open, and put right")
    check(["/Volumes/Stick/id", "/private/tmp/id", "/tmp/id", temp + "id", NSHomeDirectory() + "/.Trash/id"].allSatisfy(TermKeyText.isPassing) && !TermKeyText.isPassing(NSHomeDirectory() + "/.ssh/id_none"), "places things do not stay in")
    for f in fm.enumerator(at: home, includingPropertiesForKeys: nil)! { if let u = f as? URL, let d = try? Data(contentsOf: u) { check(d.range(of: Data("l0cal-only".utf8)) == nil, "the password is not in \(u.lastPathComponent)"); if u.lastPathComponent != "n-open" { check(d.range(of: Data(secret)) == nil, "nor the open key in \(u.lastPathComponent)") } } }
}

// Nowhere to be found.
let told = (try? String(contentsOfFile: spy, encoding: .utf8)) ?? ""
check(part == "5" || told.contains("args: ") && told.contains("TERM=") && !told.contains("SSH_ASKPASS"), "it was looked at")
for word in ["wr0ng-one"] {
    check(!told.contains(word), "not in the arguments or the environment")
    check(!open.contains { $0.all.contains(word) }, "not on a screen")
}
check(!told.components(separatedBy: "\n").contains { $0.hasPrefix("args:") && $0.contains("=demo") || $0.hasSuffix("=demo") }, "nor the right one")
for f in fm.enumerator(at: home, includingPropertiesForKeys: nil)! { if let u = f as? URL, let d = try? Data(contentsOf: u), !u.lastPathComponent.contains("fake-ssh") { check(d.range(of: Data("wr0ng-one".utf8)) == nil, "not in \(u.lastPathComponent)") } }
open.forEach { $0.close() }
leave()
