import Foundation

// A web page as a tree, read by our own few rules and nothing else: no script runs, nothing is fetched, no C parser touches bytes
// from strangers. It keeps what an article needs and forgives what real pages do. Pure; tested in Tests/Reader.

final class PageNode {
    let tag: String
    /// Empty for elements; the words of a piece of text, entities decoded.
    var text = ""
    var attrs: [String: String]
    var kids: [PageNode] = []
    unowned(unsafe) var up: PageNode?
    init(_ tag: String, _ attrs: [String: String] = [:]) { self.tag = tag; self.attrs = attrs }

    /// Every word inside, spaces as they are.
    var words: String { var s = ""; gather(&s); return s }
    private func gather(_ s: inout String) { if tag.isEmpty { s += text } else if tag == "br" { s += "\n" } else { for k in kids { k.gather(&s) } } }
    func each(_ f: (PageNode) -> Bool) { if f(self) { for k in kids { k.each(f) } } }
    func first(_ ok: (PageNode) -> Bool) -> PageNode? {
        if ok(self) { return self }
        for k in kids { if let n = k.first(ok) { return n } }
        return nil
    }
    /// Its class and id, for the rules that go by names.
    lazy var label: String = ((attrs["class"] ?? "") + " " + (attrs["id"] ?? "")).lowercased()
}

struct PageTree {
    static let mostNodes = 120_000, mostDepth = 160
    var root: PageNode
    /// Too large to be read to its end.
    var cut = false
    /// The scripts that hold data, not code.
    var data: [String] = []

    private static let void: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]
    private static let raw: Set<String> = ["script", "style", "textarea", "title", "noscript", "template", "iframe", "xmp", "noembed", "svg"]
    /// What starts here ends an open paragraph.
    private static let block: Set<String> = ["address", "article", "aside", "blockquote", "div", "dl", "fieldset", "figure", "figcaption", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "main", "nav", "ol", "p", "pre", "section", "table", "ul"]
    /// An open one of the first ends when one of the same group starts, unless one of the second is between.
    private static let siblings: [String: (Set<String>, Set<String>)] = [
        "li": (["li"], ["ul", "ol"]), "dt": (["dt", "dd"], ["dl"]), "dd": (["dt", "dd"], ["dl"]), "option": (["option"], ["select"]),
        "tr": (["tr", "td", "th"], ["table"]), "td": (["td", "th"], ["tr", "table"]), "th": (["td", "th"], ["tr", "table"]),
        "tbody": (["tr", "td", "th", "thead", "tbody"], ["table"]), "tfoot": (["tr", "td", "th", "thead", "tbody"], ["table"]),
    ]

    /// Bytes of a page in the character set its header or its first lines name.
    static func string(_ d: Data, charset: String?) -> String {
        if let s = String(data: d, encoding: .utf8) { return s }
        let head = String(decoding: d.prefix(2048), as: UTF8.self)
        let name = charset ?? head.firstMatch(of: #/charset=["']?([A-Za-z0-9_\-]+)/#).map { String($0.1) }
        if let name {
            let c = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if c != kCFStringEncodingInvalidId, let s = String(data: d, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(c))) { return s }
        }
        return String(decoding: d, as: UTF8.self)
    }

    init(_ page: String) {
        root = PageNode("html")
        var at = root, depth = 0, count = 0, kept: [String] = [], full = false
        let b = Array(page.utf8), n = b.count
        func str(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }
        func add(_ k: PageNode) { k.up = at; at.kids.append(k); count += 1 }
        func words(_ r: Range<Int>) {
            guard !r.isEmpty else { return }
            let t = PageNode(""); t.text = Self.decode(b[r]); add(t)
        }
        func space(_ c: UInt8) -> Bool { c == 32 || (c >= 9 && c <= 13) }
        func letter(_ c: UInt8) -> Bool { (c | 32) >= 97 && (c | 32) <= 122 }
        func close(_ names: Set<String>, upTo stop: Set<String>) {
            var k = at, d = depth
            while k !== root { if names.contains(k.tag) { at = k.up ?? root; depth = d - 1; close(names, upTo: stop); return }; if stop.contains(k.tag) { return }; k = k.up ?? root; d -= 1 }
        }
        /// Where `</name` begins, from `i`.
        func ending(_ name: [UInt8], _ i: Int) -> Int {
            var j = i
            while j + name.count + 2 <= n {
                guard let k = b[j...].firstIndex(of: 60) else { return n }
                if k + name.count + 2 <= n, b[k + 1] == 47, (0..<name.count).allSatisfy({ b[k + 2 + $0] | 32 == name[$0] }) { return k }
                j = k + 1
            }
            return n
        }
        var i = 0, from = 0
        while i < n {
            if b[i] != 60 { i += 1; continue }
            guard i + 1 < n else { break }
            let c = b[i + 1]
            guard letter(c) || c == 47 || c == 33 || c == 63 else { i += 1; continue }
            words(from..<i)
            if count > Self.mostNodes { full = true; from = n; break }
            if c == 33 || c == 63 {   // a comment, a doctype
                if i + 3 < n, b[i + 2] == 45, b[i + 3] == 45 {
                    var j = i + 4
                    while j + 2 < n, !(b[j] == 45 && b[j + 1] == 45 && b[j + 2] == 62) { j += 1 }
                    i = min(n, j + 3)
                } else { i = (b[i...].firstIndex(of: 62) ?? n - 1) + 1 }
                from = i; continue
            }
            let closing = c == 47
            var j = i + (closing ? 2 : 1)
            let s = j
            while j < n, !space(b[j]), b[j] != 62, b[j] != 47 { j += 1 }
            let name = str(s..<j).lowercased()
            var attrs: [String: String] = [:]
            while j < n, b[j] != 62 {
                if space(b[j]) || b[j] == 47 { j += 1; continue }
                let a = j
                while j < n, !space(b[j]), b[j] != 61, b[j] != 62, b[j] != 47 || j == a { j += 1 }
                let key = a..<j
                while j < n, space(b[j]) { j += 1 }
                var value = 0..<0
                if j < n, b[j] == 61 {
                    j += 1
                    while j < n, space(b[j]) { j += 1 }
                    if j < n, b[j] == 34 || b[j] == 39 { let q = b[j], v = j + 1; j = b[v...].firstIndex(of: q) ?? n; value = v..<j; j = min(n, j + 1) }
                    else { let v = j; while j < n, !space(b[j]), b[j] != 62 { j += 1 }; value = v..<j }
                }
                if !closing, attrs.count < 40 { let k = str(key).lowercased(); if attrs[k] == nil { attrs[k] = Self.decode(b[value]) } }
            }
            i = min(n, j + 1); from = i
            if closing {
                var k = at, d = depth
                while k !== root, k.tag != name { k = k.up ?? root; d -= 1 }
                if k !== root { at = k.up ?? root; depth = d - 1 }
                continue
            }
            if Self.raw.contains(name) {
                let e = ending(Array(name.utf8), i)
                if name == "script" { if attrs["type"]?.lowercased().contains("ld+json") == true, kept.count < 20 { kept.append(str(i..<e)) } }
                else if name != "style" {
                    let k = PageNode(name, attrs); add(k)
                    if name == "title" { let t = PageNode(""); t.text = Self.decode(b[i..<e]); k.kids = [t]; t.up = k }
                }
                i = e; from = e; continue
            }
            if name == "html" || name == "body" || name == "head" { continue }
            if Self.block.contains(name) { close(["p"], upTo: ["div", "li", "td", "blockquote", "figure", "section", "article", "table"]) }
            if let (same, stop) = Self.siblings[name] { close(same, upTo: stop) }
            let k = PageNode(name, attrs)
            add(k)
            // Deeper than any real page: side by side from here, so that walking the tree never runs out of stack.
            if !Self.void.contains(name), depth < Self.mostDepth { at = k; depth += 1 }
        }
        if from < n { words(from..<n) }
        cut = full; data = kept
    }

    static func decode(_ b: ArraySlice<UInt8>) -> String {
        guard b.contains(38) else { return String(decoding: b, as: UTF8.self) }
        var out: [UInt8] = []; out.reserveCapacity(b.count)
        var i = b.startIndex
        while i < b.endIndex {
            if b[i] == 38, let e = b[i..<min(b.endIndex, i + 12)].firstIndex(of: 59), e > i + 1, let s = entity(String(decoding: b[(i + 1)..<e], as: UTF8.self)) { out += Array(s.utf8); i = e + 1 }
            else { out.append(b[i]); i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }
    private static func entity(_ e: String) -> String? {
        switch e { case "amp": return "&"; case "lt": return "<"; case "gt": return ">"; case "quot": return "\""; case "apos": return "'"; case "nbsp": return "\u{A0}"; default: break }
        guard e.hasPrefix("#") else { return WebText.latin[e] }
        let d = e.dropFirst()
        return (d.first == "x" || d.first == "X" ? UInt32(d.dropFirst(), radix: 16) : UInt32(d)).flatMap { $0 == 0 ? nil : Unicode.Scalar($0) }.map { String(Character($0)) }
    }
}
