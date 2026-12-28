import Foundation

// Typing/: secrets in a text, where they are masked, the language per app, the counts. Every secret below is made up.

var failures = 0, checks = 0
Lang.override = .vi
func check(_ ok: @autoclosure () -> Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok() { failures += 1; print("FAIL (line \(line)): \(what)") }
}

// MARK: Secrets that must be found

/// Pieces are joined here so no scanner takes this file for a leak.
let fake40 = "FAKEfake0123456789FAKEfake0123456789FAKE", hex64 = String(repeating: "ab12cd34", count: 8)
let jwt = "eyJ" + "hbGciOiJGQUtFIn0" + ".eyJ" + "zdWIiOiJmYWtlLXVzZXIifQ" + ".FAKEsignatureFAKEsignature12"
let pem = "-----BEGIN OPENSSH " + "PRIVATE KEY-----\nRkFLRSBrZXkgbm90IHJlYWw=\nRkFLRQ==\n-----END OPENSSH " + "PRIVATE KEY-----"

func secret(_ text: String, _ kind: SecretScan.Kind, _ hidden: String, line: Int = #line) {
    let f = SecretScan.find(text), out = SecretScan.masked(text, f)
    check(f.contains { $0.kind == kind }, "\(kind) not found, got \(f.map(\.kind)) in \(text.prefix(60))", line: line)
    check(!out.contains(hidden), "still readable: \(out.prefix(120))", line: line)
    check(!SecretScan.hasSecret(out), "the masked text is not masked again: \(out.prefix(120))", line: line)
}
for (text, kind) in [
    ("sk-ant-api03-" + fake40, .apiKey), ("sk-proj-" + fake40, .apiKey), ("sk-or-v1-" + hex64, .apiKey), ("sk_live_" + "FAKE0123456789fakeFAKE", .apiKey),
    ("AIza" + "FAKEfake0123456789FAKEfake012345678", .apiKey), ("AKIA" + "FAKE0123456789AB", .apiKey), ("gsk_" + fake40, .apiKey),
    ("ghp_" + fake40, .token), ("github_pat_" + fake40 + "xx", .token), ("glpat-" + "FAKEfake0123456789Fa", .token), ("npm_" + "FAKEfake0123456789FAKEfake0123456789", .token),
    ("hf_" + fake40, .token), ("xoxb-" + "0123456789-FAKEfake", .token), ("123456789:AA" + "FAKEfake0123456789FAKEfake0123456", .token), (jwt, .token), (pem, .privateKey),
] as [(String, SecretScan.Kind)] {
    secret(text, kind, String(text.suffix(12)))
    secret("Dùng khoá này nhé: \(text) rồi thử lại.", kind, String(text.suffix(12)))
}
secret("GITHUB_TOKEN=abcd1234efgh", .token, "abcd1234efgh")
secret("export API_KEY='zz-fake-99-zz'", .apiKey, "zz-fake-99-zz")
secret("DB_HOST=localhost\nDB_PASSWORD=hunter2fake\nDB_PORT=5432", .password, "hunter2fake")
secret("TRON_PRIVATE_KEY=" + hex64, .privateKey, hex64)
secret("JWT_SECRET=correct horse battery", .token, "correct")
secret("SECRET_KEY_BASE=" + hex64, .token, hex64)
secret(#"{"user": "a", "password": "p4ss-fake!", "port": 1}"#, .password, "p4ss-fake!")
secret(#"const clientSecret = "zXy12-fake-98""#, .token, "zXy12-fake-98")
secret("password: hunter2fake", .password, "hunter2fake")
secret("mật khẩu: hunter2fake", .password, "hunter2fake")
secret("postgres://app:p4ssFAKE@db.example.com:5432/main", .password, "p4ssFAKE")
secret("redis://:p4ssFAKE@10.0.0.1:6379", .password, "p4ssFAKE")
secret("https://api.example.com/v1?user=1&access_token=FAKE12345678&x=1", .token, "FAKE12345678")
secret("curl -H 'Authorization: Bearer FAKEfake0123456789' https://example.com", .token, "FAKEfake0123456789")
secret("curl -u admin:hunter2fake https://example.com", .password, "hunter2fake")
secret("mysql --password=hunter2fake -u root", .token, "hunter2fake")
secret("docker run -e PORT=80 -e API_TOKEN=abcd1234efgh app", .token, "abcd1234efgh")
secret("abandon ability able about above absent absorb abstract absurd abuse access accident", .phrase, "abandon")
secret("MNEMONIC=abandon ability able about above absent absorb abstract absurd abuse access accident", .phrase, "absurd")
secret("https://hooks.slack.com/services/T0FAKE/B0FAKE/FAKEfake0123456789abcdef", .token, "FAKEfake0123456789abcdef")

// What is around a secret stays as it was.
check(SecretScan.masked("postgres://app:p4ssFAKE@db/x") == "postgres://app:<hidden password>@db/x", "a password keeps its surroundings and tells no length")
check(SecretScan.masked("A=1\nGITHUB_TOKEN=abcd1234efgh\nB=2") == "A=1\nGITHUB_TOKEN=<hidden token, 12 characters>\nB=2", "only the value goes")
check(SecretScan.find("ghp_" + fake40 + "\nAPI_KEY=zz-fake-99-zz").count == 2, "two secrets are two")
let accents = "Tiếng Việt có dấu 🙂 GITHUB_TOKEN=abcd1234efgh hết"
check(SecretScan.masked(accents) == "Tiếng Việt có dấu 🙂 GITHUB_TOKEN=<hidden token, 12 characters> hết", "accents and emoji do not shift the place")

// MARK: Ordinary things that must not be taken for one

for text in [
    "", "hi", "xin chào", "d41d8cd98f00b204e9800998ecf8427e", hex64, "0x" + hex64, "sha256:" + hex64, "609f97fa", "5f3c1b2e-8d4a-4c6b-9e2f-1a2b3c4d5e6f",
    "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t", "0xdAC17F958D2ee523a2206206994597C13D831ec7", "TOKEN_ADDRESS=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t",
    "USDT_TOKEN=TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t", "API_KEY=process.env.API_KEY", "API_KEY=$API_KEY", "API_KEY=<your key>", "API_KEY=${{ secrets.API_KEY }}",
    "API_KEY=your-api-key-here", "PASSWORD=********", "GITHUB_TOKEN=", "MAX_TOKENS=4096", "max_tokens: 4096", "TOKEN_TTL=3600", "PUBLIC_KEY=abcd1234efgh5678",
    "const token = await getToken()", "let token = tokens[0]", "token = user.token2", "password: string", "password: String,", "password: string;", "token?: string",
    #""password": "required""#, #"label: "Password", hint: "At least 8 characters""#, #"password: "Enter your password""#, "Password: the thing you type to log in",
    "https://example.com/a?token=", "https://example.com:8080/path@2x.png", "git@github.com:acme/app.git", "http://localhost:4400/#clip", "https://user@example.com/x",
    "sk-estimator-html-repr-doc-link", "Bearer authentication is used by the API", "eyJust a word", "The key: use short names", "10:30 họp token hằng tuần",
    "vault://github-token", "GITHUB_TOKEN=op://dev/github/token", "The quick brown fox jumps over the lazy dog and runs away from here",
    "secrets: inherit", "token-ring", "func pass(_ n: Int) -> Int { n }", "SELECT password FROM users WHERE id = 5", "npm install --save-dev typescript",
    "please check the report and send feedback before the meeting starts today", "cd ~/Projects && swift build -c release", "password=password", "kubectl get secret my-secret -o yaml",
] {
    let f = SecretScan.find(text)
    check(f.isEmpty, "false alarm: \(f.map(\.kind)) in \(text.prefix(70))")
}

// A clip of the largest size kept must not hold the box up.
let long = String(repeating: "const value = compute(input, 42); // name: value, a=b\n", count: 4_800), t0 = Date()
check(long.utf8.count > 240_000 && SecretScan.find(long).isEmpty, "a long clip of code")
let took = Date().timeIntervalSince(t0)
print("256 KB scanned in \(Int(took * 1000)) ms")
check(took < 1.5, "256 KB scanned in \(took) s")

// MARK: Where it is masked

check(PasteMask.place("com.anthropic.claudefordesktop") == .chat && PasteMask.masksFirst(.chat), "Claude: masked")
check(PasteMask.place("com.tinyspeck.slackmacgap") == .chat, "Slack: masked")
check(PasteMask.place("com.apple.Terminal") == .terminal && !PasteMask.masksFirst(.terminal), "Terminal: real")
check(PasteMask.place("com.google.Chrome") == .browser && !PasteMask.masksFirst(.browser), "a browser never breaks a form")
check(PasteMask.place("com.example.unknown") == .other && !PasteMask.masksFirst(.other), "unknown: real")

// MARK: The language per app

let abc = "abc", telex = "telex", kana = "kana"
let all = [KeySource(id: telex, name: "Simple Telex", lang: "vi", plain: false), KeySource(id: abc, name: "ABC", lang: "en", plain: true), KeySource(id: kana, name: "Hiragana", lang: "ja", plain: false)]
let term = "com.apple.Terminal", chrome = "com.google.Chrome", notes = "com.apple.Notes"

var d = LanguageDesk()
check(d.arrived(chrome, now: 0, current: telex, sources: all, secure: false) == nil, "an app never seen keeps the keyboard as it is")
check(d.arrived(term, now: 10, current: telex, sources: all, secure: false) == abc, "Terminal starts in English")
check(d.changed(to: abc, now: 10.05, secure: false, perDocument: false) == .ours, "its own change is not the person's")
check(d.memory.learned.isEmpty, "and teaches nothing")
check(d.arrived(notes, now: 20, current: abc, sources: all, secure: false) == telex, "back out of Terminal: the usual one again")
_ = d.changed(to: telex, now: 20.05, secure: false, perDocument: false)

check(d.arrived(term, now: 30, current: telex, sources: all, secure: false) == abc, "Terminal again")
_ = d.changed(to: abc, now: 30.05, secure: false, perDocument: false)
check(d.changed(to: telex, now: 33, secure: false, perDocument: false) == .person(corrected: true, early: true), "a manual change right after is a correction")
check(d.memory.learned[term] == telex && d.memory.usual == telex, "and is remembered")
check(d.arrived(term, now: 40, current: telex, sources: all, secure: false) == nil, "next time Terminal is left in Telex")
check(d.changed(to: abc, now: 100, secure: false, perDocument: false) == .person(corrected: false, early: false), "a change much later is a choice, not a correction")
check(d.changed(to: telex, now: 101, secure: false, perDocument: false) == .person(corrected: false, early: false), "and so is a second one")

// The person is faster than macOS's word about Dev Buddy's change.
d = LanguageDesk(); d.memory.usual = telex
_ = d.arrived(term, now: 0, current: telex, sources: all, secure: false)
check(d.changed(to: kana, now: 0.1, secure: false, perDocument: false) == .person(corrected: true, early: true), "a manual change wins at once")
check(d.changed(to: abc, now: 0.2, secure: false, perDocument: false) != .ours, "after it nothing counts as Dev Buddy's")

// Rules.
d = LanguageDesk(); d.memory.learned[chrome] = telex
d.memory.set(chrome, .always(abc))
check(d.arrived(chrome, now: 0, current: telex, sources: all, secure: false) == abc, "always this one")
_ = d.changed(to: abc, now: 0.1, secure: false, perDocument: false)
_ = d.changed(to: telex, now: 5, secure: false, perDocument: false)
check(d.memory.learned[chrome] == telex && d.arrived(chrome, now: 9, current: telex, sources: all, secure: false) == abc, "a manual change holds for this visit only")
d.memory.set(chrome, .leave)
check(d.arrived(chrome, now: 20, current: telex, sources: all, secure: false) == nil, "leave alone")
check(d.changed(to: abc, now: 21, secure: false, perDocument: false) == .system && d.memory.learned[chrome] == telex, "and learn nothing there")
d.memory.set(chrome, .learn)
check(d.memory.rules.isEmpty, "back to learning leaves no rule")
d.memory.set(chrome, .always("gone"))
check(d.arrived(chrome, now: 30, current: telex, sources: all, secure: false) == nil, "a source removed from the Mac is not asked for")
check(d.arrived(term, now: 31, current: telex, sources: [all[0]], secure: false) == nil, "no English on this Mac: Terminal is left alone")

// Password fields.
d = LanguageDesk(); d.memory.learned = [chrome: telex]
check(d.arrived(chrome, now: 0, current: abc, sources: all, secure: true) == nil, "a password field is left alone")
_ = d.arrived(chrome, now: 10, current: telex, sources: all, secure: false)
check(d.changed(to: abc, now: 12, secure: true, perDocument: false) == .system, "macOS goes to ABC in a password field")
check(d.changed(to: telex, now: 15, secure: false, perDocument: false) == .system && d.memory.learned[chrome] == telex, "and back: nothing learned")
check(d.changed(to: abc, now: 16, secure: false, perDocument: false) == .person(corrected: false, early: true), "then a change is the person's again")

// macOS's own "switch per document".
d = LanguageDesk()
_ = d.arrived(chrome, now: 0, current: telex, sources: all, secure: false)
check(d.changed(to: abc, now: 0.3, secure: false, perDocument: true) == .system && d.memory.learned.isEmpty, "macOS's own change on arriving is not a choice")
check(d.changed(to: telex, now: 3, secure: false, perDocument: true) == .person(corrected: false, early: true), "later it is")
d.away()
check(d.changed(to: abc, now: 4, secure: false, perDocument: false) == .system, "over Dev Buddy's own panels nothing is learned")

var saved = LanguageMemory(); saved.learned = [chrome: telex]; saved.set(term, .always(abc)); saved.set(notes, .leave); saved.usual = telex
check((try? JSONDecoder().decode(LanguageMemory.self, from: JSONEncoder().encode(saved))) == saved, "kept between launches")
check(saved.apps == [chrome, term, notes], "every app with something to show")

// MARK: The numbers

func manual(_ app: String, _ to: String, corrected: Bool = true, early: Bool = true) -> [String: Any] { ["e": "lang.manual", "app": app, "to": to, "corrected": corrected, "early": early] }
let events: [[String: Any]] = [["e": "lang.auto", "app": term, "to": abc], ["e": "lang.auto", "app": chrome, "to": abc], ["e": "selection"],
    manual(chrome, telex), manual(chrome, telex), manual(chrome, telex, corrected: false), manual(chrome, abc, early: false),
    manual(notes, telex), manual(notes, abc), ["e": "paste.secret", "masked": true], ["e": "paste.secret", "masked": false]]
var n = TypingNumbers.make(events, memory: LanguageMemory(), sources: all)
check(n.auto == 2 && n.corrected == 5 && n.masked == 1, "counts: \(n)")
check(n.suggestion == .init(app: chrome, source: telex, times: 3), "Chrome: always changed to Vietnamese")
check(TypingNumbers.make(events, memory: LanguageMemory(), sources: all, passed: [TypingNumbers.key(chrome, telex)]).suggestion == nil, "a no is a no")
var ruled = LanguageMemory(); ruled.set(chrome, .always(telex))
check(TypingNumbers.make(events, memory: ruled, sources: all).suggestion == nil, "nothing to suggest once it is so")
check(TypingNumbers.make([], memory: LanguageMemory(), sources: all) == .init(), "nothing yet")

engineTests { ok, what in check(ok, what) }

print(failures == 0 ? "OK — \(checks) typing checks passed" : "\(failures)/\(checks) typing checks FAILED")
exit(failures == 0 ? 0 : 1)
