import Foundation

// Names suggested for commands, servers and groups, so that saving one takes no thinking. All by rules, on this Mac, at once.
// What a model may be asked, and how its answer is read, is here too; the asking itself is in TermNamer. No views here.

/// Where suggestions come from.
enum TermNamingMode: String, CaseIterable {
    case offline, haiku, local, off
    /// The rules may ask it when they are not sure.
    var asks: Bool { self == .haiku || self == .local }
    /// Anything else that was saved ("buddy" in 1.36.12) counts as offline.
    static let key = "terminalNaming"
    static func saved(_ d: UserDefaults = .standard) -> TermNamingMode { d.string(forKey: key).flatMap(Self.init) ?? .offline }
    func save(_ d: UserDefaults = .standard) { d.set(rawValue, forKey: Self.key) }
}

/// One of the two that can be asked, as it is now.
struct TermNamingModel: Equatable {
    /// Haiku: the buddy has a Claude key. This Mac: Ollama or oMLX answers.
    var usable = false
    /// nil: no small model is loaded.
    var name: String?
}

struct TermNames: Equatable {
    /// The best first; three at most, and fewer when there are not so many good ones.
    var list: [String] = []
    /// The first one is known to fit: from the library, from the group's own pattern, or from a rule for just this command.
    var sure = false
}

/// A command taken apart as far as a name needs it.
struct TermParts: Equatable {
    var program = "", sub = "", options: [String] = [], args: [String] = []
    /// Everything as typed, without `sudo` and the like.
    var words: [String] = []
    /// Another command takes what this one says, or follows it.
    var piped = false
    /// The folder it is run in, from `cd x && …`.
    var folder = ""
    /// The commands after this one.
    var chain: [[String]] = []

    /// Programs whose first plain word says what they do.
    private static let speaks: Set<String> = ["docker", "podman", "docker-compose", "git", "systemctl", "service", "pm2", "kubectl", "npm", "yarn", "pnpm", "bun", "brew", "apt", "apt-get", "dnf", "yum", "helm", "terraform", "cargo", "go", "swift", "supervisorctl", "launchctl", "gh", "make", "ufw", "certbot", "flutter", "composer", "pip", "pip3", "uv", "wrangler", "vercel", "ollama", "tmux", "nginx", "php", "rails", "caddy", "rclone", "restic", "mvn", "gradle", "just", "task", "nvm", "conda"]
    /// Options followed by a value that is not what the command is about.
    private static let takes: Set<String> = ["-n", "--tail", "--lines", "-o", "--since", "--until", "-c", "-p", "-i", "-F", "--format", "-e", "--type", "--state", "--max-depth", "-H", "-d", "-X", "-m", "--namespace", "--context", "-U", "-h", "-l", "-L", "-J", "-s", "-w", "-A", "-B", "-C", "-S", "--sort", "--network", "--env", "--volume", "-v", "--port", "-P", "-D", "-t", "-q", "-a", "-u"]
    /// For these, what comes after such an option is what they are about, or the option stands alone.
    private static let alone: [String: Set<String>] = [
        "docker": ["-d", "-a", "-t", "-i", "-q", "-s", "-h"], "tar": ["-C"], "git": ["-a", "-d", "-p", "-s", "-v", "-u"], "ls": ["-l", "-a", "-t", "-h", "-S"], "grep": ["-i", "-n", "-l", "-v", "-w", "-c", "-o", "-q", "-s", "-F"],
        "tail": ["-F", "-q", "-v"], "head": ["-q", "-v"], "ssh": ["-v", "-t", "-A", "-C", "-q", "-a"], "scp": ["-C", "-p", "-q", "-v"], "rsync": ["-a", "-v", "-n", "-P", "-c", "-p", "-t", "-l", "-o", "-q", "-u"], "sort": ["-u", "-n", "-h"], "du": ["-h", "-s", "-a", "-c"], "df": ["-h", "-i"], "curl": ["-s", "-L", "-v", "-i", "-S"],
        "npm": ["-D", "-P", "-s"], "pm2": ["-a", "-s"], "find": ["-L", "-H"], "python": ["-i", "-v", "-q"], "python3": ["-i", "-v", "-q"], "cat": ["-n", "-v", "-e", "-t"], "less": ["-n", "-i", "-S", "-F"], "systemctl": ["-l", "-a", "-q"],
        "unzip": ["-o", "-l", "-q", "-v", "-n"], "lsof": ["-n", "-P", "-t", "-l"], "ps": ["-e", "-F"], "ping": ["-n", "-q", "-v"], "cp": ["-a", "-p", "-i", "-n", "-v"], "chmod": ["-v", "-c"], "make": ["-s", "-B", "-n", "-i"],
    ]

    /// Words as the shell sees them, quotes gone. Good enough to name by, never to run.
    static func split(_ s: String) -> [String] {
        var out: [String] = [], now = "", quote: Character?, any = false
        func end() { if any { out.append(now) }; now = ""; any = false }
        for c in s {
            if let q = quote { if c == q { quote = nil } else { now.append(c) } }
            else if c == "'" || c == "\"" { quote = c; any = true }
            else if c == " " { end() }
            else if "|;&".contains(c) {
                // "2>&1" and "&>" are no new command.
                if c == "&", now.hasSuffix(">") { now.append(c); continue }
                end(); if let l = out.last, l.allSatisfy({ "|;&".contains($0) }) { out[out.count - 1].append(c) } else { out.append(String(c)) }
            } else { now.append(c); any = true }
        }
        end()
        return out
    }
    init() {}
    init(_ text: String) {
        var parts: [[String]] = [[]]
        for w in Self.split(text) { if w.allSatisfy({ "|;&".contains($0) }) { parts.append([]) } else { parts[parts.count - 1].append(w) } }
        parts.removeAll(where: \.isEmpty)
        if parts.count > 1, parts[0].first == "cd", parts[0].count == 2 { folder = parts[0][1]; parts.removeFirst() }
        guard var w = parts.first else { return }
        let small: Set<String> = ["head", "tail", "sort", "less", "more", "cat", "wc", "column", "uniq", "nl", "gzip", "tee", "jq"]
        piped = parts.dropFirst().contains { !small.contains($0[0]) }
        while let f = w.first, ["sudo", "env", "time", "nohup", "exec", "command", "watch"].contains(f) || f.contains("=") && !f.hasPrefix("-") && !f.contains("/") || w.count < parts[0].count && f.hasPrefix("-") { w.removeFirst() }
        // Where it writes to is not what it is about.
        words = w.enumerated().filter { i, x in !x.hasPrefix(">") && !x.hasPrefix("2>") && !x.hasPrefix("&>") && !(i > 0 && [">", ">>", "2>", "<"].contains(w[i - 1])) }.map(\.element)
        chain = parts.dropFirst().map { $0.filter { $0 != "sudo" } }
        guard let p = words.first else { return }
        program = p.contains("/") && !p.hasPrefix("./") ? p.split(separator: "/").last.map(String.init) ?? p : p
        var i = 1
        if program == "docker", words.count > 1, words[1] == "compose" { program = "docker compose"; i = 2 } else if program == "docker-compose" { program = "docker compose" }
        let speaks = Self.speaks.contains(program) || program == "docker compose", own = Self.alone[program == "docker compose" ? "docker" : program] ?? []
        while i < words.count {
            let x = words[i]
            if x.contains("$(") || x.contains("`") { break }   // from here on another command says it
            if x.hasPrefix("-"), x.count > 1 {
                options.append(x)
                let file = program == "docker compose" && sub.isEmpty && x == "-f"
                if file || Self.takes.contains(x), !own.contains(x), !x.contains("="), i + 1 < words.count, !words[i + 1].hasPrefix("-") { i += 1; options.append(words[i]) }
            } else if speaks, sub.isEmpty { sub = x } else if !x.contains("$"), !x.contains("`"), !x.contains(")") { args.append(x) }
            i += 1
        }
    }
    /// What follows an option.
    func value(_ names: String...) -> String? {
        for (i, o) in options.enumerated() {
            if names.contains(o), i + 1 < options.count, !options[i + 1].hasPrefix("-") { return options[i + 1] }
            for n in names where n.hasPrefix("--") && o.hasPrefix(n + "=") { return String(o.dropFirst(n.count + 1)) }
        }
        return nil
    }
    func has(_ names: String...) -> Bool { options.contains { o in names.contains { o == $0 || $0.count == 2 && !o.hasPrefix("--") && o.dropFirst().contains($0.last!) && o.allSatisfy { $0.isLetter || $0 == "-" } } } }
}

enum TermNaming {
    static let most = 3
    typealias Said = (en: String, vi: String)

    // MARK: Commands

    /// `all`: every command kept, the one being edited left out.
    /// There is always one for a command that can be kept: a plain one, not sure of itself, where no rule knows it.
    static func command(_ text: String, group: String, among all: [TermCommand], closed: [String] = [], language: Lang = Lang.current) -> TermNames {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TermCommand(text: t).problem == nil else { return TermNames() }
        let secret = TermSecret.isIn(t), here = all.filter { TermFolder.same($0.group, group) }, named = here.filter { !$0.name.isEmpty }
        let lang = self.language(of: named.map(\.name)) ?? language, p = TermParts(t)
        var found: [(name: String, sure: Bool)] = []
        // The library's own words for just this one.
        if lang == Lang.current, let r = TermRecipe.all.first(where: { $0.asks.isEmpty && spaced($0.text) == spaced(t) }) { found.append((r.name, true)) }
        // A secret must not come into a name: then only what the program does is said, never what it is given.
        if !secret { found += pattern(t, p, named).map { ($0, true) } }
        if found.isEmpty || !p.piped, let r = rule(p, lang, bare: secret) { found += r.names.map { ($0, r.sure && !p.piped && !secret) } }
        let low = named.count >= 2 && named.count(where: { $0.name.first?.isLowercase == true }) * 2 > named.count
        let names = good(found.map { styled($0.name, low: low) }, taken: here.map(\.name) + [t])
        if names.isEmpty { return TermNames(list: [plain(t, p, lang, secret: secret, closed: closed, taken: here.map(\.name))]) }
        return TermNames(list: names, sure: names.first.map { n in found.contains { $0.sure && TermFolder.same($0.name, n) } } ?? false)
    }
    /// The command's own words: the program, what it does, what it is about. Of a secret, an address or a key nothing is said.
    static func plain(_ t: String, _ p: TermParts, _ lang: Lang, secret: Bool, closed: [String], taken: [String]) -> String {
        let hidden = closed.map { $0.lowercased() }.filter { $0.count > 2 }
        func fine(_ w: String) -> Bool {
            let low = w.lowercased()
            if low.contains(".ssh/") || low.contains("://") || low.contains("@") || low.contains("$") || low.contains("`") { return false }
            if low.hasPrefix("id_") || low.contains("/id_") || [".pem", ".key", ".ppk", ".p12", ".pfx", ".gpg"].contains(where: low.hasSuffix) { return false }
            return !saysWhere(w) && !hidden.contains(where: low.contains) && w.contains { $0.isLetter || $0.isNumber }
        }
        func short(_ w: String) -> String { let l = w.split(separator: "/").last.map(String.init) ?? w; return l.count > 24 ? String(l.prefix(23)) + "…" : l }
        let some = lang == .vi ? "Lệnh" : "Command"
        // A loop goes by what it does over and over.
        if ["for", "while", "until"].contains(p.program) {
            let inner = p.chain.first { ["do", "then"].contains($0.first ?? "") && $0.count > 1 }?.dropFirst().joined(separator: " ") ?? ""
            let what = inner.isEmpty || secret ? p.program : short(TermParts(inner).program)
            return free(lang == .vi ? "Lặp \(what)" : "\(what) over and over", taken)
        }
        // What only leads up to it is not what it is about.
        if ["sleep", "echo", "export", "set", "source", "true", "clear", "wait"].contains(p.program), !secret,
           let next = p.chain.map({ TermParts($0.joined(separator: " ")) }).first(where: { !$0.program.isEmpty && $0.program != p.program }) {
            return plain(t, next, lang, secret: secret, closed: closed, taken: taken)
        }
        let program = p.program.isEmpty || !fine(p.program) || TermSecret.isIn(p.program) || p.program.contains("=") ? some : short(p.program)
        var words = [program], spare: [String] = []
        if !secret {
            if !p.sub.isEmpty, fine(p.sub) { words.append(short(p.sub)) }
            // What it reads from comes first: `ffmpeg -i a.mov a.mp4` is about a.mov.
            let from = (p.value("-i", "--input", "-in").map { [$0] } ?? []) + p.args, things = from.map { w in w.firstIndex(of: "=").map { String(w[..<$0]) } ?? w }.filter(fine).map(short)
            let flags = p.options.filter { $0.hasPrefix("-") }.map { $0.drop { $0 == "-" }.split(separator: "=").first.map(String.init) ?? "" }.filter { $0.count > 2 && fine($0) }
            if let f = things.first { words.append(f) } else if p.sub.isEmpty, let f = flags.first { words.append(f) }
            spare = Array(things.dropFirst().prefix(2)) + Array(flags.filter { !words.contains($0) }.prefix(2))
        }
        var name = words.joined(separator: " ")
        // The bare command as its own name says nothing: at least that it is run.
        if TermFolder.same(name, t) { name = (lang == .vi ? "Chạy " : "Run ") + name }
        for w in spare where taken.contains(where: { TermFolder.same($0, name) }) { name += " " + w }
        return free(name, taken)
    }
    /// With a number after it when it is taken.
    private static func free(_ name: String, _ taken: [String]) -> String {
        let n = String(name.prefix(54))
        return ([n] + (2...(taken.count + 2)).map { "\(n) \($0)" }).first { x in !taken.contains { TermFolder.same($0, x) } } ?? n
    }
    private static func spaced(_ s: String) -> String { TermParts.split(s).joined(separator: " ") }
    private static func styled(_ s: String, low: Bool) -> String {
        guard let f = s.first else { return s }
        // "SSH web" and "CPU" keep their capitals.
        if low { return s.dropFirst().first?.isUppercase == true ? s : f.lowercased() + s.dropFirst() }
        return s
    }
    /// Not empty, not too long, none twice or nearly so, none that is there already.
    static func good(_ list: [String], taken: [String]) -> [String] {
        var out: [String] = []
        for n in list.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !n.isEmpty && n.count <= 60 && TermCommand.isLine(n) {
            if taken.contains(where: { TermFolder.same($0, n) }) || out.contains(where: { near($0, n) }) { continue }
            out.append(n)
            if out.count == most { break }
        }
        return out
    }
    /// The same words, give or take a small one: not worth a choice.
    static func near(_ a: String, _ b: String) -> Bool {
        let x = Set(TermRecipe.words(a)), y = Set(TermRecipe.words(b))
        if x == y || x.isEmpty || y.isEmpty { return true }
        let more = x.symmetricDifference(y)
        return (x.isSubset(of: y) || y.isSubset(of: x)) && more.isSubset(of: ["xem", "chay", "of", "the", "a", "in", "show", "view", "run", "cua"])
    }
    /// Vietnamese by its marks, English by its plain verbs; nil when the names do not tell.
    static func language(of names: [String]) -> Lang? {
        let marks = names.count { n in n.unicodeScalars.contains { $0.value > 0xBF && $0.properties.isAlphabetic } }
        if marks > 0 { return marks * 4 >= names.count ? .vi : nil }
        let plain: Set<String> = ["restart", "start", "stop", "show", "list", "logs", "follow", "check", "running", "disk", "memory", "open", "deploy", "update", "status", "clean", "connect", "backup", "all", "of", "the", "view"]
        return names.count { !plain.isDisjoint(with: TermRecipe.words($0)) } * 2 >= max(1, names.count) ? .en : nil
    }

    // MARK: The group's own pattern

    /// "docker logs -f api" is "Log api" there, so "docker logs -f web" is "Log web": what differs in the command differs in the name.
    static func pattern(_ text: String, _ p: TermParts, _ named: [TermCommand]) -> [String] {
        let words = TermParts.split(text)
        var out: [(name: String, far: Int)] = []
        for e in named where e.text != text {
            let q = TermParts(e.text)
            guard q.program == p.program, q.sub == p.sub else { continue }
            let its = TermParts.split(e.text)
            var pairs: [(String, String)] = [], loose = 0
            if its.count == words.count { pairs = zip(its, words).filter { $0 != $1 } }
            if its.count != words.count || pairs.contains(where: { $0.0.hasPrefix("-") != $0.1.hasPrefix("-") }) {
                // Other options, the same kind of thing named.
                guard q.args.count == p.args.count, q.piped == p.piped, q.folder == p.folder else { continue }
                pairs = zip(q.args, p.args).filter { $0 != $1 }; loose = 2
            }
            guard !pairs.isEmpty, pairs.count <= 3 else { continue }
            var name = e.name, done = 0, seen: [String: String] = [:]
            for (old, new) in pairs {
                if let s = seen[old] { if s != new { done = -9 }; continue }
                seen[old] = new
                if let n = replacing(old, new, in: name) { name = n; done += 1 } else if !old.allSatisfy(\.isNumber) || !new.allSatisfy(\.isNumber) { done = -9 }
            }
            if done > 0 { out.append((name, pairs.count + loose)) }
        }
        return out.enumerated().sorted { ($0.element.far, $0.offset) < ($1.element.far, $1.offset) }.map(\.element.name)
    }
    /// The old word in the name, whole or by the part of it that differs. nil: the name does not say it.
    static func replacing(_ old: String, _ new: String, in name: String) -> String? {
        for (o, n) in [(old, new), core(old, new), (label(old), label(new))] where !o.isEmpty && !n.isEmpty && o != n && !n.hasPrefix("-") {
            if let r = range(of: o, in: name) {
                let was = name[r], capital = was.first?.isUppercase == true && o.first?.isLowercase == true
                return name.replacingCharacters(in: r, with: capital ? n.prefix(1).uppercased() + n.dropFirst() : n)
            }
        }
        return nil
    }
    private static func range(of w: String, in s: String) -> Range<String.Index>? {
        var from = s.startIndex
        while let r = s.range(of: w, options: .caseInsensitive, range: from..<s.endIndex) {
            func edge(_ c: Character?) -> Bool { c.map { !$0.isLetter && !$0.isNumber } ?? true }
            if edge(r.lowerBound == s.startIndex ? nil : s[s.index(before: r.lowerBound)]), edge(r.upperBound == s.endIndex ? nil : s[r.upperBound]) { return r }
            from = r.upperBound
        }
        return nil
    }
    /// "/var/log/api.log" and "/var/log/web.log" differ in "api" and "web". Whole words only.
    static func core(_ a: String, _ b: String) -> (String, String) {
        func cut(_ s: String) -> [String] {
            var out: [String] = [], now = ""
            for c in s { if c.isLetter || c.isNumber { now.append(c) } else { if !now.isEmpty { out.append(now) }; now = ""; out.append(String(c)) } }
            return now.isEmpty ? out : out + [now]
        }
        var x = cut(a)[...], y = cut(b)[...]
        while let f = x.first, f == y.first { x.removeFirst(); y.removeFirst() }
        while let l = x.last, l == y.last { x.removeLast(); y.removeLast() }
        return (x.joined(), y.joined())
    }

    // MARK: Rules

    /// What something is called: the last part of a path or an address, without its ending.
    static func label(_ s: String) -> String {
        var s = s
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]); s = s.hasSuffix("/") ? String(s.dropLast()) : s; if s.hasPrefix("www.") { s.removeFirst(4) }; return s.split(separator: "?").first.map(String.init) ?? s }
        if s.contains("@"), let h = s.split(separator: "@").last { s = String(h) }
        while s.hasSuffix("/"), s.count > 1 { s.removeLast() }
        if s.contains("/"), let l = s.split(separator: "/").last { s = String(l) }
        for e in [".service", ".log", ".sh", ".py", ".js", ".ts", ".yml", ".yaml", ".conf", ".tar.gz", ".tgz", ".zip", ".sql", ".rb", ".mjs"] where s.count > e.count && s.hasSuffix(e) { return String(s.dropLast(e.count)) }
        return s
    }
    private static func kind(_ p: TermParts, _ lang: Lang) -> String? {
        switch p.program {
        case "docker", "podman": "container"
        case "systemctl", "service", "journalctl": lang == .vi ? "dịch vụ" : "service"
        case "pm2": "app"
        case "docker compose": "Compose"
        default: nil
        }
    }
    /// A name for the commands people keep most. `bare`: nothing of what they are given is said.
    static func rule(_ p: TermParts, _ lang: Lang, bare: Bool = false) -> (names: [String], sure: Bool)? {
        let a = bare ? "" : p.args.prefix(3).map(label).joined(separator: ", "), one = bare ? "" : p.args.first.map(label) ?? "", last = bare ? "" : p.args.last.map(label) ?? ""
        func with(_ s: Said, _ x: String) -> String { let w = lang == .vi ? s.vi : s.en; return x.isEmpty ? w : w + " " + x }
        var list: [String] = [], kinds: [String] = []
        /// `needs`: without a thing named it says nothing.
        func say(_ en: String, _ vi: String, _ x: String = "", needs: Bool = false) {
            guard !needs || !x.isEmpty else { return }
            list.append(with((en, vi), x))
            // Said the short way many say it, and with the program where the same thing may be named in several.
            if lang == .vi, !x.isEmpty, ["Restart", "Start", "Stop", "Reload", "Remove", "Update"].contains(en) { list.append(en + " " + x) }
            // What kind of thing it is, for whoever has an app and a container of one name.
            if !x.isEmpty, !bare, let kind = Self.kind(p, lang), !vi.contains(kind), !en.contains(kind), !vi.contains("image") { kinds.append(with((en, vi), kind + " " + x)) }
        }
        let folder = bare || p.folder.isEmpty || p.folder == "~" ? "" : label(p.folder)
        // Take the code, then build or start: that is how a server is brought up to date.
        if p.program == "git", p.sub == "pull", p.chain.contains(where: { w in w.contains { ["up", "restart", "reload", "build", "deploy"].contains($0) } }) {
            return ([with(("Update", "Cập nhật"), folder.isEmpty ? (lang == .vi ? "code và chạy lại" : "the code and restart") : folder), with(("Deploy", "Deploy"), folder)], !folder.isEmpty && !bare)
        }
        let follows = p.has("-f", "--follow")
        switch p.program {
        case "docker", "podman":
            switch p.sub {
            case "logs": say("Log", "Log", a, needs: true); if follows { say("Follow the log of", "Theo dõi log", a, needs: true) }
            case "restart": say("Restart", "Khởi động lại", a, needs: true)
            case "start": say("Start", "Chạy", a, needs: true)
            case "stop": say("Stop", "Dừng", a, needs: true)
            case "rm": say("Remove container", "Xoá container", a, needs: true)
            case "rmi": say("Remove image", "Xoá image", a, needs: true)
            case "exec", "attach":
                let what = p.args.dropFirst().first.map(label) ?? "sh"
                if bare || ["sh", "bash", "ash", "zsh"].contains(what) { say("Into", "Vào", one, needs: true) } else { say("Run \(what) in", "Chạy \(what) trong", one, needs: true) }
            case "inspect": say("Details of", "Chi tiết", a, needs: true)
            case "pull": say("Get image", "Tải image", a, needs: true)
            case "build": say("Build image", "Build image", bare ? "" : label(p.value("-t", "--tag") ?? ""))
            case "stats": say("CPU and memory of", "CPU và RAM", a); if a.isEmpty { list = [with(("Containers' CPU and memory", "CPU và RAM container"), "")] }
            case "ps": p.has("-a", "--all") ? say("All containers", "Mọi container") : say("Running containers", "Container đang chạy")
            case "images": say("Images", "Các image")
            case "run": say("Run", "Chạy", bare ? "" : p.value("--name").map(label) ?? one, needs: true)
            case "system" where p.args.first == "prune": say("Clean up Docker", "Dọn Docker")
            case "system" where p.args.first == "df": say("Space Docker takes", "Docker chiếm bao nhiêu ổ")
            case "network", "volume": say(p.sub == "network" ? "Docker networks" : "Docker volumes", p.sub == "network" ? "Mạng Docker" : "Volume Docker")
            default: break
            }
        case "docker compose":
            let x = a.isEmpty ? folder : a
            switch p.sub {
            case "up": say("Start", "Chạy", x.isEmpty ? "Compose" : x)
            case "down", "stop": say("Stop", "Dừng", x.isEmpty ? "Compose" : x)
            case "restart": say("Restart", "Khởi động lại", x.isEmpty ? "Compose" : x)
            case "logs": say("Log", "Log", x.isEmpty ? "Compose" : x)
            case "pull": say("Get images for", "Tải image", x.isEmpty ? "Compose" : x)
            case "build": say("Build", "Build", x.isEmpty ? "Compose" : x)
            case "ps": say("State of", "Trạng thái", x.isEmpty ? "Compose" : x)
            case "exec": say("Into", "Vào", one, needs: true)
            default: break
            }
        case "systemctl", "service", "supervisorctl":
            // `service nginx restart` says the thing first.
            let turned = p.program == "service", verb = turned ? p.args.first ?? "" : p.sub, x = bare ? "" : turned ? label(p.sub) : a
            switch verb {
            case "restart": say("Restart", "Khởi động lại", x, needs: true)
            case "start": say("Start", "Chạy", x, needs: true)
            case "stop": say("Stop", "Dừng", x, needs: true)
            case "status": say("State of", "Trạng thái", x, needs: true)
            case "reload": say("Reload", "Nạp lại", x, needs: true)
            case "enable": say("Start at boot:", "Tự chạy khi bật máy:", x, needs: true)
            case "disable": say("Not at boot:", "Không tự chạy:", x, needs: true)
            case "daemon-reload": say("Reload service files", "Nạp lại file dịch vụ")
            case "list-units": p.options.contains { $0.contains("running") } ? say("Running services", "Dịch vụ đang chạy") : say("Services", "Các dịch vụ")
            case "list-timers": say("Timers", "Lịch chạy tự động")
            case "" where p.has("--failed"): say("Failed services", "Dịch vụ bị lỗi")
            default: break
            }
        case "journalctl":
            if p.has("--disk-usage") { say("Space the journal takes", "Log hệ thống nặng bao nhiêu"); break }
            if let level = p.value("-p", "--priority"), p.value("-u", "--unit") == nil { ["err", "3", "crit", "2"].contains(level) ? say("Errors in the system log", "Lỗi trong log hệ thống") : say("System log", "Log hệ thống"); break }
            say("Log", "Log", bare ? "" : (p.value("-u", "--unit") ?? p.options.first { $0.hasPrefix("--unit=") }.map { String($0.dropFirst(7)) }).map(label) ?? one, needs: true)
            if follows, let first = list.first?.dropFirst(4) { say("Follow the log of", "Theo dõi log", String(first)) }
        case "tail", "less", "cat", "bat", "more", "head":
            guard let f = p.args.last, !bare else { break }
            let isLog = f.hasSuffix(".log") || f.contains("/log/") || f.hasSuffix("log")
            if isLog || p.program == "tail" {
                var n = label(f)
                // "access" alone says little: whose it is stands before it.
                if ["access", "error", "out", "output", "app", "debug", "current", "main"].contains(n), let d = f.split(separator: "/").dropLast().last(where: { !["log", "logs", "var", ".", "~", "current", "shared"].contains($0) }) { n = "\(d) \(n)" }
                say("Log", "Log", n); if p.has("-f", "-F") || p.options.contains(where: { $0.hasSuffix("f") }) { say("Follow the log of", "Theo dõi log", n) }
            } else { say("Show", "Xem", f.split(separator: "/").last.map(String.init) ?? "", needs: true) }
        case "nano", "vim", "vi", "nvim", "code", "open", "emacs", "micro": say(p.program == "open" ? "Open" : "Edit", p.program == "open" ? "Mở" : "Sửa", bare ? "" : p.args.last?.split(separator: "/").last.map(String.init) ?? "", needs: true)
        case "ssh", "mosh":
            guard p.args.count > 0, !bare else { break }
            if p.args.count > 1, let r = rule(TermParts(p.args.dropFirst().joined(separator: " ")), lang) { list = r.names.prefix(1).map { $0 + (lang == .vi ? " trên " : " on ") + one } } else { say("SSH", "SSH", one) }
        case "cd": say("Go to", "Vào", one, needs: true)
        case "pm2":
            switch p.sub {
            case "logs", "log": say("Log", "Log", a.isEmpty ? "PM2" : a); say("Follow the log of", "Theo dõi log", a, needs: true)
            case "restart", "reload": say("Restart", "Khởi động lại", a, needs: true)
            case "start": say("Start", "Chạy", a, needs: true)
            case "stop": say("Stop", "Dừng", a, needs: true)
            case "delete": say("Remove from PM2:", "Bỏ khỏi PM2:", a, needs: true)
            case "describe", "show": say("Details of", "Chi tiết", a, needs: true)
            case "list", "ls", "status": say("All apps", "Mọi app")
            case "monit": say("Watch the apps", "Theo dõi các app")
            case "flush": say("Empty the logs", "Xoá sạch log")
            case "save": say("Remember the apps", "Lưu danh sách app")
            default: break
            }
        case "git":
            let x = a
            switch p.sub {
            case "pull": say("Get new code", "Lấy code mới", folder)
            case "push": say("Push the code", "Đẩy code lên", folder)
            case "status": say("What changed", "Có gì thay đổi", folder)
            case "log": say("Last commits", "Commit gần đây", folder)
            case "fetch": say("See what is new", "Xem có code mới không", folder)
            case "diff": say("Lines changed", "Dòng đã sửa", x)
            case "branch": say("Branches", "Các nhánh")
            case "checkout", "switch": say(p.has("-b", "-c") ? "New branch" : "Go to branch", p.has("-b", "-c") ? "Tạo nhánh" : "Sang nhánh", bare ? "" : p.value("-b", "-c") ?? last, needs: true)
            case "stash": p.args.first == "pop" ? say("Take back what was put aside", "Lấy lại phần đã cất") : say("Put changes aside", "Cất tạm thay đổi")
            case "clone": say("Clone", "Tải repo", bare ? "" : last.replacingOccurrences(of: ".git", with: "").split(separator: "/").last.map(String.init) ?? "", needs: true)
            case "commit": say("Commit", "Commit")
            case "merge": say("Merge", "Gộp nhánh", x, needs: true)
            case "remote": say("Remote addresses", "Địa chỉ repo")
            case "reset": p.has("--hard") ? say("Throw changes away, back to", "Bỏ thay đổi, về lại", last) : say("Back to", "Về lại", last)
            default: break
            }
        case "npm", "yarn", "pnpm", "bun":
            var verb = p.sub, x = one
            if verb == "run" || verb == "run-script" { verb = p.args.first ?? ""; x = bare ? "" : p.args.dropFirst().first.map(label) ?? "" }
            let at = folder.isEmpty ? "" : folder
            switch verb {
            case "install", "i", "ci", "add": x.isEmpty ? say("Install packages", "Cài thư viện", at) : say("Install", "Cài", x)
            case "": if p.program == "yarn" { say("Install packages", "Cài thư viện", at) }
            case "dev", "serve", "develop": say("Run dev", "Chạy dev", at)
            case "start": say("Start the app", "Chạy app", at)
            case "build": say("Build", "Build", at.isEmpty ? (lang == .vi ? "dự án" : "the project") : at)
            case "test", "t": say("Run tests", "Chạy test", at)
            case "lint": say("Check the code", "Kiểm tra code", at)
            case "update", "upgrade", "up": say("Update packages", "Cập nhật thư viện", at)
            case "outdated": say("Packages out of date", "Thư viện đã cũ")
            case "uninstall", "remove", "rm": say("Remove package", "Gỡ thư viện", x, needs: true)
            default: if !bare, p.sub.hasPrefix("run") || p.program != "npm" { say("Run", "Chạy", verb.replacingOccurrences(of: ":", with: " ") + (at.isEmpty ? "" : " " + at)) }
            }
        case "make", "just", "task": say("Make", "Chạy", bare ? "" : p.sub.isEmpty ? folder : p.sub, needs: true)
        case "kubectl", "k":
            let space = bare ? "" : p.value("-n", "--namespace").map { " " + $0 } ?? "", second = bare ? "" : p.args.dropFirst().first.map(label) ?? one
            switch p.sub {
            case "get": if let what = p.args.first { let n = ["pods", "po", "pod"].contains(what) ? "Pod" : ["svc", "services", "service"].contains(what) ? "Service" : ["deploy", "deployments", "deployment"].contains(what) ? "Deployment" : ["nodes", "node", "no"].contains(what) ? "Node" : what; say("All:", "Các", n + space) }
            case "logs": say("Log", "Log", one + space, needs: true)
            case "describe": say("Details of", "Chi tiết", second, needs: true)
            case "delete": say("Delete", "Xoá", second, needs: true)
            case "rollout": if p.args.first == "restart" { say("Restart", "Khởi động lại", last, needs: true) } else { say("Rollout of", "Tiến độ triển khai", last, needs: true) }
            case "apply": say("Apply", "Áp dụng", bare ? "" : p.value("-f").map(label) ?? "", needs: true)
            case "exec": say("Into", "Vào", one, needs: true)
            case "scale": say("Scale", "Đổi số bản chạy", last, needs: true)
            case "top": say("CPU and memory of", "CPU và RAM", one, needs: true)
            default: break
            }
        case "psql", "mysql", "mariadb", "mongosh", "mongo", "sqlite3":
            let kind = ["psql": "Postgres", "mysql": "MySQL", "mariadb": "MariaDB", "sqlite3": "SQLite"][p.program] ?? "MongoDB"
            say("Database", "Database", bare ? kind : (p.value("-d", "--dbname") ?? p.args.last).map(label) ?? kind)
        case "pg_dump", "mysqldump", "mongodump": say("Back up database", "Sao lưu database", bare ? "" : (p.value("-d", "--dbname") ?? p.args.last).map(label) ?? "")
        case "redis-cli": p.args.first?.lowercased() == "ping" ? say("Is Redis up", "Redis có chạy không") : p.args.first?.lowercased() == "monitor" ? say("Watch Redis", "Theo dõi Redis") : say("Into Redis", "Vào Redis")
        case "curl", "wget", "http": if let u = p.args.last(where: { $0.contains(".") || $0.contains("localhost") || $0.contains("://") }) ?? p.args.last, !bare { p.has("-I") ? say("Answer of", "Trả lời của", label(u)) : p.program == "wget" ? say("Download", "Tải", label(u).split(separator: "/").last.map(String.init) ?? "") : say("Call", "Gọi", label(u)) }
        case "ping": say("Ping", "Ping", last, needs: true)
        case "dig", "nslookup", "host": say("Address of", "Địa chỉ của", last, needs: true)
        case "traceroute", "mtr": say("Way to", "Đường đi tới", last, needs: true)
        case "lsof", "fuser", "ss", "netstat":
            let port = (p.options + p.args).compactMap { s in s.split(separator: ":").last.flatMap { Int($0.split(separator: "/")[0]) } }.first { $0 > 0 && $0 < 65536 }
            if let port, !bare, p.chain.contains(where: { $0.contains("kill") }) { say("Free port", "Dừng thứ dùng cổng", "\(port)") }
            else if p.program == "ss", p.has("-s") { say("Number of connections", "Số kết nối đang có") }
            else if let port, !bare { say("Who has port", "Ai đang dùng cổng", "\(port)") } else if p.program != "fuser", p.args.isEmpty, p.options.contains(where: { $0.contains("l") || $0.contains("TCP") }) { say("Open ports", "Cổng đang mở") }
        case "df": say("Disk space", "Ổ đĩa còn trống", one)
        case "du": one.isEmpty || [".", "*"].contains(one) ? say("Size of the folders here", "Dung lượng thư mục ở đây") : say("Size of", "Dung lượng", one)
        case "free": say("Memory", "Bộ nhớ")
        case "top", "htop", "btop", "glances": say("What is running", "Máy đang chạy gì")
        case "ps":
            let by = p.options.joined(separator: " ")
            by.contains("cpu") ? say("Uses most CPU", "Tốn CPU nhất") : by.contains("mem") || by.contains("rss") ? say("Uses most memory", "Tốn RAM nhất") : say("Running processes", "Tiến trình đang chạy")
        case "who", "w": say("Who is signed in", "Ai đang đăng nhập")
        case "last": say("Last sign-ins", "Các lần đăng nhập gần đây")
        case "ip", "ifconfig": if p.program == "ifconfig" || p.args.contains(where: { $0.hasPrefix("a") }) { say("Addresses of this machine", "Địa chỉ IP của máy") } else if p.args.contains(where: { $0.hasPrefix("r") }) { say("Network routes", "Đường đi của mạng") }
        case "ssh-add": p.has("-l", "-L") ? say("Keys the agent holds", "Key đang nạp sẵn") : p.has("-D") ? say("Forget the keys", "Bỏ các key đã nạp") : say("Load a key", "Nạp key")
        case "ssh-keygen": p.has("-R") ? say("Forget a server's key", "Quên key của server") : p.has("-t") || p.options.isEmpty ? say("Make a new key", "Tạo key mới") : ()
        case "kill": say("Stop process", "Dừng tiến trình", bare ? "" : one.allSatisfy(\.isNumber) ? one : "")
        case "uptime": say("Up since", "Máy chạy bao lâu")
        case "nvidia-smi": say("Graphics card", "Card đồ hoạ")
        case "reboot": say("Restart the machine", "Khởi động lại máy")
        case "poweroff", "shutdown": p.has("-r") ? say("Restart the machine", "Khởi động lại máy") : say("Turn the machine off", "Tắt máy")
        case "crontab": p.has("-e") ? say("Edit scheduled jobs", "Sửa việc chạy theo giờ") : say("Scheduled jobs", "Việc chạy theo giờ")
        case "nginx" where p.has("-t") && p.chain.contains { $0.contains("reload") || $0.contains("restart") }: say("Check, then reload Nginx", "Kiểm tra rồi nạp lại Nginx")
        case "nginx": p.has("-t") ? say("Check Nginx settings", "Kiểm tra cấu hình Nginx") : p.options.contains("reload") ? say("Reload Nginx", "Nạp lại Nginx") : ()
        case "certbot": p.sub == "renew" ? say("Renew certificates", "Gia hạn chứng chỉ") : p.sub == "certificates" ? say("Certificates", "Các chứng chỉ") : ()
        case "ufw": p.sub == "status" ? say("Firewall", "Tường lửa") : p.sub == "allow" ? say("Open port", "Mở cổng", one, needs: true) : ()
        case "apt", "apt-get", "dnf", "yum", "brew":
            switch p.sub {
            case "update", "upgrade", "full-upgrade": say("Update packages", "Cập nhật phần mềm")
            case "install": say("Install", "Cài", a, needs: true)
            case "remove", "purge", "uninstall": say("Remove", "Gỡ", a, needs: true)
            case "autoremove", "clean", "cleanup": say("Clean up packages", "Dọn gói thừa")
            case "list": say("Packages installed", "Phần mềm đã cài")
            case "services": say(p.args.first == "restart" ? "Restart" : "Services", p.args.first == "restart" ? "Khởi động lại" : "Dịch vụ", p.args.count > 1 ? last : "")
            default: break
            }
        case "pip", "pip3", "uv", "composer", "cargo", "go", "swift", "flutter", "gradle", "mvn", "terraform", "helm":
            let tool = p.program.prefix(1).uppercased() + p.program.dropFirst()
            switch p.sub {
            case "install", "add", "get", "require": bare || one.isEmpty || one == "requirements.txt" || one.hasPrefix(".") ? say("Install packages", "Cài thư viện", folder) : say("Install", "Cài", one)
            case "sync", "tidy": say("Install packages", "Cài thư viện", folder)
            case "build": say("Build", "Build", folder.isEmpty ? tool : folder)
            case "run": say("Run", "Chạy", folder.isEmpty ? (one.isEmpty ? tool : one) : folder)
            case "test": say("Run tests", "Chạy test", folder)
            case "plan": say("What Terraform would change", "Terraform sẽ đổi gì")
            case "apply": say("Apply with Terraform", "Áp dụng Terraform")
            case "init": say("Set up", "Khởi tạo", tool)
            case "upgrade": say("Update", "Cập nhật", one.isEmpty ? tool : one)
            case "list", "ls": say("List of", "Danh sách", tool)
            default: break
            }
        case "python", "python3", "node", "ruby", "php", "bash", "sh", "zsh", "deno", "ts-node", "tsx", "perl":
            let script = p.program == "php" ? p.sub : p.args.first ?? ""
            if p.program == "php", script == "artisan" { say("Artisan", "Artisan", one, needs: true) } else if let m = p.value("-m"), !bare { m == "http.server" ? say("Web server here", "Web server ở đây") : say("Run", "Chạy", m) } else { 
                let then = p.program == "php" ? "" : p.args.dropFirst().first.map(label) ?? ""
                say("Run", "Chạy", bare || script.isEmpty ? "" : label(script) + (then.isEmpty || then.count > 20 ? "" : " " + then), needs: true)
            }
        case "rsync", "scp", "cp", "mv":
            guard p.args.count > 1, !bare else { break }
            func side(_ s: String) -> String { s.contains(":") && !s.hasPrefix("/") ? label(String(s.split(separator: ":")[0])) : label(s) }
            let to = side(p.args.last!)
            list.append(with(p.program == "mv" ? ("Move", "Dời") : ("Copy", "Chép"), label(p.args[0].split(separator: ":").last.map(String.init) ?? "")) + (to == "." ? (lang == .vi ? " về đây" : " here") : (lang == .vi ? " sang " : " to ") + to))
        case "tar": p.options.contains { $0.contains("t") && !$0.contains("x") } ? say("What is in", "Xem bên trong", last, needs: true) : p.options.contains { $0.contains("c") } || p.args.first?.hasPrefix("c") == true ? say("Pack", "Nén", bare ? "" : p.args.count > 1 ? last : one, needs: true) : p.options.contains { $0.contains("x") } || p.args.first?.hasPrefix("x") == true ? say("Unpack", "Giải nén", last, needs: true) : ()
        case "unzip", "gunzip": say("Unpack", "Giải nén", one, needs: true)
        case "zip", "gzip": say("Pack", "Nén", last, needs: true)
        case "pkill", "killall": say("Stop", "Dừng", last, needs: true)
        case "find": if let n = p.words.firstIndex(where: { $0 == "-name" || $0 == "-iname" }), n + 1 < p.words.count, !bare { p.has("-delete") || p.words.contains("-delete") ? say("Delete files", "Xoá file", p.words[n + 1].trimmingCharacters(in: CharacterSet(charactersIn: "*"))) : say("Find file", "Tìm file", p.words[n + 1].trimmingCharacters(in: CharacterSet(charactersIn: "*"))) } else if let n = p.words.firstIndex(of: "-size"), n + 1 < p.words.count { p.words[n + 1].hasPrefix("+") ? say("Files over", "File trên", String(p.words[n + 1].dropFirst())) : say("Files by size", "File theo dung lượng") }
        case "ssh-copy-id": say("Let my key in on", "Cho key vào", last, needs: true)
        case "dmesg" where p.chain.contains { $0.contains { $0.lowercased().contains("oom") || $0.lowercased().contains("out of memory") } }: say("Killed for lack of memory", "Bị dừng vì hết RAM")
        case "dmesg": say("Kernel log", "Log nhân hệ thống")
        case "ls": one.isEmpty ? (p.options.contains { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("t") } ? say("Files, latest first", "File mới sửa trước") : say("Files here", "File ở đây")) : say("Files in", "File trong", one)
        case "mkdir": say("Make folder", "Tạo thư mục", last, needs: true)
        case "rm": say("Delete", "Xoá", a, needs: true)
        case "grep", "rg", "ag": if p.args.count > 1, !bare { say("Find “\(one)” in", "Tìm “\(one)” trong", [".", "*"].contains(last) ? (lang == .vi ? "đây" : "here") : last) } else { say("Find", "Tìm", one.isEmpty ? "" : "“\(one)”", needs: true) }
        case "tmux", "screen": if p.sub == "attach" || p.sub == "a" || p.sub == "at" { say("Back into tmux", "Vào lại tmux", bare ? "" : p.value("-t") ?? "") } else if p.sub == "ls" { say("Sessions of tmux", "Các phiên tmux") } else if p.sub.hasPrefix("new") { say("New tmux", "Phiên tmux mới", bare ? "" : p.value("-s") ?? "") }
        case "ansible-playbook": say("Ansible", "Ansible", one, needs: true)
        case "ollama": p.sub == "run" ? say("Talk to", "Hỏi", one, needs: true) : p.sub == "list" || p.sub == "ls" ? say("Models here", "Các model trên máy") : p.sub == "ps" ? say("Models in memory", "Model đang nạp") : ()
        case "wrangler", "vercel": p.sub == "deploy" || p.sub.isEmpty ? say("Deploy", "Deploy", folder) : p.sub == "dev" ? say("Run dev", "Chạy dev", folder) : p.sub == "tail" || p.sub == "logs" ? say("Log", "Log", one.isEmpty ? folder : one) : ()
        default:
            // A script of one's own is known by its name.
            if p.program.hasPrefix("./") || p.program.hasPrefix("~/") || ["sh", "py", "js", "rb"].contains(p.program.split(separator: ".").last.map(String.init) ?? "") , !bare { say("Run", "Chạy", label(p.program) + (one.isEmpty || one.count > 20 ? "" : " " + one)) }
        }
        return list.isEmpty ? nil : (list + kinds, true)
    }

    // MARK: Servers and groups of them

    /// From the address, the user and the names there are. Never leaves this Mac.
    static func server(_ address: String, user: String, among others: [TermServer], language: Lang = Lang.current) -> [String] {
        let a = address.trimmingCharacters(in: .whitespaces).lowercased()
        guard a.count > 1, TermServer(name: "x", address: a).problem() == nil else { return [] }
        let names = others.map(\.name), ip = a.split(separator: ".").compactMap { Int($0) }, isIP = ip.count == 4 && a.split(separator: ".").count == 4
        let low = names.count >= 2 && names.count(where: { $0.first?.isLowercase == true }) * 2 > names.count, dash = names.count(where: { $0.contains("-") && !$0.contains(" ") }) * 2 > names.count
        func dressed(_ s: String) -> String {
            let words = s.split(whereSeparator: { " -_".contains($0) }).map(String.init), t = words.joined(separator: dash ? "-" : words.count > 1 && low ? "-" : " ")
            if low || dash { return t.lowercased() }
            return words.enumerated().map { i, w in ["api", "db", "vpn", "dns", "cdn", "aws"].contains(w.lowercased()) ? w.uppercased() : i == 0 ? w.prefix(1).uppercased() + w.dropFirst() : w }.joined(separator: " ")
        }
        var out: [String] = []
        if isIP || a.contains(":") {
            // The family of the nearest neighbour first: web-1 and web-2 on the same net give web-3.
            let net = ip.prefix(3).map(String.init).joined(separator: ".") + "."
            let near = isIP ? others.filter { $0.address.hasPrefix(net) }.map(\.name) : []
            out += next(near, least: 1) + next(names, least: 2)
            let end = isIP ? "\(ip[3])" : a.split(separator: ":").last.map(String.init) ?? ""
            let who = ["", "root", "ubuntu", "admin", "ec2-user", "debian", "centos", "user", "deploy", "opc"].contains(user.lowercased()) ? "Server" : user
            let last = isIP ? "\(ip[2]).\(end)" : end
            let plain = dressed("\(who) \(end)")
            out.append(names.contains { TermFolder.same($0, plain) } ? dressed("\(who) \(last)") : plain)
            if who != "Server" { out.append(dressed("Server \(end)")) }
        } else {
            var parts = a.split(separator: ".").map(String.init)
            if parts.count > 1 {   // "shop" of shop.com.vn
                parts.removeLast()
                if parts.count > 1, ["com", "net", "org", "co", "edu", "gov"].contains(parts.last!) { parts.removeLast() }
            }
            parts.removeAll { ["www", "ssh", "server", "vps", "local", "internal", "lan", "home"].contains($0) }
            parts = parts.map { $0.hasPrefix("ec2-") || $0.hasPrefix("ip-") ? "aws " + ($0.split(separator: "-").last ?? "") : $0 }.filter { !["compute", "compute-1", "amazonaws"].contains($0) && !$0.hasPrefix("ap-") && !$0.hasPrefix("us-") && !$0.hasPrefix("eu-") }
            if let f = parts.first {
                if parts.count > 1 { out.append(dressed(f + " " + parts.last!)) }
                out.append(dressed(f))
                if parts.count > 1 { out.append(dressed(parts.last!)) }
            }
        }
        let list = good(out, taken: names)
        return list.isEmpty ? [free("Server", names)] : list
    }
    /// The next of a row: web-1, web-2, web-3. `least`: so many there must be before it is a row.
    private static func next(_ names: [String], least: Int) -> [String] {
        var rows: [(stem: String, most: Int, wide: Int, n: Int)] = []
        for n in names {
            let digits = String(n.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
            guard !digits.isEmpty, digits.count < 4, digits.count < n.count, let v = Int(digits) else { continue }
            let stem = String(n.dropLast(digits.count))
            guard !stem.hasSuffix("."), stem.contains(where: \.isLetter) else { continue }
            if let i = rows.firstIndex(where: { TermFolder.same($0.stem, stem) }) { rows[i].most = max(rows[i].most, v); rows[i].n += 1; rows[i].wide = max(rows[i].wide, digits.count) } else { rows.append((stem, v, digits.hasPrefix("0") ? digits.count : 1, 1)) }
        }
        return rows.filter { $0.n >= least }.sorted { $0.n > $1.n }.map { r in let s = "\(r.most + 1)"; return r.stem + String(repeating: "0", count: max(0, r.wide - s.count)) + s }
    }
    /// What the servers of a group have in common in their names.
    static func group(_ servers: [String], taken: [String]) -> [String] {
        var seen = Set<String>()
        let names = servers.filter { seen.insert($0.lowercased()).inserted }
        guard names.count >= 1, servers.count >= 2 else { return [] }
        func words(_ s: String) -> [String] { s.split(whereSeparator: { " -_.".contains($0) }).map(String.init) }
        let cut = names.map(words)
        func shared(_ lists: [[String]]) -> [String] { var out: [String] = []; for (i, w) in lists[0].enumerated() where lists.allSatisfy({ $0.count > i && TermFolder.same($0[i], w) }) && out.count == i { out.append(w) }; return out }
        func title(_ w: [String]) -> String { let s = w.joined(separator: " "); return s.prefix(1).uppercased() + s.dropFirst() }
        var out: [String] = []
        if names.count > 1 {
            for w in [shared(cut), Array(shared(cut.map { $0.reversed() }).reversed())] where !w.isEmpty && !w.allSatisfy({ $0.allSatisfy(\.isNumber) }) { out.append(title(w)) }
            if names.count == 2 { out.append(names.joined(separator: " + ")) }
        } else { out.append(L("\(names[0]), \(servers.count) screens", "\(names[0]), \(servers.count) màn")) }
        let list = good(out.filter { $0.count <= 40 }, taken: taken)
        return list.isEmpty ? [free(L("Group \(taken.count + 1)", "Nhóm \(taken.count + 1)"), taken)] : list
    }

    // MARK: What a model is asked

    static let system = "Suggest 3 different names for the last shell command, best first, one per line, nothing else. At most 5 words each, in the language and style of the names above."
    /// The most a request may be, the shape of its answer counted in. A ceiling: nothing is added only to fill it.
    static let longest = 1000
    /// Three names and no more. Keys rather than a list: Claude cannot hold a list to three.
    static let keys = ["best", "second", "third"]
    static var shape: [String: Any] { ["type": "object", "properties": Dictionary(uniqueKeysWithValues: keys.map { ($0, ["type": "string"]) }), "required": keys, "additionalProperties": false] }
    /// The shape and what the providers put round it.
    static let shapeCost = 120
    private static let wide = 160, examples = 20

    /// A careful guess, more rather than less: about three letters of a command to a token, and more tokens for letters with marks.
    static func tokens(_ s: String) -> Int {
        var plain = 0, marked = 0
        for u in s.unicodeScalars { if u.value < 128 { plain += 1 } else { marked += 1 } }
        return (plain + 2) / 3 + marked * 3 / 2 + 1
    }
    /// How alike two commands are; more is nearer.
    static func alike(_ a: TermParts, _ b: TermParts) -> Int {
        guard !a.words.isEmpty, !b.words.isEmpty else { return 0 }
        let x = Set(a.words), y = Set(b.words)
        return (a.program == b.program ? 400 : 0) + (a.program == b.program && a.sub == b.sub && !a.sub.isEmpty ? 300 : 0) + x.intersection(y).count * 100 / max(1, x.union(y).count)
    }
    /// Another machine is named in it: signed in to, copied to, or by its number. This Mac's own numbers say nothing.
    static func saysWhere(_ s: String) -> Bool {
        let reach: Set<String> = ["ssh", "scp", "sftp", "mosh", "ssh-copy-id", "autossh"]
        if TermParts.split(s).contains(where: { reach.contains($0) || $0.contains("@") && !$0.hasPrefix("@") && !$0.contains("/") || $0.range(of: #"^[\w.-]+@[\w.-]+:"#, options: .regularExpression) != nil }) { return true }
        if s.range(of: #"(^|[^0-9.])(?!127\.|0\.0\.0\.0)\d{1,3}(\.\d{1,3}){3}($|[^0-9.])"#, options: .regularExpression) != nil { return true }
        return s.range(of: #"\b[0-9a-fA-F]{1,4}(:[0-9a-fA-F]{0,4}){3,}"#, options: .regularExpression) != nil
    }
    /// The one question, or nil when this command must not leave: it looks as if it had a secret in it, or it has the address of a server.
    /// `closed`: the addresses of the servers kept.
    static func question(_ text: String, group: String, among all: [TermCommand], closed: [String] = []) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces), rules = TermSecret.rules()
        let hidden = closed.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { $0.count > 2 }
        func fine(_ s: String) -> Bool { !TermSecret.isIn(s, rules) && !hidden.contains { s.lowercased().contains($0) } && !saysWhere(s) }
        guard t.count > 1, TermCommand.isLine(t), fine(t) else { return nil }
        func cut(_ s: String) -> String { let s = s.trimmingCharacters(in: .whitespaces); return s.count > wide ? String(s.prefix(wide - 1)) + "…" : s }
        let me = TermParts(t), last = cut(t) + " =>"
        var room = longest - tokens(system) - shapeCost - tokens(last) - 8
        func line(_ c: String, _ n: String) -> String { cut(c) + " => " + n }
        /// Takes what fits, the nearest first. The rules for secrets are slow, so only those that would go are looked at.
        func take(_ list: [TermCommand], _ most: Int, head: (TermCommand) -> String = { _ in "" }) -> [TermCommand] {
            var out: [TermCommand] = []
            for c in list.map({ ($0, alike(TermParts($0.text), me)) }).enumerated().sorted(by: { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }).map(\.element.0) {
                if out.count == most { break }
                let cost = tokens(line(c.text, c.name)) + 1 + tokens(head(c))
                guard cost <= room, TermCommand.isLine(c.text), TermCommand.isLine(c.name), fine(c.text), fine(c.name), fine(c.group) else { continue }
                room -= cost; out.append(c)
            }
            return out
        }
        let named = all.filter { !$0.name.isEmpty && $0.text != t }, title = fine(group) ? group : ""
        if !title.isEmpty { room -= tokens("Group: " + title) + 1 }
        let here = take(named.filter { TermFolder.same($0.group, group) }, examples)
        let there = here.count < 5 ? take(named.filter { !TermFolder.same($0.group, group) && !$0.group.isEmpty && alike(TermParts($0.text), me) >= 400 }, 5, head: { "Group: " + $0.group }) : []
        var ready = take(TermRecipe.all.filter { $0.text != t && alike(TermParts($0.text), me) >= 400 }.map(\.command), 3)
        // With nothing at all to go by, two of the library show the language and the length.
        if here.isEmpty, there.isEmpty, ready.isEmpty { ready = take(Array(TermRecipe.all.prefix(2)).map(\.command), 2) }
        // The nearest stand last: a small model follows what is closest.
        var out = ready.reversed().map { line($0.text, $0.name) }, group = ""
        for c in there.reversed() { if c.group != group { group = c.group; out.append("Group: " + c.group) }; out.append(line(c.text, c.name)) }
        if !title.isEmpty { out.append("Group: " + title) }
        out += here.reversed().map { line($0.text, $0.name) }
        return (out + [last]).joined(separator: "\n")
    }

    /// What stands whole under the keys, or in a list. nil: it is not JSON at all.
    private static func shaped(_ s: String) -> [String]? {
        func words(_ pattern: String, in s: Substring) -> [String] {
            guard let rule = try? Regex(pattern) else { return [] }
            return s.matches(of: rule).compactMap { m in m.output.last?.substring.flatMap { (try? JSONSerialization.jsonObject(with: Data("\"\($0)\"".utf8), options: .fragmentsAllowed)) as? String } }
        }
        let any = s.contains("{") && keys.contains { s.contains("\"\($0)\"") }
        if any { return words(#""(?:best|second|third)"\s*:\s*"((?:[^"\\]|\\.)*)""#, in: s[...]) }
        if let open = s.firstIndex(of: "["), s[..<open].allSatisfy({ !$0.isLetter }) || s.contains("[\"") { return words(#""((?:[^"\\]|\\.)*)""#, in: s[open...]) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") ? [] : nil
    }
    /// The names in an answer. Small models put numbers, bullets, quotes or a sentence round them. Whatever is left is only ever a name.
    static func read(_ answer: String, command: String, taken: [String]) -> [String] {
        var s = String(answer.prefix(4000))
        if let end = s.range(of: "</think>", options: .backwards) { s = String(s[end.upperBound...]) } else if s.contains("<think>") { return [] }
        // The shape that was asked for, whole, cut off or with words round it. A model may put all three into one of them.
        if let named = shaped(s) { s = named.joined(separator: "\n") }
        var lines = s.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        // It would not: none of it is a name.
        if lines.contains(where: { l in ["i'm ", "i’m ", "i am ", "i can", "sorry", "xin loi", "toi "].contains(where: TermRecipe.bare(l.trimmingCharacters(in: .whitespaces)).hasPrefix) }) { return [] }
        if lines.count == 1, lines[0].contains(",") { lines = lines[0].split(separator: ",").map(String.init) }
        let around = CharacterSet(charactersIn: "\"'`“”‘’«»*_#").union(.whitespaces)
        let names = lines.compactMap { l -> String? in
            var n = String(String.UnicodeScalarView(l.unicodeScalars.filter { $0.value >= 32 && !(127..<160).contains($0.value) && !$0.properties.isDefaultIgnorableCodePoint }))
            if let r = n.range(of: "=>", options: .backwards) { n = String(n[r.upperBound...]) }
            n = n.replacingOccurrences(of: #"^[\s*•·\-–—]*(?:\(?\d{1,2}[.):]\s*)?[\s*•·\-–—]*"#, with: "", options: .regularExpression)
            n = n.trimmingCharacters(in: around)
            if n.hasSuffix(":") { return nil }
            while let c = n.last, ".;,!".contains(c) { n.removeLast() }
            n = n.trimmingCharacters(in: around)
            let low = TermRecipe.bare(n)
            if ["sure", "here ", "here'", "okay", "certainly", "duoi day", "day la", "note", "the command", "names"].contains(where: low.hasPrefix) { return nil }
            guard n.contains(where: \.isLetter), n.count <= 48, n.split(separator: " ").count <= 7, !n.contains("|"), !n.contains("```"), !n.contains("<") else { return nil }
            return n
        }
        return good(names, taken: taken + [command])
    }
}
