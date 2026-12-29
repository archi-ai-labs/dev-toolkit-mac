import Foundation

// Which commands were run, read off the screen and never from the keys. When Return is pressed the terminal waits for the line to
// be finished, and takes what the shell shows after its prompt. What is typed while nothing is shown (a password) is therefore
// never there to be taken. Where it is not plain that a shell was asking, nothing is taken.

/// Held by a terminal's core, under the same lock.
final class TermWatch {
    /// Off: nothing is looked at.
    var on = false { didSet { if !on { forget() } } }
    /// A command as it stood on the screen. Called while the core is working: it must only hand it on.
    var onRan: (String) -> Void = { _ in }

    /// How the line stood before the first key: what is left of the cursor is the prompt, what is right of it (zsh) goes away.
    private struct Mark { var row: Int, prompt: [UInt32], right: [UInt32], fine: Bool }
    private var typing: Mark?, sent: [Mark?] = [], last: [UInt32] = [], lastRight = false, tries = 0
    /// The line taken last, until another key: a shell may leave it in two steps.
    private var taken = -1
    /// Return was pressed, and the line is not finished yet.
    private(set) var waits = false

    private func forget() { typing = nil; sent = []; last = []; lastRight = false; waits = false }

    /// Told of what goes to the program before it goes. Only where the line is, and whether it is Return, is of interest.
    func pressed(_ bytes: [UInt8], _ core: TermCore) {
        guard on else { return }
        guard !core.isAlternate else { typing = nil; sent = []; waits = false; return }
        // What is pasted in one piece does not press Return, however many lines it has.
        let pasted = bytes.starts(with: Array("\u{1b}[200~".utf8))
        for (i, b) in bytes.enumerated() {
            switch b {
            case 10, 13:
                if pasted { continue }
                if i == 0, typing == nil { typing = mark(core) }   // after an arrow of another kind, or nothing at all
                if sent.count > 50 { sent.removeFirst() }
                sent.append(typing); typing = nil
                waits = true; tries = 400
            case 3, 28: typing = nil; sent = []; waits = false   // Ctrl-C, \: the line is left, and what was typed ahead is thrown away
            case 4, 26: typing = nil
            default:
                if i > 0, typing != nil || !sent.isEmpty && bytes.count > 1 { continue }
                let now = typing
                if now == nil { typing = mark(core) } else if !now!.fine, start(core) != now!.row { typing = mark(core) }   // the prompt came later than the key
            }
        }
    }
    private func start(_ core: TermCore) -> Int { Self.whole(core).row }
    private func mark(_ core: TermCore) -> Mark {
        taken = -1
        let l = Self.whole(core), p = Array(l.text[..<l.cursor])
        var right = Array(l.text[l.cursor...]); while right.last == 32 { right.removeLast() }
        return Mark(row: l.row, prompt: p, right: right, fine: !l.long && TermPrompt.isPrompt(Self.string(p)))
    }

    /// The cursor is about to leave the line.
    func finished(_ core: TermCore) {
        guard !core.isAlternate else { return }
        let l = Self.whole(core)
        guard !l.long else { return miss() }
        guard l.row != taken else { return }
        for (i, m) in sent.enumerated() {
            guard let m else { continue }
            if m.fine, l.text.starts(with: m.prompt) { return take(l, m.prompt, m.right, through: i) }
            if !m.fine, !m.prompt.isEmpty, m.row == l.row { sent.removeFirst(i + 1); waits = !sent.isEmpty; return }   // a program asked
        }
        // The prompt was not there yet when the first key came, or has moved.
        if !last.isEmpty, l.text.starts(with: last) { return take(l, last, nil, through: 0) }
        if let n = TermPrompt.usual(Self.string(l.text)) { return take(l, Array(l.text.prefix(n)), nil, through: 0) }
        miss()
    }
    private func miss() { tries -= 1; if tries <= 0 { sent = []; waits = false } }
    private func take(_ l: Line, _ prompt: [UInt32], _ right: [UInt32]?, through i: Int) {
        sent.removeFirst(min(i + 1, sent.count)); waits = !sent.isEmpty
        var rest = Array(l.text[prompt.count...])
        if let right {
            lastRight = !right.allSatisfy { $0 == 32 }
            // The same place as before: the prompt on the right is still there.
            if lastRight, rest.starts(with: right) { rest = [] } else if lastRight, let lead = right.firstIndex(where: { $0 != 32 }), rest.count >= right.count, rest[lead..<right.count].elementsEqual(right[lead...]) { rest.removeSubrange(lead...) } else if lastRight { rest = Self.cut(rest) }
        } else if lastRight { rest = Self.cut(rest) }
        last = prompt; taken = l.row
        guard !l.hidden, let c = TermPrompt.command(Self.string(rest)) else { return }
        onRan(c)
    }
    /// A prompt on the right that has changed meanwhile (a clock): what follows a wide gap at the end of the line.
    private static func cut(_ s: [UInt32]) -> [UInt32] {
        var i = s.count
        while i >= 8 { if s[(i - 8)..<i].allSatisfy({ $0 == 32 }) { return Array(s[..<(i - 8)]) }; i -= 1 }
        return s
    }

    /// What stands at the prompt and was not run yet. nil: nothing, or it is not plain that a shell is asking.
    func waiting(_ core: TermCore) -> String? {
        guard !core.isAlternate else { return nil }
        let l = Self.whole(core)
        guard !l.long, !l.hidden else { return nil }
        let n: Int
        if let t = typing, t.fine, l.text.starts(with: t.prompt) { n = t.prompt.count } else if let u = TermPrompt.usual(Self.string(l.text)) { n = u } else { return nil }
        return TermPrompt.command(Self.string(Self.cut(Array(l.text[n...]))))
    }

    private struct Line { var row: Int, text: [UInt32], cursor: Int, hidden = false, long = false }
    private static let mostRows = 60
    /// The line the cursor is on, over all its rows.
    private static func whole(_ core: TermCore) -> Line {
        let cols = core.cols, row = UnsafeMutablePointer<TermCell>.allocate(capacity: cols)
        defer { row.deallocate() }
        let at = core.screenTop + core.y
        var wraps = false, first = at
        while first > core.firstRow, at - first < mostRows, core.read(row: first - 1, into: row, wraps: &wraps), wraps { first -= 1 }
        var l = Line(row: first, text: [], cursor: 0)
        var r = first
        while r - first <= mostRows {
            guard core.read(row: r, into: row, wraps: &wraps) else { break }
            for i in 0..<cols {
                if r == at, i == core.x, !core.pending { l.cursor = l.text.count }
                if row[i].flags & (TermFlag.tail | TermFlag.spacer) != 0 { continue }
                if row[i].flags & TermFlag.hidden != 0, row[i].ch != 32 { l.hidden = true }
                l.text.append(row[i].ch)
                if row[i].marks != 0 { l.text += core.marks.list(row[i].marks) }
            }
            if r == at, core.pending { l.cursor = l.text.count }
            r += 1
            if !wraps || r >= core.screenTop + core.rows { break }
        }
        l.long = r - first > mostRows || at - first >= mostRows
        return l
    }
    private static func string(_ s: [UInt32]) -> String { var u = String.UnicodeScalarView(); for c in s { if let x = Unicode.Scalar(c) { u.append(x) } }; return String(u) }
}

/// What a prompt looks like, and what after it is a command.
enum TermPrompt {
    private static let signs: Set<Character> = ["❯", "➜", "λ", "»", "▶", "⟩", "›"]

    /// Whether a shell is asking here, and not a program (`Password:`, `mysql>`, `Continue? [y/N]`).
    static func isPrompt(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let end = t.last, t.count <= 300 else { return false }
        if signs.contains(end) || t.first == "➜" { return true }
        if let u = end.unicodeScalars.first, (0xE000...0xF8FF).contains(u.value) { return true }   // the arrow of Powerline
        let before = t.dropLast(), place = t.contains { "@~/\\".contains($0) }, one = !t.contains(" ")
        switch end {
        case "$": return one || place || t.hasPrefix("[")
        case "#":
            if let b = before.last, "=-('\"*!$^#".contains(b) { return false }   // psql, and headings
            return one || place || t.hasPrefix("[")
        case "%":
            if let word = before.split(separator: " ").last, before.last != " ", word.allSatisfy({ $0.isNumber || $0 == "." }) { return false }   // 50%
            return one || place
        case ">":
            if let b = before.last, "=-('\"*!$^>#".contains(b) { return false }
            return place
        default: return false
        }
    }

    /// How long the prompt at the start of this line is, when it is one of the usual kinds: `me@host:/path# `, `❯ `.
    static func usual(_ line: String) -> Int? {
        let m = line.prefixMatch(of: #/(?:\([\w.\- ]+\) )?(?:[\w.\-]+@[\w.\-]+:[^\s$#]*[$#] |\[[\w.\-]+@[\w.\-]+ [^\]\s]+\][$#] |❯ )/#)
        return m.map { String($0.output).unicodeScalars.count }
    }

    /// The command on the line, or nil when there is none, when it should not be kept, or when it goes on in another line.
    static func command(_ rest: String) -> String? {
        // Asked not to, as bash and zsh have it.
        guard rest.first != " " else { return nil }
        var s = rest.trimmingCharacters(in: .whitespaces)
        // bash searches back in the line itself; the match is what runs.
        if let m = s.prefixMatch(of: #/\((?:failed )?(?:reverse-)?i-search\)`[^']*': /#) { s = String(s[m.range.upperBound...]).trimmingCharacters(in: .whitespaces) }
        guard !s.isEmpty, s.utf8.count <= 4000, TermCommand.isLine(s), s.first != "!", !s.contains("\u{FFFD}") else { return nil }
        guard !s.allSatisfy({ "*•●·".contains($0) }) else { return nil }   // sudo showing a star for each letter
        return isWhole(s) && !TermSecret.isIn(s) ? s : nil
    }
    /// Not the first line of several.
    static func isWhole(_ s: String) -> Bool {
        if s.hasSuffix("|") || s.hasSuffix("&&") { return false }
        if s.contains(#/<<-?\s*['"\\]?\w/#), !s.contains("<<<") { return false }
        var quote: Character?, skip = false
        for c in s {
            if skip { skip = false; continue }
            if c == "\\", quote != "'" { skip = true; continue }
            if let q = quote { if c == q { quote = nil } } else if c == "'" || c == "\"" || c == "`" { quote = c } else if c == "#" { continue }
        }
        return quote == nil && !skip
    }
}

/// Commands with a password, a key or a token written in them are not kept at all. Not kept with the value covered: such a
/// command could not be run again, and a value cut at the wrong place would leave a part of the secret in the file. When in
/// doubt it is left out.
enum TermSecret {
    /// `rules`: made once by whoever has many to look at. They are not kept: a command is run now and then, and they take memory.
    static func isIn(_ s: String, _ rules: [Regex<Substring>] = rules()) -> Bool { rules.contains { s.contains($0) } || looksRandom(s) || isPassword(s) }

    /// Raised when the rules change, so what was kept before is looked at again.
    static let version = 1
    static func rules() -> [Regex<Substring>] { [
        // --password x, --token=x, -passin x. An option after it means it will be asked for.
        #/(?:^|\s)--?[\w\-]*(?:passw|passphrase|passwd|passin|passout|pwd|secret|token|credential|api[_\-]?key|access[_\-]?key|private[_\-]?key|encryption[_\-]?key|auth(?!or))[\w\-]*(?:=|\s+)["']?(?!-)[^\s"']/#.ignoresCase(),
        // NAME_KEY=x, "password": "x", ?token=x
        #/(?:pass|passwd|password|passphrase|pwd|secret|secrets|token|tokens|credential|credentials|auth(?!or))\w*["']?\s*[=:]\s*["']?[^\s"']/#.ignoresCase(),
        #/(?:^|[^a-z0-9]|api|access|secret|private|encryption|signing|master)(?:key|keys|pw|pat|pin|otp|mnemonic|seed)["']?\s*[=:]\s*["']?[^\s"']/#.ignoresCase(),
        #/[\w\-]*(?:key|token|secret|pass)[\w\-]*\s*[=:]\s*["']?(?:0x)?[a-z0-9_\-+\/]{16,}/#.ignoresCase(),
        // set password x, requirepass x, IDENTIFIED BY x
        #/\b(?:set|add|put|write|export|config|login|identified\s+by)\b.*(?:passw|passphrase|secret|token|credential|_?auth|_key)\w*\s+["']?(?!-)[^\s"']/#.ignoresCase(),
        #/\b(?:requirepass|masterauth|identified\s+by|chpasswd|sshpass|from-literal)\b/#.ignoresCase(),
        #/\bsecrets?\s+(?:set|create|put|add)\b/#.ignoresCase(),
        #/\bvault\s+(?:kv\s+put|write|login)\b/#.ignoresCase(),
        // something handed to a program that reads a password
        #/\|\s*.*(?:password-stdin|--stdin|sudo\s+(?:-\w+\s+)*-\w*S|passwd|with-token)/#,
        #/\b(?:mysql|mysqldump|mysqladmin|mysqlimport|mariadb|mariadb-dump|7z|zip|unzip|rar|unrar)\b.*\s-[pP][^\s\-]/#,
        #/\b(?:zip|unzip)\b.*\s-P\s*\S/#,
        #/\bredis-cli\b.*\s-a\s*\S/#,
        #/\b(?:htpasswd)\b.*\s-\w*b/#,
        #/\b(?:mongo|mongosh|mongodump|mongorestore|sqlcmd|docker\s+login|podman\s+login|helm\s+registry\s+login)\b.*\s-[pP]\s*[^\s\-]/#,
        #/\bpass:\S/#,
        // headers
        #/authorization|\bbearer\s+\S|\bcookie\s*:/#.ignoresCase(),
        #/\bx-[\w\-]*(?:key|token|auth|secret)[\w\-]*\s*:/#.ignoresCase(),
        // user:password@host, curl -u user:password
        #/:\/\/[^\s\/@:]*:[^\s]+@/#,
        #/(?:^|[\s"'=])[\w.+\-]+:[^\s@\/:]+@[\w.\-]+/#,
        #/\s(?:-u|--user|-U|--proxy-user)(?:=|\s*)["']?[^\s:"']+:[^\s"']/#,
        // what the well known ones look like
        #/\b(?:gh[opsur]_|github_pat_|glpat-|xox[abeprs]-|xapp-|hf_|npm_|dop_v1_|shpat_|sk_live_|sk_test_|rk_live_|whsec_|pypi-|AIza)\w{6}/#,
        #/\bsk-[\w\-]{12}/#, #/\b(?:AKIA|ASIA)[0-9A-Z]{12}/#, #/\beyJ[\w\-]{8,}\.[\w\-]+/#, #/-----BEGIN/#, #/\b\d{8,10}:AA[\w\-]{20}/#,
    ] }

    /// 64 hex digits are a private key as soon as they are the sum of a file; the sums that say so stay. So do addresses and
    /// the numbers of commits, which are shorter.
    private static func looksRandom(_ s: String) -> Bool {
        for m in s.matches(of: #/[A-Za-z0-9_+=\-]{40,}/#) {
            let w = m.output, before = s[..<m.range.lowerBound]
            if before.hasSuffix("sha256:") || before.hasSuffix("sha512:") { continue }
            let hex = w.allSatisfy(\.isHexDigit)
            if hex || w.hasPrefix("0x") && w.dropFirst(2).allSatisfy(\.isHexDigit) { if w.count >= 60 { return true }; continue }
            if w.contains(where: \.isUppercase), w.contains(where: \.isLowercase), w.contains(where: \.isNumber) { return true }
        }
        return false
    }
    /// One word of mixed characters: most likely a password that was typed too late, when the shell was asking again.
    private static func isPassword(_ s: String) -> Bool {
        guard s.count >= 6, !s.contains(where: { " /.=|<>;".contains($0) }) else { return false }
        let kinds = [s.contains(where: \.isUppercase), s.contains(where: \.isLowercase), s.contains(where: \.isNumber), s.contains { "!@#$%^&*?+~".contains($0) }].count { $0 }
        return kinds >= 3
    }
}
