import Foundation

// The article in a page: its title, words and pictures, or why there is none to show. It never guesses in silence: a page that is
// locked, cut short or no article says so, and the reader offers the browser. Pure; tested in Tests/Reader.

struct Article: Equatable {
    struct Run: Equatable { var text: String, bold = false, italic = false, link: String? = nil }
    struct Picture: Equatable { var url: String, width: Int?, height: Int?, caption = "" }
    enum Block: Equatable {
        case text([Run]), head(String), item([Run], number: Int?), quote([Run]), picture(Picture), table([[String]])
        /// Something the page shows and a page without scripts cannot: a film, a post, a chart.
        case missing(Missing)
    }
    enum Missing: Equatable { case video, embed }

    var title: String, lead = "", at: Double?, blocks: [Block]
    /// Letters of the text, title and captions apart.
    var size: Int { lead.count + blocks.reduce(0) { $0 + $1.size } }
    var pictures: [Picture] { blocks.compactMap { if case .picture(let p) = $0 { p } else { nil } } }

    enum Why: Equatable { case locked, video, none, cut, offline, refused }
    enum Result: Equatable { case whole(Article), no(Why) }

    static func read(_ data: Data, charset: String? = nil, url: URL) -> Result { read(PageTree.string(data, charset: charset), url: url) }
    static func read(_ page: String, url: URL) -> Result {
        let tree = PageTree(page)
        if tree.cut { return .no(.cut) }
        return ArticleFinder(tree, url).result()
    }
}
extension Article.Block {
    var size: Int {
        switch self {
        case .text(let r), .quote(let r), .item(let r, _): r.reduce(0) { $0 + $1.text.count }
        case .head(let s): s.count
        case .table(let t): t.joined().reduce(0) { $0 + $1.count }
        case .picture, .missing: 0
        }
    }
}

private final class ArticleFinder {
    let tree: PageTree, url: URL
    var meta: [String: String] = [:]
    var title = "", facts = Facts()
    init(_ t: PageTree, _ u: URL) { tree = t; url = u }

    // MARK: What the page says about itself

    struct Facts { var free = true, body = 0, at: String?, head: String?, video = false, article = false }
    private func readFacts() {
        for d in tree.data where d.utf8.count < 1_000_000 {
            guard let j = try? JSONSerialization.jsonObject(with: Data(d.utf8)) else { continue }
            walk(j, 0)
        }
    }
    private func walk(_ j: Any, _ depth: Int) {
        guard depth < 6 else { return }
        if let a = j as? [Any] { a.prefix(50).forEach { walk($0, depth + 1) }; return }
        guard let o = j as? [String: Any] else { return }
        let kinds = (o["@type"] as? [String]) ?? (o["@type"] as? String).map { [$0] } ?? []
        if kinds.contains(where: { $0.hasSuffix("Article") || $0 == "BlogPosting" }) {
            facts.article = true
            if let f = o["isAccessibleForFree"] { facts.free = facts.free && !(["false", "0"].contains("\(f)".lowercased())) }
            if let b = o["articleBody"] as? String { facts.body = max(facts.body, Self.tidy(b.replacing(#/<[^>]{1,300}>/#, with: " ")).count) }
            facts.at = facts.at ?? o["datePublished"] as? String
            facts.head = facts.head ?? o["headline"] as? String
        } else if kinds.contains("VideoObject") { facts.video = true }
        if let g = o["@graph"] { walk(g, depth + 1) }
    }

    /// One line: runs of blanks are one space, what cannot be seen is gone.
    static func tidy(_ s: String) -> String {
        var out: [UInt8] = [], gap = false
        out.reserveCapacity(s.utf8.count)
        for u in s.unicodeScalars {
            let v = u.value
            if v < 33 || v == 127 || v >= 128 && blank(u) { gap = true; continue }
            if v >= 0x200B, u.properties.generalCategory == .format, v != 0x200D { continue }
            if gap, !out.isEmpty { out.append(32) }
            gap = false
            if v < 128 { out.append(UInt8(v)) } else { out.append(contentsOf: UTF8.encode(u)!) }
        }
        return String(decoding: out, as: UTF8.self)
    }
    /// Beyond ASCII: the other spaces and the old control codes.
    static func blank(_ u: Unicode.Scalar) -> Bool { let v = u.value; return v < 0xA1 || v == 0x1680 || v >= 0x2000 && v <= 0x200A || v == 0x2028 || v == 0x2029 || v == 0x202F || v == 0x205F || v == 0x3000 }

    // MARK: What is not the article

    private static let never: Set<String> = ["nav", "footer", "aside", "form", "button", "select", "input", "label", "dialog", "noscript", "template", "style", "link", "meta", "title", "textarea", "menu"]
    /// Whole words of a class or id, so "header" does not catch "subheader" and "ad" not "read".
    private static let names: Set<String> = ["ad", "ads", "advert", "advertisement", "adsbygoogle", "banner", "breadcrumb", "breadcrumbs", "comment", "comments", "cookie", "consent", "footer", "hidden", "login", "menu", "modal", "nav", "navbar",
        "newsletter", "outbrain", "taboola", "paywall", "popup", "promo", "recommend", "recommended", "related", "share", "sharing", "sidebar", "signup", "social", "socials", "sponsor", "sponsored", "subscribe", "tag", "tags", "tooltip", "widget", "toolbar",
        "relate", "relationnews", "lienquan", "tinlienquan", "tinmoi", "docthem", "xemthem", "binhluan", "quangcao", "audio", "rating", "vote", "bookmark", "hide", "logo"]
    private static let parts = ["related", "lien-quan", "lienquan", "comment", "newsletter", "social", "advert", "recommend", "readmore", "read-more", "most-read", "mostread", "breadcrumb", "sharebar", "share-", "-share", "banner-ads", "ads-", "-ads", "linkinline", "link-content-footer", "newsincontent", "bv-lq", "relatednews", "box-tinlienquan", "tinlienquan", "tin-lien", "author-bio", "cookie", "audio-player", "visually-hidden", "screen-reader", "sr-only"]
    /// What holds the text, whatever its class says: VnExpress has it in a "sidebar-1".
    private var keep: Set<ObjectIdentifier> = []
    private func aside(_ n: PageNode) -> Bool { !keep.contains(ObjectIdentifier(n)) && Self.odd(n) }
    private static func odd(_ n: PageNode) -> Bool {
        if never.contains(n.tag) { return true }
        if n.attrs["hidden"] != nil || n.attrs["aria-hidden"] == "true" && n.tag != "img" { return true }
        if let s = n.attrs["style"]?.lowercased().replacingOccurrences(of: " ", with: ""), s.contains("display:none") || s.contains("visibility:hidden") { return true }
        if let r = n.attrs["role"], ["navigation", "complementary", "dialog", "banner", "contentinfo", "search"].contains(r) { return true }
        let l = n.label
        guard l.count > 1 else { return false }
        if good(l) { return false }
        if l.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).contains(where: { names.contains(String($0)) }) { return true }
        return parts.contains { l.contains($0) }
    }
    /// Names papers give to the text itself.
    private static let bodies = ["detail-content", "article-body", "article__body", "articlebody", "fck_detail", "entry-content", "post-content", "article-content", "story-body", "singular-content", "news-content", "content-detail", "detail__content", "duet--article--article-body-component", "maincontent"]
    static func good(_ l: String) -> Bool { bodies.contains { l.contains($0) } }
    private static func isBody(_ n: PageNode) -> Bool { n.attrs["itemprop"] == "articleBody" || n.attrs["data-role"] == "content" || good(n.label) }

    // MARK: Finding it

    private var score: [ObjectIdentifier: (PageNode, Double)] = [:]
    private static let inline: Set<String> = ["", "a", "b", "strong", "i", "em", "u", "span", "font", "mark", "small", "sub", "sup", "code", "abbr", "cite", "q", "s", "del", "ins", "time", "br", "wbr", "bdi", "bdo", "data", "var", "kbd", "big"]
    /// Letters in links, of all letters.
    private static func linked(_ n: PageNode) -> Double {
        var inside = 0, total = 0
        func go(_ k: PageNode, _ a: Bool) { if k.tag.isEmpty { let c = k.text.utf8.count; total += c; if a { inside += c } } else { for x in k.kids { go(x, a || k.tag == "a") } } }
        go(n, false)
        return total == 0 ? 0 : Double(inside) / Double(total)
    }
    /// Every paragraph a reader of the page would call text, in order, with its length.
    private var found: [(node: PageNode, size: Int)] = []
    private func weigh(_ n: PageNode) {
        if aside(n) || n.tag == "figcaption" || n.label.contains("caption") { return }
        let direct = n.kids.contains { $0.tag.isEmpty && $0.text.utf8.count > 60 && Self.tidy($0.text).utf8.count > 60 }
        if n.tag == "p" || (n.tag == "div" || n.tag == "span" || n.tag == "td") && direct {
            let t = Self.tidy(n.words)
            if t.count >= 40, Self.linked(n) < 0.5 {
                found.append((n, t.count))
                let s = 1 + Double(t.filter { $0 == "," || $0 == "." }.count) * 0.5 + Double(t.count) / 100
                var k: PageNode? = n.tag == "p" ? n.up : n, share = 1.0, hop = 0
                while let x = k, hop < 5 {
                    let o = ObjectIdentifier(x); score[o] = (x, (score[o]?.1 ?? 0) + s * share)
                    k = x.up; hop += 1; share = [1, 0.75, 0.45, 0.3, 0.2][min(hop, 4)]
                }
            }
            return
        }
        for k in n.kids { weigh(k) }
    }
    private static func holds(_ a: PageNode, _ n: PageNode) -> Bool { var k: PageNode? = n; while let x = k { if x === a { return true }; k = x.up }; return false }
    private func inside(_ a: PageNode) -> Int { found.reduce(0) { $0 + (Self.holds(a, $1.node) ? $1.size : 0) } }

    func result() -> Article.Result {
        readFacts()
        var h1: String?
        tree.root.each { n in
            if n.tag == "meta", let k = n.attrs["property"] ?? n.attrs["name"] ?? n.attrs["itemprop"], let v = n.attrs["content"], self.meta[k.lowercased()] == nil { self.meta[k.lowercased()] = v }
            if n.tag == "title", self.meta["<title>"] == nil { self.meta["<title>"] = n.words }
            if n.tag == "h1", h1 == nil { let t = Self.tidy(n.words); if t.count > 8 { h1 = t } }
            return true
        }
        title = Self.tidy(h1 ?? facts.head ?? meta["og:title"] ?? meta["<title>"] ?? "")
        // The page says itself that it is not for everybody: its text is left alone, whatever of it was sent.
        if !facts.free || meta["article:content_tier"].map({ $0 == "locked" || $0 == "metered" }) == true { return .no(.locked) }

        tree.root.each { n in
            if Self.never.contains(n.tag) { return false }
            guard Self.isBody(n) || n.tag == "article", Self.tidy(n.words).count > 400 else { return true }
            var k: PageNode? = n
            while let x = k { if !self.keep.insert(ObjectIdentifier(x)).inserted { break }; k = x.up }
            return true
        }
        weigh(tree.root)
        let all = found.reduce(0) { $0 + $1.size }
        // A part the paper itself names as the text wins, when it holds enough of what was found.
        var named: (PageNode, Int)?
        tree.root.each { n in
            if Self.never.contains(n.tag) { return false }
            if Self.isBody(n) { let c = inside(n); if c > (named?.1 ?? 0) { named = (n, c) } }
            return true
        }
        var body = score.values.max { $0.1 < $1.1 }?.0
        if let (n, c) = named, c > 250, Double(c) > Double(all) * 0.5 { body = n }
        else if let best = body {
            // Some papers cut the text into many boxes: up from the best one as long as that brings clearly more of it, and not
            // past the element that is the article.
            var k = best, have = inside(best)
            while let up = k.up, up !== tree.root, k.tag != "article", k.tag != "main" {
                let c = inside(up); if Double(c) > Double(have) * 1.12 { body = up; have = c }
                k = up
            }
        }
        guard let body else { return .no(isVideo ? .video : .none) }
        var blocks = collect(body)
        blocks = clean(blocks)
        let lead = self.lead(body, blocks)
        let art = Article(title: title, lead: lead, at: date(), blocks: blocks), size = Self.size(blocks)

        let paragraphs = blocks.filter { if case .text = $0 { $0.size > 40 } else { false } }.count, pictures = art.pictures.count
        if Self.locked(blocks) { return .no(.locked) }
        if isVideo, size < 900 { return .no(.video) }
        let enough = size >= 500 && paragraphs >= 2 || pictures >= 3 && size >= 200 || size >= 250 && paragraphs >= 2 && (facts.article || meta["og:type"] == "article")
        guard enough, !title.isEmpty else { return .no(.none) }
        // The page tells how long its text is, or shows clearly more of it elsewhere: then this is not all of it.
        if facts.body > 400, Double(size + lead.count) < Double(facts.body) * 0.7 { return .no(.cut) }
        let here = inside(body)
        // Elsewhere: many paragraphs standing together. The lines under other stories each stand alone.
        var groups: [ObjectIdentifier: Int] = [:]
        for f in found where !Self.holds(body, f.node) { if let g = f.node.up?.up { groups[ObjectIdentifier(g), default: 0] += f.size } }
        if Double(groups.values.max() ?? 0) > Double(here) * 0.5 || Double(size) < Double(here) * 0.8 { return .no(.cut) }
        return .whole(art)
    }
    private static func size(_ b: [Article.Block]) -> Int { b.reduce(0) { $0 + $1.size } }
    private var isVideo: Bool { facts.video && !facts.article || meta["og:type"]?.hasPrefix("video") == true || url.path.contains("/videos/") || url.path.contains("/video/") }

    /// The last lines ask to pay or sign in to go on.
    private static func locked(_ blocks: [Article.Block]) -> Bool {
        let end = blocks.suffix(4).map { b -> String in
            switch b { case .text(let r), .quote(let r), .item(let r, _): r.map(\.text).joined().lowercased(); case .head(let h): h.lowercased(); default: "" }
        }
        return end.contains { t in t.count < 260 && ["subscribe to continue", "subscribe to read", "subscribe to keep reading", "to continue reading", "continue reading this article", "sign in to read", "log in to read", "already a subscriber", "for subscribers only",
            "đăng nhập để đọc tiếp", "đăng nhập để xem tiếp", "đăng ký để đọc tiếp", "để đọc tiếp bài", "dành cho độc giả trả phí", "đăng ký gói", "mua gói đọc"].contains { t.contains($0) } }
    }

    private func date() -> Double? {
        for s in [facts.at, meta["article:published_time"], meta["datepublished"], meta["pubdate"], meta["date"]] { if let s, let d = WebText.date(s) ?? Self.plain(s) { return d } }
        return nil
    }
    /// "2026-12-28T16:20:00" without a zone: the Vietnamese papers mean their own time.
    private static func plain(_ s: String) -> Double? {
        guard let m = s.firstMatch(of: #/^\d{4}-\d\d-\d\d[T ]\d\d:\d\d(:\d\d)?/#) else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
        f.dateFormat = m.1 == nil ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd HH:mm:ss"
        return f.date(from: String(m.0).replacingOccurrences(of: "T", with: " "))?.timeIntervalSince1970
    }

    /// The lines under the title that stand outside the text. The text may begin with them: then there is no lead.
    private func lead(_ body: PageNode, _ blocks: [Article.Block]) -> String {
        let said = Self.tidy(meta["og:description"] ?? meta["description"] ?? "").lowercased()
        var got = "", under: PageNode?, over = false   // the box of the title once it is past the title, and not yet at the text
        tree.root.each { n in
            if !got.isEmpty || over { return false }
            if n === body { over = true; return false }
            if n.tag == "h1" { under = n.up; return false }
            if n.tag == "header" ? Self.linked(n) > 0.5 : self.aside(n) { return false }
            guard ["h2", "h3", "p", "div", "span", "strong"].contains(n.tag) else { return true }
            let t = Self.tidy(n.words)
            guard t.count >= 40, t.count < 700, Self.linked(n) < 0.3 else { return true }
            let l = n.label, low = t.lowercased()
            let named = under != nil && (n.tag == "p" && n.up === under || ["sapo", "standfirst", "dek", "article__summary"].contains { l.contains($0) } || n.attrs["data-role"] == "sapo" || n.attrs["data-gu-name"] == "standfirst" || n.tag == "p" && l.contains("description"))
            if named || said.count > 40 && low.hasPrefix(said.prefix(40)) || said.contains(low.prefix(60)) && n.tag != "div" { got = t; return false }
            return true
        }
        guard got != title, !got.isEmpty else { return "" }
        let key = got.prefix(40).lowercased()
        for b in blocks.prefix(6) { if case .text(let r) = b, r.map(\.text).joined().lowercased().contains(key) { return "" } }
        return got
    }

    // MARK: Taking it down

    private func collect(_ body: PageNode) -> [Article.Block] {
        var out: [Article.Block] = [], runs: [Article.Run] = []
        func trimmed() -> [Article.Run] {
            var r: [Article.Run] = [], space = true
            for x in runs {
                var t = ""
                for u in x.text.unicodeScalars {
                    if u.value < 33 || u.value == 127 || u.value >= 128 && Self.blank(u) { if !space { t.append(" "); space = true } }
                    else if u.value >= 0x200B, u.properties.generalCategory == .format, u.value != 0x200D { continue }
                    else { t.unicodeScalars.append(u); space = false }
                }
                if t.isEmpty { continue }
                if let l = r.last, l.bold == x.bold, l.italic == x.italic, l.link == x.link { r[r.count - 1].text += t } else { var y = x; y.text = t; r.append(y) }
            }
            while let l = r.last, l.text.allSatisfy(\.isWhitespace) { r.removeLast() }
            if let l = r.last, l.text.hasSuffix(" ") { r[r.count - 1].text.removeLast() }
            return r
        }
        enum Kind { case text, item(Int?), quote }
        var kind = Kind.text
        func flush() {
            let r = trimmed(); runs = []
            guard !r.isEmpty else { return }
            switch kind { case .text: out.append(.text(r)); case .item(let n): out.append(.item(r, number: n)); case .quote: out.append(.quote(r)) }
        }
        func go(_ n: PageNode, bold: Bool, italic: Bool, link: String?) {
            if n.tag.isEmpty { runs.append(.init(text: n.text, bold: bold, italic: italic, link: link)); return }
            switch n.tag {
            case "iframe":
                let s = (n.attrs["src"] ?? n.attrs["data-src"] ?? "").lowercased()
                flush()
                if s.contains("youtube") || s.contains("video") || s.contains("player") || s.contains("vimeo") { out.append(.missing(.video)) }
                else if ["twitter", "x.com", "facebook", "instagram", "tiktok", "datawrapper", "flourish", "infogram", "/embed", "bsky"].contains(where: { s.contains($0) }) { out.append(.missing(.embed)) }
                return
            case "video": flush(); out.append(.missing(.video)); return
            case "audio", "svg", "canvas", "object", "embed", "math": return
            default: break
            }
            if n !== body, aside(n) { return }
            let l = n.label
            if n !== body, l.contains("videostream") || n.attrs["type"]?.lowercased() == "videostream" { flush(); out.append(.missing(.video)); return }
            if ["twitter-tweet", "instagram-media", "tiktok-embed"].contains(where: { l.contains($0) }) { flush(); out.append(.missing(.embed)); return }
            switch n.tag {
            case "br":
                // Two in a row part paragraphs, as some papers still write them.
                if runs.last?.text == "\n" { runs.removeLast(); flush() } else { runs.append(.init(text: "\n")) }
            case "h1": return
            case "h2", "h3", "h4", "h5", "h6":
                flush()
                n.each { k in if k.tag == "img" || k.tag == "picture" { picture(k, caption: "") ; return false }; return true }
                let t = Self.tidy(n.words); if !t.isEmpty { out.append(t.count > 220 ? .text([.init(text: t, bold: true)]) : .head(t)) }
            case "img", "picture": flush(); picture(n, caption: "", link: link)
            case "figure":
                flush()
                let cap = n.first { $0.tag == "figcaption" || $0.label.contains("caption") }
                let before = out.count
                func inner(_ k: PageNode, _ to: String?) {
                    if k === cap { return }
                    let to = k.tag == "a" ? k.attrs["href"].flatMap(address) : to
                    if ["img", "picture", "video", "iframe"].contains(k.tag) { go(k, bold: false, italic: false, link: to); return }
                    if k !== n, aside(k) { return }
                    k.kids.forEach { inner($0, to) }
                }
                inner(n, link)
                if out.count == before {   // a figure of words: a quote, a table
                    for k in n.kids where k !== cap { go(k, bold: bold, italic: italic, link: link) }
                    flush()
                } else if let cap, case .picture(var p)? = out.last { p.caption = Self.tidy(cap.words); out[out.count - 1] = .picture(p) }
            case "table": flush(); table(n, bold, italic)
            case "ul", "ol":
                flush()
                // Only links: a list of other stories.
                if Self.linked(n) > 0.8, Self.tidy(n.words).count > 30 { return }
                let was = kind; var i = 0
                for k in n.kids {
                    if k.tag == "li" { i += 1; kind = .item(n.tag == "ol" ? i : nil) }
                    go(k, bold: false, italic: false, link: nil); flush()
                }
                kind = was
            case "blockquote": flush(); let was = kind; kind = .quote; n.kids.forEach { go($0, bold: false, italic: false, link: nil) }; flush(); kind = was
            case "hr": flush()
            default:
                let inline = Self.inline.contains(n.tag)
                if !inline { flush() }
                var link = link
                if n.tag == "a", let h = n.attrs["href"] { link = address(h) }
                // A paragraph that is one link is the way to another story.
                if !inline, n !== body, n.tag == "p" || n.tag == "div", Self.linked(n) > 0.9, !n.words.isEmpty, n.first({ $0.tag == "img" || $0.tag == "p" && $0 !== n }) == nil { return }
                let b = bold || n.tag == "b" || n.tag == "strong", i = italic || n.tag == "i" || n.tag == "em" || n.tag == "cite"
                for k in n.kids { go(k, bold: b, italic: i, link: link) }
                if !inline { flush() }
            }
        }
        func picture(_ n: PageNode, caption: String, link: String? = nil) {
            guard let i = n.first({ $0.tag == "img" }) else { return }
            if aside(i) { return }
            var from = Self.source(i), best = from == nil ? 0 : 599
            if n.tag == "picture" { for s in n.kids where s.tag == "source" { if let set = s.attrs["srcset"] ?? s.attrs["data-srcset"], let x = Self.widest(set), x.1 > best && best < 1000 || from == nil { (from, best) = x } } }
            guard let from, let u = address(from) else { return }
            // One that leads to another page is an advertisement or another story; one that leads to its larger self is fine.
            if let link, let to = URLComponents(string: link), to.path != url.path, to.host != URL(string: u)?.host, !["jpg", "jpeg", "png", "webp", "gif", "avif"].contains((to.path as NSString).pathExtension.lowercased()) { return }
            let style = i.attrs["style"]?.lowercased() ?? ""
            if let m = style.firstMatch(of: #/(?:^|[ ;])(?:height|width): ?(\d{1,2})px/#), Int(m.1) != nil { return }
            func side(_ keys: [String]) -> Int? { keys.lazy.compactMap { i.attrs[$0].flatMap { Int($0.replacingOccurrences(of: "px", with: "")) } }.first { $0 > 0 && $0 < 20_000 } }
            var w = side(["width", "w", "data-width"]), h = side(["height", "h", "data-height"])
            // No size, but a box kept in its shape: "padding-bottom: 60%" on what is around it.
            if w == nil || h == nil {
                var up = i.up
                for _ in 0..<4 {
                    guard let x = up, x !== body else { break }
                    if let m = x.attrs["style"]?.lowercased().firstMatch(of: #/padding-(?:bottom|top): ?(\d{2,3}(?:\.\d+)?)%/#), let k = Double(m.1), k >= 20, k <= 250 { w = 1000; h = Int(k * 10); break }
                    up = x.up
                }
            }
            if let w, w < 80 { return }; if let h, h < 60 { return }   // a sign or a counter
            let path = u.lowercased()
            if path.hasSuffix(".svg") || path.contains("/logo") || path.contains("avatar") || path.contains("icon") { return }
            guard var c = URLComponents(string: u) else { return }
            c.scheme = "https"
            guard let p = c.string else { return }
            if !out.contains(where: { if case .picture(let q) = $0 { q.url == p } else { false } }) { out.append(.picture(.init(url: p, width: h == nil ? nil : w, height: w == nil ? nil : h, caption: caption))) }
        }
        func table(_ n: PageNode, _ bold: Bool, _ italic: Bool) {
            var rows: [[PageNode]] = []
            n.each { k in
                if k !== n, k.tag == "table" { return false }
                if k.tag == "tr" { rows.append(k.kids.filter { $0.tag == "td" || $0.tag == "th" }) }
                return true
            }
            rows.removeAll { $0.isEmpty }
            let wide = rows.map(\.count).max() ?? 0
            let holds = n.first { ["img", "iframe", "video", "picture", "table"].contains($0.tag) && $0 !== n } != nil
            // A frame around a picture and its words, as older papers write them.
            if holds || wide < 2 {
                let at = out.count
                for c in rows.joined() { for k in c.kids { go(k, bold: bold, italic: italic, link: nil) }; flush() }
                if holds, out.count == at + 2, case .picture(var p) = out[at], case .text(let r) = out[at + 1] { p.caption = r.map(\.text).joined(); out.removeLast(); out[at] = .picture(p) }
            } else if wide > 6 || rows.count > 60 { out.append(.missing(.embed)) }
            else { let t = rows.map { $0.map { Self.tidy($0.words) } }.filter { $0.contains { !$0.isEmpty } }; if !t.isEmpty { out.append(.table(t)) } }
        }
        for k in body.kids { go(k, bold: false, italic: false, link: nil) }
        flush()
        return out
    }
    private func address(_ s: String) -> String? { URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: url).flatMap { WebText.link($0.absoluteString)?.absoluteString } }
    /// The address of a picture that comes in later, by script: papers keep the true one beside a blank one.
    private static func source(_ i: PageNode) -> String? {
        for k in ["data-src", "data-original", "data-lazy-src", "src"] { if let s = i.attrs[k], !s.isEmpty, !s.hasPrefix("data:"), !s.contains("blank."), !s.contains("placeholder") { return s } }
        return (i.attrs["srcset"] ?? i.attrs["data-srcset"]).flatMap { widest($0)?.0 }
    }
    /// Of a set of sizes, the smallest that is wide enough here, else the widest.
    private static func widest(_ set: String) -> (String, Int)? {
        let all = set.replacing(#/,\s+/#, with: "\n").split(separator: "\n").compactMap { p -> (String, Int)? in
            let w = p.split(separator: " "); guard let u = w.first else { return nil }
            return (String(u), w.count > 1 ? Int(w[1].dropLast()) ?? 0 : 0)
        }.sorted { $0.1 < $1.1 }
        return all.first { $0.1 >= 1000 } ?? all.last
    }

    /// Ends and seams: the title again, the same picture's words twice, "Read more" lines, the ways to other stories.
    private func clean(_ blocks: [Article.Block]) -> [Article.Block] {
        var out: [Article.Block] = []
        for b in blocks {
            switch b {
            case .text(let r):
                let t = r.map(\.text).joined()
                if t == title || t.count < 2 { continue }
                let low = t.lowercased()
                if r.allSatisfy({ $0.link != nil || $0.text.allSatisfy { !$0.isLetter } }), t.count > 12 { continue }
                if r.contains(where: { $0.link != nil }), ["xem thêm", "đọc thêm", ">> ", ">>", "read more", "related:", "mời độc giả", "see also"].contains(where: { low.hasPrefix($0) }) { continue }
                if low == "advertisement" || low == "quảng cáo" || low.hasPrefix("skip past newsletter") { continue }
                // The line right under a picture that has none yet and says whose it is: its caption.
                if case .picture(var p)? = out.last, p.caption.isEmpty, t.count < 200, low.contains("ảnh:") || low.contains("(ảnh") || low.hasPrefix("ảnh ") || low.hasPrefix("minh họa") || low.hasPrefix("minh hoạ") || low.hasPrefix("photo") { p.caption = t; out[out.count - 1] = .picture(p); continue }
                if out.last == b { continue }
                out.append(b)
            case .missing: if out.last != b { out.append(b) }
            case .head(let h): if h != title, !["related articles", "tin liên quan", "tin cùng chuyên mục", "xem thêm", "đọc thêm", "related"].contains(h.lowercased()) { out.append(b) }
            default: out.append(b)
            }
        }
        // Who wrote it and when, over the first real paragraph: the page's own top line says it.
        if let first = out.firstIndex(where: { if case .text = $0 { $0.size >= 80 } else { false } }), first <= 8 {
            out = out.enumerated().filter { i, b in
                guard i < first, case .text(let r) = b, b.size < 80, let end = r.map(\.text).joined().last else { return true }
                return ".?!…:”\"'’»".contains(end)
            }.map(\.element)
        }
        while case .head? = out.last { out.removeLast() }
        return out
    }
}
