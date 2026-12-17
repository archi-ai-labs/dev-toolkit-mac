import Foundation

/// The Markdown that models write, cut into pieces the chat can lay out. Half-finished text is fine: answers arrive bit by bit.
enum BuddyText {
    enum Piece: Equatable {
        case text(String), heading(String)
        case item(mark: String, depth: Int, String)
        case code(String)
    }

    static func pieces(_ s: String) -> [Piece] {
        var out: [Piece] = [], para: [String] = [], code: [String]?, table: [String] = []
        func flush() {
            if !para.isEmpty { out.append(.text(para.joined(separator: "\n"))); para = [] }
            if !table.isEmpty { out.append(.code(table.joined(separator: "\n"))); table = [] }
        }
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(line); continue }
            if t.hasPrefix("|") { if table.isEmpty { flush() }; table.append(t); continue }
            if t.isEmpty { flush(); continue }
            if !table.isEmpty { flush() }
            let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            if let m = t.prefixMatch(of: #/#{1,6} +/#) { flush(); out.append(.heading(String(t[m.range.upperBound...]))) }
            else if let m = t.prefixMatch(of: #/[-*•] +/#) { flush(); out.append(.item(mark: "•", depth: min(indent / 2, 3), String(t[m.range.upperBound...]))) }
            else if let m = t.prefixMatch(of: #/(\d{1,3})[.)] +/#) { flush(); out.append(.item(mark: m.1 + ".", depth: min(indent / 2, 3), String(t[m.range.upperBound...]))) }
            else if t.wholeMatch(of: #/(-{3,}|\*{3,}|_{3,})/#) != nil { flush() }
            else { para.append(t.hasPrefix("> ") ? String(t.dropFirst(2)) : t) }
        }
        if let code, !code.isEmpty { out.append(.code(code.joined(separator: "\n"))) }
        flush()
        return out
    }

    /// Bold, italics, `code` and links inside one piece. Only web links can be clicked.
    static func inline(_ s: String) -> AttributedString {
        guard var a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)) else { return AttributedString(s) }
        for r in a.runs where r.link != nil && !["https", "http"].contains(r.link?.scheme ?? "") { a[r.range].link = nil }
        return a
    }
}
