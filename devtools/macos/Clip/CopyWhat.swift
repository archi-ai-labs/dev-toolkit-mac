import Foundation

/// What was copied, in a few words above it: "Copied · Link", "Copied · JSON · 14 lines". Pure and tested (Tests/Copy/main.swift).
/// The kind is said only when it is certain; anything else is "Text".
struct CopyWhat: Equatable {
    var name: String
    var symbol: String
    var size: String?

    var line: String { said(L("Copied", "Đã chép")) }
    /// Its result has taken the clipboard since.
    var original: String { said(L("Original", "Bản gốc")) }
    private func said(_ first: String) -> String { ([first, name] + (size.map { [$0] } ?? [])).joined(separator: " · ") }

    // MARK: The kind

    static func files(_ files: [URL]) -> CopyWhat {
        let n = files.count, folders = files.allSatisfy(\.hasDirectoryPath)
        return folders ? CopyWhat(name: L(n == 1 ? "1 folder" : "\(n) folders", "\(n) thư mục"), symbol: "folder")
            : CopyWhat(name: L(n == 1 ? "1 file" : "\(n) files", "\(n) file"), symbol: n == 1 ? "doc" : "doc.on.doc")
    }
    static var picture: CopyWhat { CopyWhat(name: L("Picture", "Ảnh"), symbol: "photo") }

    /// `decoded`: what the decoder calls it. `target`: the language translated into. `language`: a language's name by its code.
    static func text(_ text: String, decoded: String?, found: [CopySecret.Suspect], target: String, language: (String) -> String?) -> CopyWhat {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = found.first {
            if decoded == "JWT" { return CopyWhat(name: "JWT", symbol: "lock", size: first.size) }
            if found.count == 1, CopySecret.isAlone(first, in: text) { return CopyWhat(name: first.title, symbol: "lock", size: first.size) }
            return CopyWhat(name: found.count == 1 ? L("Text with a secret", "Chữ có 1 bí mật") : L("Text with \(found.count) secrets", "Chữ có \(found.count) bí mật"), symbol: "lock", size: size(s))
        }
        if isLink(s) { return CopyWhat(name: "Link", symbol: "link") }
        if let a = IPAddress.parse(s) { return CopyWhat(name: a.prefix.map { $0 < a.bits } ?? false ? L("IP range", "Dải IP") : L("IP address", "Địa chỉ IP"), symbol: "network", size: a.v6 ? "IPv6" : "IPv4") }
        func whole(_ pattern: String) -> Bool { s.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil }
        if whole(#"[^\s@]+@[^\s@]+\.[A-Za-z]{2,}"#) { return CopyWhat(name: "Email", symbol: "envelope") }
        if whole(#"[+-]?(?:\d+(?:[.,]\d+)?|\d{1,3}(?:[.,]\d{3})+(?:[.,]\d+)?)%?"#) { return CopyWhat(name: L("Number", "Số"), symbol: "number") }
        if whole(#"~?/[^\s/:]+(?:/[^\s/:]+)+/?"#) { return CopyWhat(name: L("Path", "Đường dẫn"), symbol: "folder") }
        if let decoded {
            let name = String(decoded.components(separatedBy: " · ")[0].components(separatedBy: " (")[0])
            switch name {
            case "JSON": return CopyWhat(name: "JSON", symbol: "curlybraces", size: size(s))
            case "Object → JSON": return CopyWhat(name: "Object", symbol: "curlybraces", size: size(s))
            default: return CopyWhat(name: name, symbol: "number", size: s.count > 60 ? size(s) : nil)
            }
        }
        if isCommand(s) { return CopyWhat(name: L("Command", "Lệnh"), symbol: "terminal", size: size(s)) }
        if isCode(s) { return CopyWhat(name: L("Code", "Mã"), symbol: "chevron.left.forwardslash.chevron.right", size: size(s)) }
        let spoken = CopyRules.foreign(s, target: target) ? TranslateOffer.dominant(s) : CopyRules.own(s, target: target) ? target
            : target == "en" && CopyRules.foreign(s, target: "vi") ? "en" : nil
        return CopyWhat(name: spoken.flatMap(language) ?? L("Text", "Chữ"), symbol: "text.alignleft", size: size(s))
    }

    /// Lines when there are several, else characters.
    static func size(_ s: String) -> String {
        let lines = s.reduce(1) { $1.isNewline ? $0 + 1 : $0 }
        return lines > 1 ? L("\(grouped(lines)) lines", "\(grouped(lines)) dòng") : L("\(grouped(s.count)) characters", "\(grouped(s.count)) ký tự")
    }
    private static func grouped(_ n: Int) -> String {
        var out = ""
        for (i, c) in String(n).reversed().enumerated() { if i > 0, i % 3 == 0 { out.append(L(",", ".")) }; out.append(c) }
        return String(out.reversed())
    }

    static func isLink(_ s: String) -> Bool { s.range(of: #"^https?://[^\s/?#]+[^\s]*$"#, options: [.regularExpression, .caseInsensitive]) != nil }

    /// One line that begins with a program. Some programs are also English words: then something else has to look like a command.
    private static func isCommand(_ s: String) -> Bool {
        guard !s.contains(where: \.isNewline), CopyRules.isCode(s), let first = s.split(separator: " ").first, CopyRules.commands.contains(first) else { return false }
        let words: Set<Substring> = ["go", "make", "open", "find", "cat", "kill", "source", "echo", "node", "swift", "tar", "export", "python", "claude", "defaults", "bun", "cargo", "yarn"]
        return !words.contains(first) || s.contains(" -") || s.dropFirst(first.count).contains { "/.=|$\"'".contains($0) }
    }
    /// Half of the lines have a sign that prose does not have. A single one needs two.
    private static func isCode(_ s: String) -> Bool {
        let lines = s.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }
        let like = lines.filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            let signs = CopyRules.codeMarks.filter(t.contains).count + (t.last.map { "{};".contains($0) } ?? false ? 1 : 0)
            return signs >= (lines.count == 1 ? 2 : 1)
        }
        return !lines.isEmpty && like.count * 2 >= lines.count
    }

    // MARK: The thing itself

    /// A wrong or a cut selection shows at its ends: both stay, what is between them goes.
    static let gap = " ⋯ "
    static func short(_ flat: String, start: Int = 100, end: Int = 56) -> String {
        func wide(_ c: Character) -> Int { c.unicodeScalars.first.map { $0.value >= 0x1100 && !(0x1E00...0x2BFF).contains($0.value) } ?? false ? 2 : 1 }   // about two letters each
        // Taken from one side until it is full, and back to a blank if one is near.
        func take<S: Sequence>(_ s: S, _ room: Int) -> [Character] where S.Element == Character {
            var out: [Character] = [], left = room
            for c in s { left -= wide(c); if left < 0 { break }; out.append(c) }
            if let blank = out.lastIndex(of: " "), out.count - blank < 14 { out.removeSubrange(blank...) }
            return out
        }
        var room = start + end + gap.count
        guard flat.contains(where: { room -= wide($0); return room < 0 }) else { return flat }
        return String(take(flat, start)) + gap + String(take(flat.reversed(), end).reversed())
    }

    /// A link, and what of it stands out: the site and the last part of its path.
    static func link(_ s: String) -> (text: String, strong: [NSRange]) {
        guard isLink(s), let mark = s.range(of: "://") else { return (s, []) }
        let rest = s[mark.upperBound...], siteEnd = rest.firstIndex { "/?#".contains($0) } ?? rest.endIndex
        let site = rest[..<siteEnd], name = site.lastIndex(of: "@").map { site[site.index(after: $0)...] } ?? site
        let after = rest[siteEnd...], pathEnd = after.firstIndex { "?#".contains($0) } ?? after.endIndex
        let path = after[..<pathEnd], bare = path.hasSuffix("/") ? path.dropLast() : path
        let last = bare.lastIndex(of: "/").map { bare[bare.index(after: $0)...] } ?? bare
        var folders = String(path[..<last.startIndex]), tail = String(path[last.endIndex...]) + String(after[pathEnd...]), end = String(last)
        if s.count > 110 {
            if folders.count > 24 { folders = "/⋯/" }
            if end.count > 60 { end = end.prefix(32) + "⋯" + end.suffix(20) }
            if tail.count > 36 { tail = tail.prefix(16) + "⋯" + tail.suffix(14) }
        }
        var text = "", strong: [NSRange] = []
        for (piece, on) in [(String(s[..<mark.upperBound]) + site[..<name.startIndex], false), (String(name), true), (folders, false), (end, true), (tail, false)] where !piece.isEmpty {
            if on { strong.append(NSRange(location: (text as NSString).length, length: (piece as NSString).length)) }
            text += piece
        }
        return (text, strong)
    }
}
