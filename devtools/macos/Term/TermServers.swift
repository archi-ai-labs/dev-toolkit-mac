import Foundation

/// Names from `~/.ssh/config`, to pick from. Only the `Host` words are read; keys, users and addresses stay with ssh.
enum SSHHosts {
    /// A name that can stand on a command line as it is: no option, no pattern, nothing a shell would read.
    static func isPlain(_ s: String) -> Bool {
        guard let f = s.utf8.first, f != UInt8(ascii: "-"), s.utf8.count <= 255 else { return false }
        return s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || "._-@:%+".utf8.contains($0) }
    }

    /// The names in one file, in its order, and the files it includes.
    static func parse(_ text: String) -> (hosts: [String], includes: [String]) {
        var hosts: [String] = [], includes: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var words: [String] = [], word = "", quoted = false, any = false
            for c in raw {
                if c == "\"" { quoted.toggle(); any = true; continue }
                if !quoted, c == "#", word.isEmpty { break }
                if !quoted, c == " " || c == "\t" || (c == "=" && words.count == (any || !word.isEmpty ? 0 : 1)) {
                    if any || !word.isEmpty { words.append(word); word = ""; any = false }
                    continue
                }
                word.append(c)
            }
            if any || !word.isEmpty { words.append(word) }
            switch words.first?.lowercased() {
            case "host": hosts += words.dropFirst().filter(isPlain)
            case "include": includes += words.dropFirst()
            default: break
            }
        }
        return (hosts, includes)
    }

    /// Every name of the config file and of those it includes, each once.
    static func list(home: String = NSHomeDirectory()) -> [String] {
        let folder = home + "/.ssh"
        var out: [String] = [], seen = Set<String>(), files = Set<String>()
        func read(_ path: String, _ depth: Int) {
            guard depth < 8, files.count < 64, files.insert(path).inserted,
                  let data = FileManager.default.contents(atPath: path), data.count < 4 << 20 else { return }
            let p = parse(String(decoding: data, as: UTF8.self))
            for h in p.hosts where seen.insert(h).inserted { out.append(h) }
            for i in p.includes {
                let full = i.hasPrefix("~/") ? home + i.dropFirst(1) : i.hasPrefix("/") ? i : folder + "/" + i
                var g = glob_t()
                defer { globfree(&g) }
                guard glob(full, 0, nil, &g) == 0 else { continue }
                for k in 0..<Int(g.gl_pathc) { if let c = g.gl_pathv[k] { read(String(cString: c), depth + 1) } }
            }
        }
        read(folder + "/config", 0)
        return out
    }
}

/// The command behind "View log". It is shown, and runs only when the person presses Run.
struct LogCommand: Equatable {
    enum Source: String, CaseIterable { case docker, pm2, journal, file }
    var source: Source, name: String
    var lastLines = true, errorsOnly = false

    static let lines = 200
    static let errors = "error|fatal|panic|exception|critical|traceback|fail"

    /// One word for the shell, whatever is in it.
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// What is wrong with the name: control characters would press keys, a leading dash would be read as an option.
    enum Problem { case empty, control, dash, long }
    var problem: Problem? {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return .empty }
        if n.unicodeScalars.contains(where: { $0.value < 32 || (127..<160).contains($0.value) || $0.properties.generalCategory == .lineSeparator || $0.properties.generalCategory == .paragraphSeparator }) { return .control }
        if n.hasPrefix("-") { return .dash }
        return n.utf8.count > 1000 ? .long : nil
    }

    /// nil while the name will not do.
    var text: String? {
        guard problem == nil else { return nil }
        let n = name.trimmingCharacters(in: .whitespaces), q = Self.quote(n), count = lastLines ? Self.lines : 0
        var c: String
        switch source {
        case .docker: c = "docker logs --tail \(count) -f \(q) 2>&1"
        case .pm2: c = "pm2 logs \(q) --raw --lines \(count)"
        case .journal: c = "journalctl -u \(q) -n \(count) -f --no-pager -o short-iso"
        case .file:   // ~/ is the home folder only outside quotes
            c = "tail -n \(count) -F " + (n.hasPrefix("~/") ? "~/" + Self.quote(String(n.dropFirst(2))) : q)
        }
        if errorsOnly { c += (source == .docker ? "" : " 2>&1") + " | grep --line-buffered -iE \(Self.quote(Self.errors))" }
        return c
    }
}
