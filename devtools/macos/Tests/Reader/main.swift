import Foundation

// The reader's pure parts, on made-up pages.

var checks = 0, failures = 0
func check(_ ok: Bool, _ what: String) { checks += 1; if !ok { failures += 1; print("✗ \(what)") } }
let site = URL(string: "https://paper.example/news/a-story.html")!
let long = "The river rose by two metres in one night, and the people of the lower town carried what they could up the hill before the bridge was closed."
func p(_ n: Int, _ cls: String = "") -> String { (0..<n).map { "<p\(cls.isEmpty ? "" : " class=\"\(cls)\"")>\($0 + 1). \(long)</p>" }.joined(separator: "\n") }
func page(_ body: String, head: String = "", title: String = "The river rose in the night") -> String { "<!DOCTYPE html><html><head><title>\(title) | Paper</title>\(head)</head><body><h1>\(title)</h1>\(body)</body></html>" }
func whole(_ s: String, _ what: String) -> Article? { if case .whole(let a) = Article.read(s, url: site) { return a }; check(false, "\(what): \(Article.read(s, url: site))"); return nil }
func why(_ s: String) -> Article.Why? { if case .no(let w) = Article.read(s, url: site) { w } else { nil } }
func words(_ a: Article?) -> [String] { a?.blocks.map { switch $0 { case .text(let r), .quote(let r), .item(let r, _): r.map(\.text).joined(); case .head(let h): h; case .picture(let p): "[\(p.caption)]"; case .table(let t): "table \(t.count)"; case .missing(let m): "missing \(m)" } } ?? [] }

// The tree.
do {
    let t = PageTree("<p>One<p>Two &amp; &#7907;&aacute;&nope; <b>bold</b><script>if (a < b) { '<p>no</p>' }</script><style>p{}</style><ul><li>a<li>b</ul><!-- <p>hidden --><td x='1' y=2 z>c")
    var ps: [String] = [], all = ""
    t.root.each { if $0.tag == "p" { ps.append($0.words) }; if $0.tag.isEmpty { all += $0.text }; return true }
    check(ps == ["One", "Two & ợá&nope; bold"], "paragraphs end by themselves, entities are read: \(ps)")
    check(!all.contains("no") || !all.contains("<p>"), "a script is no text")
    check(!all.contains("hidden") && !all.contains("{}"), "nor are comments and styles")
    var li = 0; t.root.each { if $0.tag == "li" { li += 1 }; return true }
    check(li == 2, "a list item ends the one before")
    let cell = t.root.first { $0.tag == "td" }
    check(cell?.attrs == ["x": "1", "y": "2", "z": ""], "attributes in every way of writing: \(cell?.attrs ?? [:])")
    for bad in ["", "<", "</", "<!", "<!--", "<a", "<a href=", "<a href=\"x", "<script>", "&", "&#;", "&#x110000;", "&#0;", "<p", "</p></p></div>", "<<<>>>", "<a =\"\">"] { _ = PageTree(bad); check(true, bad) }
    let deep = PageTree(String(repeating: "<div>", count: 50_000) + "x")
    _ = deep.root.words; check(deep.root.words == "x", "a page nested without end is read, not fallen into")
    check(PageTree(String(repeating: "<i></i>", count: 200_000)).cut, "a page without end is cut, and says so")
    check(PageTree.string(Data([0x63, 0x61, 0x66, 0xE9]), charset: "iso-8859-1") == "café", "another character set")
    check(PageTree.string(Data("Tiếng Việt".utf8), charset: "iso-8859-1") == "Tiếng Việt", "UTF-8 whatever the header says")
    let junk = (0..<40_000).map { UInt8(truncatingIfNeeded: ($0 &* 7919) ^ ($0 >> 3)) }
    _ = Article.read(Data(junk), url: site); check(true, "noise is survived")
}

// An article.
do {
    let a = whole(page("""
        <nav><p>\(long)</p></nav>
        <div class="detail-content"><p>\(long) <a href="/other">A link</a> <strong>and more</strong>.</p>
        <h2>By the river</h2>\(p(3))
        <figure><div style="padding-bottom: 60%"><img data-src="//cdn.example/a.jpg" src="data:image/gif;base64,x"></div><figcaption>The bridge.</figcaption></figure>
        <ul><li>First thing</li><li>Second thing</li></ul><blockquote><p>We left at dawn.</p></blockquote>
        <table><tr><th>Day</th><th>Level</th></tr><tr><td>Monday</td><td>2 m</td></tr></table>
        <iframe src="https://www.youtube.com/embed/x"></iframe>
        <div class="related-news"><p>\(long)</p></div><p>Read more: <a href="/x">Another story of the river</a></p>\(p(1))</div>
        <footer><p>\(long)</p></footer>
        """, head: #"<meta property="article:published_time" content="2026-12-28T10:00:00+07:00">"#), "a usual page")
    let w = words(a)
    check(a?.title == "The river rose in the night" && a?.at == 1_798_426_800, "title and date: \(a?.at ?? 0)")
    check(w.count == 12 && w[10] == "missing video" && w[1] == "By the river" && w[5] == "[The bridge.]" && w[6] == "First thing" && w[8] == "We left at dawn." && w[9] == "table 2", "every kind in its order: \(w.map { $0.prefix(20) })")
    if case .text(let r)? = a?.blocks.first { check(r.contains { $0.link == "https://paper.example/other" } && r.contains { $0.bold }, "links and bold words: \(r.count)") } else { check(false, "first block") }
    if case .picture(let q)? = a?.blocks.first(where: { if case .picture = $0 { true } else { false } }) { check(q.url == "https://cdn.example/a.jpg" && q.width == 1000 && q.height == 600, "the true picture and its shape: \(q)") }
}
do {
    let a = whole(page("<main class=\"sidebar-1\"><article class=\"fck_detail\"><p class=\"description\">\(long)</p>\(p(6, "Normal"))</article></main>"), "text in something called sidebar")
    check(a?.blocks.count == 7, "all of it: \(a?.blocks.count ?? 0)")
    let boxes = whole(page("<article>" + (0..<8).map { "<div class=\"b\($0)\"><div>\(p(2))</div></div>" }.joined() + "</article>"), "text cut into boxes")
    check(boxes?.blocks.count == 16, "every box: \(boxes?.blocks.count ?? 0)")
    let lead = whole(page("<h2 class=\"sapo\">The lower town was empty by the morning, and nobody was hurt.</h2><div class=\"article-body\">\(p(5))</div>"), "a line under the title")
    check(lead?.lead.hasPrefix("The lower town") == true, "it is the lead: \(lead?.lead ?? "")")
    let by = whole(page("<article><p>Ann Other</p><p>28 December 2026</p>\(p(5))</article>"), "who and when on top")
    check(by?.blocks.count == 5, "said once, by the top line: \(by?.blocks.count ?? 0)")
    let ad = whole(page("<article>\(p(3))<a href=\"https://shop.example/\"><img src=\"https://ads.example/b.jpg\"></a><img src=\"/pixel.gif\" width=\"1\" height=\"1\"><a href=\"https://paper.example/large.jpg\"><img src=\"/a.jpg\"></a>\(p(2))</article>"), "pictures that are none")
    check(ad?.pictures.map(\.url) == ["https://paper.example/a.jpg"], "an advertisement and a counter are left out: \(ad?.pictures.map(\.url) ?? [])")
    let evil = whole(page("<article>\(p(4))<p>\(long) <a href=\"javascript:alert(1)\">a</a><a href=\"file:///etc/passwd\">b</a><a href=\"https://u:p@x.example\">c</a></p></article>"), "links that are none")
    if case .text(let r)? = evil?.blocks.last { check(r.allSatisfy { $0.link == nil }, "only web links are links: \(r)") }
}

// Not shown as if it were whole.
do {
    func ld(_ s: String) -> String { "<script type=\"application/ld+json\">{\"@type\":\"NewsArticle\",\(s)}</script>" }
    check(why(page("<article>\(p(8))</article>", head: ld("\"isAccessibleForFree\":false"))) == .locked, "for subscribers, whatever was sent with it")
    check(why(page("<article>\(p(8))</article>", head: ld("\"isAccessibleForFree\":\"False\""))) == .locked, "written as a word too")
    check(why(page("<article>\(p(3))<p>Subscribe to continue reading</p></article>")) == .locked, "asks to pay at the end")
    check(why(page("<article>\(p(3))<p>Đăng nhập để đọc tiếp</p></article>")) == .locked, "asks to sign in")
    check(why(page("<article>\(p(4))</article>", head: ld("\"articleBody\":\"\(String(repeating: long + " ", count: 12))\""))) == .cut, "the page says there is three times as much")
    check(why(page("<div class=\"article-body\">\(p(4))</div><section><div>\(p(3))</div></section>")) == .cut, "as much text elsewhere")
    check(why(page("<p>Please turn on JavaScript.</p>")) == Article.Why.none && why("") == Article.Why.none, "no article")
    check(why(page("<ul>" + (0..<40).map { "<li><a href=\"/\($0)\">\(long)</a></li>" }.joined() + "</ul>")) == Article.Why.none, "a list of other stories")
    check(why(page("<article>\(p(2))</article>", head: "<meta property=\"og:type\" content=\"video.other\">")) == .video, "a film with a few words")
    check(why(page(String(repeating: "<i></i>", count: 200_000))) == .cut, "too large to read to its end")
}

// Where it never goes.
do {
    func ok(_ s: String) -> Bool { URL(string: s).flatMap(PublicPlace.url) != nil }
    check(ok("https://vnexpress.net/a.html") && ok("https://1.1.1.1/") && ok("https://[2606:4700::1111]/"), "public places")
    check(PublicPlace.url(URL(string: "http://paper.example/a?b=1")!)?.absoluteString == "https://paper.example/a?b=1", "plain http is asked over https")
    for bad in ["file:///etc/passwd", "ftp://a.example/", "javascript:1", "data:text/html,x", "https://localhost/", "https://localhost:4400/", "https://a.localhost/", "https://127.0.0.1/", "https://127.1/", "https://2130706433/", "https://0x7f000001/", "https://0/",
                "https://10.0.0.1/", "https://172.16.4.1/", "https://192.168.1.1/", "https://169.254.169.254/latest", "https://100.64.0.1/", "https://224.0.0.1/", "https://[::1]/", "https://[::]/", "https://[::ffff:127.0.0.1]/", "https://[::ffff:c0a8:101]/", "https://[fe80::1]/",
                "https://[fd00::1]/", "https://[64:ff9b::7f00:1]/", "https://[2002:7f00:1::]/", "https://router/", "https://printer.local/", "https://nas.lan/", "https://a.example:8443/", "https://user:pw@a.example/", "http://127.0.0.1:4400/api"] { check(!ok(bad), "never: \(bad)") }
    let wait = DispatchSemaphore(value: 0)
    Task.detached { check(await !PublicPlace.resolves("localhost"), "a name that stands for this Mac"); wait.signal() }
    wait.wait()
}

// What a real page may not fetch, by the address as WebKit writes it.
do {
    let rules = (try? JSONSerialization.jsonObject(with: Data(ReadRules.json.utf8))) as? [[String: Any]] ?? []
    let filters = rules.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
    func stops(_ u: String) -> Bool { filters.contains { u.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil } }
    check(rules.count == ReadRules.home.count + ReadRules.ads.count && filters.count == rules.count, "every rule is written")
    for bad in ["http://localhost:4400/api", "http://localhost/", "ws://localhost:8123/", "http://127.0.0.1:11434/", "https://192.168.1.1/", "http://[::1]/", "http://router/", "http://router./", "http://printer.local/", "http://a.nas.lan:8080/", "https://me:pw@paper.example/",
                "https://stats.g.doubleclick.net/x", "https://doubleclick.net/x"] { check(stops(bad), "a page may not fetch \(bad)") }
    for good in ["https://s1.vnecdn.net/a.js", "https://paper.example/local/a.js?u=http://localhost/", "https://home.paper.example/", "https://1.paper.example/a.png", "https://notdoubleclick.net/x", "https://paper.example/a@2x.png"] { check(!stops(good), "but may \(good)") }
}

// Small ones.
check(WebText.wide("https://cdn2.tuoitre.vn/zoom/80_50/471584752817336320/2026/a.jpg").first == "https://cdn2.tuoitre.vn/thumb_w/1200/471584752817336320/2026/a.jpg" && WebText.wide("https://a.example/471584752817336320/a.jpg").count == 1, "a picture as wide as it is drawn")

print(failures == 0 ? "Reader: \(checks) checks passed" : "Reader: \(failures) of \(checks) failed")
exit(failures == 0 ? 0 : 1)
