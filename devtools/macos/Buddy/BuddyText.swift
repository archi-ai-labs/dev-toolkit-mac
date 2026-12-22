import Foundation

/// The Markdown that models write, cut into pieces the chat can lay out. Half-finished text is fine: answers arrive bit by bit.
enum BuddyText {
    enum Piece: Equatable {
        case text(String), heading(String)
        case item(mark: String, depth: Int, String)
        case code(String)
        /// A Markdown table: its header and rows, cells trimmed. `numbers`: the columns whose cells are all numbers, set right.
        case table(head: [String], rows: [[String]], numbers: [Int])
        /// A line that starts with "> ": an aside, drawn as a note.
        case note(String)
    }

    static func pieces(_ s: String) -> [Piece] {
        var out: [Piece] = [], para: [String] = [], code: [String]?, table: [String] = [], note: [String] = []
        func flush() {
            if !para.isEmpty { out.append(.text(para.joined(separator: "\n"))); para = [] }
            if !note.isEmpty { out.append(.note(note.joined(separator: "\n"))); note = [] }
            if !table.isEmpty { out.append(Self.table(table)); table = [] }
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
            else if t.hasPrefix(">") {
                if !para.isEmpty { flush() }
                note.append(String(t.dropFirst()).trimmingCharacters(in: .whitespaces))
            }
            else { if !note.isEmpty { flush() }; para.append(t) }
        }
        if let code, !code.isEmpty { out.append(.code(code.joined(separator: "\n"))) }
        flush()
        return out
    }

    /// "| a | b |" lines as a table. The "|---|" line is dropped; a lone line (still streaming) has no rows yet.
    static func table(_ lines: [String]) -> Piece {
        func cells(_ l: String) -> [String] {
            var t = Substring(l)
            if t.hasPrefix("|") { t = t.dropFirst() }
            if t.hasSuffix("|") { t = t.dropLast() }
            return t.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let all = lines.map(cells).filter { row in !row.allSatisfy { $0.wholeMatch(of: #/:?-{2,}:?/#) != nil || $0.isEmpty } }
        guard let head = all.first else { return .table(head: [], rows: [], numbers: []) }
        let width = head.count
        let rows = all.dropFirst().map { r in Array((r + Array(repeating: "", count: max(0, width - r.count))).prefix(width)) }
        let numbers = rows.isEmpty ? [] : (0..<width).filter { c in rows.allSatisfy { isNumber($0[c]) } }
        return .table(head: head, rows: rows, numbers: numbers)
    }

    /// "4,1 GB", "81%", "-3", "12 ngày", "1.024": a number, with at most a short unit after it.
    static func isNumber(_ s: String) -> Bool {
        s.wholeMatch(of: #/[-+−~≈]?\d[\d.,  ]*(%|[\p{L}/]{1,6})?( [\p{L}/]{1,6})?/#) != nil
    }

    /// Bold, italics, `code` and links inside one piece. Only web links can be clicked.
    static func inline(_ s: String) -> AttributedString {
        guard var a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)) else { return AttributedString(s) }
        for r in a.runs where r.link != nil && !["https", "http"].contains(r.link?.scheme ?? "") { a[r.range].link = nil }
        return a
    }
}
