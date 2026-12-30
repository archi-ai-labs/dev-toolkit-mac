import Foundation

// One plain ⌘C, then a small card beside the pointer: what was copied, and under it its translation or what it decodes to.
// The rules, all pure and tested (Tests/Copy/main.swift). ClipController watches and acts, SelectionBadge draws.
// Nothing here needs a permission, touches a key press, or stores or sends what was copied. What an address or a link is: NetInfo.swift.

/// What the card has to say about a copy. `plain`: only what was copied.
enum CopyKind: String, CaseIterable {
    case translate, mask, send, decode, reverse, plain, net   // reverse: the reader's own language, into another; net: an address or a link

    var title: String {
        switch self {
        case .translate: L("Translate", "Dịch")
        case .mask: L("Mask", "Che")
        case .send: L("Send", "Gửi")
        case .decode: L("Decode", "Giải mã")
        case .reverse: L("Translate to other languages", "Dịch sang tiếng khác")
        case .plain: L("What was copied", "Thứ vừa chép")
        case .net: L("Look up", "Tra cứu")
        }
    }
    /// What VoiceOver reads and the tooltip says.
    var about: String {
        switch self {
        case .translate: L("Translate what you copied", "Dịch đoạn vừa chép")
        case .mask: L("Mask the secret you copied, so ⌘V pastes it hidden", "Che bí mật vừa chép, ⌘V sẽ dán bản đã che")
        case .send: L("Send the copied files to another Mac", "Gửi tệp vừa chép sang máy khác")
        case .decode: L("Decode what you copied", "Giải mã đoạn vừa chép")
        case .reverse: L("Translate to other languages", "Dịch sang tiếng khác")
        case .plain: L("What was copied", "Thứ vừa chép")
        case .net: L("Look up the address or the domain", "Tra cứu địa chỉ hoặc tên miền")
        }
    }
    var symbol: String {
        switch self {
        case .translate: "translate"
        case .mask: "eye.slash"
        case .send: "paperplane"
        case .decode: "curlybraces"
        case .reverse: "translate"
        case .plain: "doc.on.clipboard"
        case .net: "magnifyingglass"
        }
    }
}

/// The one place that asks what a secret is: the detector of ⌘⇧V (Typing/SecretScan.swift).
enum CopySecret {
    /// The text with its secrets hidden; nil when it holds none.
    static func masked(_ text: String) -> String? {
        let found = SecretScan.find(text)
        return found.isEmpty ? nil : SecretScan.masked(text, found)
    }

    /// Always as many, so that they do not say how much they stand for.
    static let dots = "••••••"

    /// One thing in a copy that looks like a secret, as a card may show it.
    struct Suspect: Equatable {
        /// What it looks like; "could be" when only its form says so.
        var title: String
        /// Its ends, enough to see a wrong or a cut copy and too little to use, and how long it is.
        var ends: String, size: String
        var range: NSRange
        /// A key that begins and does not end.
        var cut = false
        var form: String { ends + " · " + size + (cut ? L(", its end is missing", ", thiếu đoạn cuối") : "") }
        /// A key of several lines: its last line break belongs to it.
        var block = false
    }

    /// Everything suspected, in order. `known`: it was a secret before somebody corrected it, whatever it looks like now.
    static func suspects(_ text: String, known: Bool = false) -> [Suspect] {
        let ns = text as NSString
        let found = SecretScan.find(text).map { f -> Suspect in
            let value = ns.substring(with: f.range)
            switch f.kind {
            case .phrase:
                let words = value.split(whereSeparator: \.isWhitespace).count, alone = SecretScan.isPhrase(text)
                return Suspect(title: alone ? L("Could be a recovery phrase", "Có thể là cụm từ khôi phục") : f.kind.label, ends: dots, size: L("\(words) words", "\(words) từ"), range: f.range)
            case .privateKey where value.contains(where: \.isNewline) || value.hasPrefix("-----BEGIN"):
                let cut = value.hasPrefix("-----BEGIN") && !value.contains("-----END")
                return Suspect(title: f.kind.label, ends: dots, size: length(value), range: f.range, cut: cut, block: true)
            default:
                let link = f.kind == .password && ns.substring(to: f.range.location).range(of: #"://[^\s:/@"'<>]*:$"#, options: .regularExpression) != nil
                return Suspect(title: link ? L("Password in a link", "Mật khẩu trong link") : f.kind.label, ends: ends(value), size: length(value), range: f.range)
            }
        }
        if !found.isEmpty { return found }
        // What the detector leaves alone: with nothing around it to say so, it is a guess.
        let one = text.trimmingCharacters(in: .whitespacesAndNewlines), range = ns.range(of: one)
        if IPAddress.parse(one) != nil { return [] }   // fe80::1%en0 has all that a password has
        if isBarePassword(one) { return [Suspect(title: L("Could be a password", "Có thể là mật khẩu"), ends: ends(one), size: length(one), range: range)] }
        let digits = one.hasPrefix("0x") ? one.dropFirst(2) : one[...]
        if digits.count == 64, digits.allSatisfy(\.isHexDigit) { return [Suspect(title: L("Transaction id or private key", "Mã giao dịch hoặc khoá riêng"), ends: ends(one), size: length(one), range: range)] }
        return known && !one.isEmpty ? [Suspect(title: L("Secret", "Bí mật"), ends: ends(one), size: length(one), range: range)] : []
    }

    private static func length(_ s: String) -> String { L("\(s.count) characters", "\(s.count) ký tự") }
    /// The shorter it is, the less of it.
    static func ends(_ s: String) -> String {
        let n = s.count >= 20 ? 4 : s.count >= 12 ? 2 : 0
        return "\(s.prefix(n))\(dots)\(s.suffix(n))"
    }

    /// Whether the copy is this secret and nothing else, except for blanks around it.
    static func isAlone(_ s: Suspect, in text: String) -> Bool {
        let one = (text as NSString).range(of: text.trimmingCharacters(in: .whitespacesAndNewlines))
        return s.range.location <= one.location && NSMaxRange(s.range) >= NSMaxRange(one)
    }

    /// The blanks around a secret copied alone, in words: a password field takes them for a part of it.
    static func blanks(_ text: String, _ found: [Suspect]) -> String? {
        guard found.count == 1, !found[0].block, isAlone(found[0], in: text) else { return nil }
        func name(_ side: Substring) -> String? {
            side.isEmpty ? nil : side.contains(where: \.isNewline) ? L("a line break", "dấu xuống dòng") : L("a space", "dấu cách")
        }
        let start = name(text.prefix { $0.isWhitespace }), end = name(text.suffix(text.reversed().prefix { $0.isWhitespace }.count))
        switch (start, end) {
        case (nil, nil): return nil
        case (let a?, nil): return L("There is \(a) before it", "Thừa \(a) ở đầu")
        case (nil, let b?): return L("There is \(b) after it", "Thừa \(b) ở cuối")
        case (let a?, let b?): return L("There is \(a) before it and \(b) after it", "Thừa \(a) ở đầu và \(b) ở cuối")
        }
    }

    /// What a card may show of a copy, on one line: secrets as dots.
    static func shown(_ text: String, limit: Int = 200) -> String { shown(text, suspects(text), limit: limit) }
    static func shown(_ text: String, _ found: [Suspect], limit: Int = 200) -> String {
        let out = NSMutableString(string: text)
        for f in found.reversed() { out.replaceCharacters(in: f.range, with: dots) }
        let flat = (out as String).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return flat.count > limit ? flat.prefix(limit) + "…" : flat
    }

    /// One word with letters, digits and a sign that names, paths, links and addresses do not have.
    static func isBarePassword(_ s: String) -> Bool {
        guard (8...64).contains(s.count), !s.contains(where: \.isWhitespace), !s.contains("://"), !s.contains("/"), !s.hasPrefix("#"), !s.hasPrefix("{"), !s.hasPrefix("["),
              s.contains(where: \.isLetter), s.contains(where: \.isNumber), s.contains(where: { "!@#$%^&*?+~".contains($0) }) else { return false }
        let at = s.split(separator: "@", omittingEmptySubsequences: false)   // an e-mail address
        return !(at.count == 2 && at[1].contains(".") && !at[0].isEmpty)
    }
}

enum CopyRules {
    /// Longer texts get no button: nobody decodes or translates a whole log by surprise.
    static let maxBytes = 100_000

    /// Password managers whose copies never get a button, also when they forget to mark them.
    static let passwordApps: Set<String> = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword4",
        "com.bitwarden.desktop", "org.keepassxc.keepassxc", "net.antelle.keeweb", "com.dashlane.dashlanephonefinal", "com.dashlane.dashlane",
        "com.lastpass.lastpass", "com.lastpass.lastpassmacdesktop", "me.proton.pass.electron", "me.proton.pass.catalyst", "in.sinew.enpass-desktop",
        "in.sinew.enpass-desktop.app", "com.markmcguill.strongbox", "com.markmcguill.strongbox.mac", "com.nordsec.nordpass", "com.callpod.keepermac.lite",
    ]

    /// Copied on another device (Universal Clipboard): the pointer here has nothing to do with it.
    static let remoteType = "com.apple.is-remote-clipboard"

    /// Whether a copy may get a button at all, before its content is looked at.
    static func mayOffer(types: [String], app: String, ours: Bool) -> Bool {
        !ours && ClipFilter.shouldRecord(types: types) && !types.contains(remoteType) && !passwordApps.contains(app.lowercased())
    }

    /// Another Mac's screen in a window. That Mac's own Dev Buddy shows the card, and the clipboard is shared: here it would be a second one.
    static let viewers: Set<String> = ["com.apple.screensharing", "com.apple.remotedesktop"]
    /// Whether the other Mac shows the card. `session`: seconds since a key or a click reached this Mac, by hand or from another
    /// Mac; `hands`: since the last one on its own keyboard or mouse. Driven from elsewhere, with nothing pressed here just now:
    /// the copy was made on the Mac somebody sits at.
    static func shownElsewhere(app: String, session: Double, hands: Double) -> Bool {
        viewers.contains(app.lowercased()) || (session > 3 && hands > session + 60)
    }

    /// What to offer; nil for ordinary text. `decoded` is what the decoder calls it, `target` the language translated into.
    static func offer(text: String?, files: Int, canSend: Bool, decoded: Decoded?, target: String) -> CopyKind? {
        if files > 0 { return canSend ? .send : nil }   // the text beside a copied file is only its name
        guard let text, !text.isEmpty, text.utf8.count <= maxBytes else { return nil }
        if decoded?.kind == "JWT" { return .decode }    // also a token, but reading it is what people copy one for
        if CopySecret.masked(text) != nil { return .mask }
        if decoded != nil { return .decode }
        return foreign(text, target: target) ? .translate : own(text, target: target) ? .reverse : nil
    }

    /// Words in the language everything is translated into: the other way is worth a button, never a translation by itself.
    /// With English as that language nothing says which other one is wanted.
    static func own(_ text: String, target: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target != "en", s.contains(where: \.isLetter), !isCode(s), !CopySecret.isBarePassword(s), !s.contains("://") else { return false }
        if target == "vi", vietnameseWords(s) >= 0.2 { return true }
        return s.split(whereSeparator: \.isWhitespace).count >= 3 && TranslateOffer.dominant(s)?.hasPrefix(target) == true
    }

    // MARK: Foreign text

    /// The languages the translator can name (TranslateLang).
    private static let known = ["en", "vi", "ja", "ko", "zh", "fr", "de", "es", "th", "id", "ru"]

    /// Prose in another language. Stricter than the offer on a selection: people copy names, commands and code all day.
    static func foreign(_ text: String, target: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TranslateOffer.translatable(s, target: target), !isCode(s), let language = TranslateOffer.dominant(s),
              known.contains(where: language.hasPrefix) else { return false }
        if target == "vi", vietnameseWords(s) >= 0.2 { return false }   // Vietnamese with English words in it
        let words = s.split(whereSeparator: \.isWhitespace)
        if ["ja", "zh", "th"].contains(where: language.hasPrefix) { return true }   // no spaces between words
        guard words.count >= 3 else { return false }
        // A name or a title: a few words, each with a capital.
        if words.count <= 5, words.allSatisfy({ $0.first?.isUppercase ?? false }) { return false }
        // Vietnamese typed without its marks is taken for almost anything, so a Latin language other than English needs its own marks or length.
        if ["id", "es", "fr", "de"].contains(where: language.hasPrefix), words.count < 8, s.unicodeScalars.allSatisfy(\.isASCII) { return false }
        return true
    }

    /// The share of words holding a letter only Vietnamese uses.
    private static func vietnameseWords(_ s: String) -> Double {
        let words = s.split(whereSeparator: \.isWhitespace)
        let own = words.filter { w in
            w.precomposedStringWithCanonicalMapping.unicodeScalars.contains { (0x1EA0...0x1EF9).contains($0.value) || [0x0103, 0x0102, 0x0111, 0x0110, 0x01A1, 0x01A0, 0x01B0, 0x01AF].contains($0.value) }
        }
        return words.isEmpty ? 0 : Double(own.count) / Double(words.count)
    }

    static let commands: Set<Substring> = [
        "git", "npm", "npx", "pnpm", "yarn", "bun", "node", "cd", "ls", "cat", "cp", "mv", "rm", "mkdir", "sudo", "brew", "docker", "kubectl", "curl", "wget",
        "ssh", "scp", "python", "python3", "pip", "cargo", "go", "swift", "make", "echo", "export", "grep", "find", "sed", "awk", "chmod", "open", "defaults",
        "launchctl", "psql", "mysql", "redis-cli", "gh", "ffmpeg", "tar", "kill", "source", "claude",
    ]
    static let codeMarks = ["=>", "->", "==", "!=", "&&", "||", "();", "()", "</", "/>", "::", " = ", ": {", "${"]
    private static let codeStarts = ["import ", "const ", "let ", "var ", "def ", "func ", "function ", "class ", "return ", "if (", "for (", "SELECT ", "INSERT ",
                                     "UPDATE ", "#!", "//", "/*", "<", "@", "$ ", "public ", "private ", "    at "]

    /// Code, a command or output: at least half of the lines look like it.
    static func isCode(_ s: String) -> Bool {
        let lines = s.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        guard !lines.isEmpty else { return false }
        // `git push origin main` reads as English. A sentence that begins with the same word ends like a sentence, or is long.
        if lines.count == 1, let first = s.split(separator: " ").first, commands.contains(first), s.last.map({ !".!?".contains($0) }) ?? true { return true }
        let like = lines.filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return codeMarks.contains(where: t.contains) || codeStarts.contains(where: line.hasPrefix) || codeStarts.contains(where: t.hasPrefix)
                || t.last.map { "{};".contains($0) } ?? false
        }
        return like.count * 2 >= lines.count
    }
}

/// Some apps write the clipboard twice for one ⌘C, and people press it twice to be sure: the same content again at once is one copy.
struct CopyTwice {
    static let window: TimeInterval = 1.5
    private var last: (key: Int, at: TimeInterval)?

    /// `key` is a hash of what was copied, kept in memory only.
    mutating func isNew(_ key: Int, at now: TimeInterval) -> Bool {
        defer { last = (key, now) }
        guard let last, last.key == key else { return true }
        return now - last.at > Self.window
    }
}

/// How often one kind of card shows in one app. Closed by hand again and again it comes less often; one use brings it back.
/// Going away by itself says nothing: it was read.
struct CopyHabit: Equatable {
    /// Times in a row it was closed by hand.
    var ignored = 0
    /// Copies passed over since it last showed.
    var passed = 0

    /// It shows at one copy out of this many.
    var every: Int { ignored < 5 ? 1 : ignored < 10 ? 3 : 10 }

    /// Asked once for each copy that has something to offer.
    mutating func shows() -> Bool {
        guard passed + 1 >= every else { passed += 1; return false }
        passed = 0
        return true
    }
    mutating func ended(_ outcome: String) {
        if outcome == "used" { self = CopyHabit() } else if outcome == "closed" { ignored += 1 }
    }
}

/// What the person chose and what was learned, on this Mac: bundle ids and counts, never content.
struct CopyMemory {
    static let onKey = "copy.on", offKey = "copy.offApps", habitKey = "copy.habits"
    let defaults: UserDefaults

    var on: Bool {
        get { defaults.object(forKey: Self.onKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.onKey) }
    }
    var offApps: Set<String> { Set(defaults.stringArray(forKey: Self.offKey) ?? []) }
    func set(_ app: String, on: Bool) {
        var all = offApps
        if on { all.remove(app) } else { all.insert(app) }
        defaults.set(all.sorted(), forKey: Self.offKey)
        if on { forget(app) }   // switched on by hand: from the start
    }

    private var raw: [String: [Int]] { defaults.dictionary(forKey: Self.habitKey) as? [String: [Int]] ?? [:] }
    func habit(_ kind: CopyKind, _ app: String) -> CopyHabit {
        guard let v = raw[kind.rawValue + "|" + app], v.count == 2 else { return CopyHabit() }
        return CopyHabit(ignored: v[0], passed: v[1])
    }
    func keep(_ h: CopyHabit, _ kind: CopyKind, _ app: String) {
        var all = raw
        all[kind.rawValue + "|" + app] = [h.ignored, h.passed]
        defaults.set(all, forKey: Self.habitKey)
    }
    func forget(_ app: String) { defaults.set(raw.filter { !$0.key.hasSuffix("|" + app) }, forKey: Self.habitKey) }

    struct App: Equatable { var id: String; var off: Bool; var rarer: [CopyKind] }
    /// The apps where it showed or was switched off, for the settings: those that need a word first.
    var apps: [App] {
        let off = offApps, all = raw
        let ids = Set(all.keys.compactMap { $0.split(separator: "|", maxSplits: 1).last.map(String.init) }).union(off).filter { !$0.isEmpty }
        return ids.map { id in App(id: id, off: off.contains(id), rarer: CopyKind.allCases.filter { habit($0, id).every > 1 }) }
            .sorted { a, b in
                let x = a.off ? 0 : a.rarer.isEmpty ? 2 : 1, y = b.off ? 0 : b.rarer.isEmpty ? 2 : 1
                return x != y ? x < y : a.id < b.id
            }
    }
}

/// Where a small button goes: up and right of the pointer, off what was just copied, and never under the pointer, so that a
/// click meant for the app does not land on it.
enum BadgePlace {
    static let gap: CGFloat = 12
    /// A trial beside the installed app: its card goes under the pointer, where it does not cover the other one.
    nonisolated(unsafe) static var below = false
    static func origin(_ size: CGSize, pointer: CGPoint, in area: CGRect) -> CGPoint {
        var x = pointer.x + gap, y = below ? pointer.y - gap - size.height : pointer.y + gap
        if x + size.width > area.maxX - 4 { x = pointer.x - gap - size.width }
        if y + size.height > area.maxY - 4 { y = pointer.y - gap - size.height }
        x = min(max(x, area.minX + 4), area.maxX - size.width - 4)
        y = min(max(y, area.minY + 4), area.maxY - size.height - 4)
        return CGPoint(x: x, y: y)
    }
}
