import Foundation

// The papers the news can come from, the topics to pick, and what to fetch for a choice of both. Every address is the paper's
// own RSS, given out for reading. Checked on 2026-12-23: a topic a paper no longer keeps up is left out. Pure; tested in Tests/Buddy.

/// The topics offered. Anything else is typed, and looked for in the titles.
enum NewsField: String, CaseIterable {
    case nation, world, business, tech, sports, entertainment, health, science
    var name: String {
        switch self {
        case .nation: L("Current affairs", "Thời sự")
        case .world: L("World", "Thế giới")
        case .business: L("Business", "Kinh doanh")
        case .tech: L("Technology", "Công nghệ")
        case .sports: L("Sports", "Thể thao")
        case .entertainment: L("Entertainment", "Giải trí")
        case .health: L("Health", "Sức khoẻ")
        case .science: L("Science", "Khoa học")
        }
    }
    var icon: String {
        switch self {
        case .nation: "newspaper"
        case .world: "globe"
        case .business: "chart.line.uptrend.xyaxis"
        case .tech: "cpu"
        case .sports: "trophy"
        case .entertainment: "play.rectangle"
        case .health: "heart"
        case .science: "flask"
        }
    }
}

struct NewsSource: Hashable, Identifiable {
    enum Kind: CaseIterable {
        case general, business, tech, entertainment, abroad
        var name: String {
            switch self {
            case .general: L("General", "Tin chung")
            case .business: L("Business", "Kinh doanh")
            case .tech: L("Technology", "Công nghệ")
            case .entertainment: L("Entertainment", "Giải trí")
            case .abroad: L("Abroad", "Nước ngoài")
            }
        }
    }
    /// Kept in the settings, so it never changes. One added by the person has its address here.
    var id: String, name: String, kind = Kind.general
    /// The latest of everything.
    var home: String
    /// The address of each topic it has.
    var fields: [NewsField: String] = [:]
    /// Its site, for a search of only the papers picked.
    var site: String
    /// Its picture, from its own site.
    var logo: String?
    var english = false

    private static func paper(_ id: String, _ name: String, in kind: Kind = .general, _ base: String, _ home: String, site: String, logo: String?, english: Bool = false, _ f: [NewsField: String] = [:]) -> NewsSource {
        func at(_ s: String) -> String { base.replacingOccurrences(of: "%", with: s) }
        return NewsSource(id: id, name: name, kind: kind, home: at(home), fields: f.mapValues(at), site: site, logo: logo, english: english)
    }
    static let google = "google"
    static var edition: String { Lang.current == .vi ? "hl=vi&gl=VN&ceid=VN:vi" : "hl=en-US&gl=US&ceid=US:en" }
    static var all: [NewsSource] {
        [
            paper("vnexpress", "VnExpress", "https://vnexpress.net/rss/%.rss", "tin-moi-nhat", site: "vnexpress.net", logo: "https://s.vnecdn.net/vnexpress/restruct/i/v48/logos/114x114.png",
                  [.nation: "thoi-su", .world: "the-gioi", .business: "kinh-doanh", .tech: "so-hoa", .sports: "the-thao", .entertainment: "giai-tri", .health: "suc-khoe", .science: "khoa-hoc"]),
            paper("tuoitre", "Tuổi Trẻ", "https://tuoitre.vn/rss/%.rss", "tin-moi-nhat", site: "tuoitre.vn", logo: "https://static-tuoitre.tuoitre.vn/zoom/180_180/tuoitre/images/tt-favicon.png",
                  [.nation: "thoi-su", .world: "the-gioi", .business: "kinh-doanh", .tech: "cong-nghe", .sports: "the-thao", .entertainment: "giai-tri", .health: "suc-khoe", .science: "khoa-hoc"]),
            paper("thanhnien", "Thanh Niên", "https://thanhnien.vn/rss/%.rss", "home", site: "thanhnien.vn", logo: "https://thanhnien-static.mediacdn.vn/zoom/180_180/thanhnien.vn/image/tn-favicon.png",
                  [.nation: "thoi-su", .world: "the-gioi", .business: "kinh-te", .tech: "cong-nghe", .sports: "the-thao", .entertainment: "giai-tri", .health: "suc-khoe"]),
            paper("dantri", "Dân trí", "https://dantri.com.vn/rss/%.rss", "home", site: "dantri.com.vn", logo: "https://dantri.com.vn/favicon.ico",
                  [.nation: "thoi-su", .world: "the-gioi", .business: "kinh-doanh", .tech: "cong-nghe", .sports: "the-thao", .entertainment: "giai-tri", .health: "suc-khoe", .science: "khoa-hoc"]),
            paper("vtv", "VTV", "https://vtv.vn/rss/%.rss", "home", site: "vtv.vn", logo: "https://static.mediacdn.vn/vtv.vn/images/favicon.ico",
                  [.nation: "xa-hoi", .world: "the-gioi", .business: "kinh-te", .tech: "cong-nghe", .sports: "the-thao", .entertainment: "van-hoa-giai-tri", .health: "y-te", .science: "cong-nghe/khoa-hoc-cong-nghe"]),
            // Its own icon is 16 dots wide: the letters read better.
            paper("24h", "24h", "https://cdn.24h.com.vn/upload/rss/%.rss", "trangchu24h", site: "24h.com.vn", logo: nil,
                  [.nation: "tintuctrongngay", .world: "tintucquocte", .tech: "congnghethongtin", .sports: "thethao", .entertainment: "giaitri"]),
            paper(google, "Google News", "https://news.google.com/rss%" + edition, "?", site: "news.google.com", logo: "https://www.gstatic.com/gnews/logo/google_news_1024.png",
                  [NewsField.nation: "NATION", .world: "WORLD", .business: "BUSINESS", .tech: "TECHNOLOGY", .sports: "SPORTS", .entertainment: "ENTERTAINMENT", .health: "HEALTH", .science: "SCIENCE"].mapValues { "/headlines/section/topic/\($0)?" }),
            paper("cafef", "CafeF", in: .business, "https://cafef.vn/%.rss", "home", site: "cafef.vn", logo: "https://static.mediacdn.vn/cafef.vn/images/favicon.ico",
                  [.nation: "xa-hoi", .world: "tai-chinh-quoc-te", .business: "vi-mo-dau-tu", .tech: "kinh-te-so"]),
            paper("cafebiz", "CafeBiz", in: .business, "https://cafebiz.vn/rss/%.rss", "home", site: "cafebiz.vn", logo: "https://cafebiz.cafebizcdn.vn/web_images/cafeBiz96.png",
                  [.nation: "xa-hoi", .world: "quoc-te", .business: "cau-chuyen-kinh-doanh", .tech: "cong-nghe"]),
            paper("vneconomy", "VnEconomy", in: .business, "https://vneconomy.vn/%.rss", "tin-moi", site: "vneconomy.vn", logo: "https://vneconomy.vn/favicon.ico",
                  [.world: "kinh-te-the-gioi", .business: "tai-chinh"]),
            paper("genk", "GenK", in: .tech, "https://genk.vn/rss/%.rss", "home", site: "genk.vn", logo: "https://genk.mediacdn.vn/web_images/genk180.png", [.tech: "home", .science: "kham-pha"]),
            paper("hackernews", "Hacker News", in: .tech, "https://news.ycombinator.com/%", "rss", site: "news.ycombinator.com", logo: "https://news.ycombinator.com/y18.svg", english: true, [.tech: "rss"]),
            paper("verge", "The Verge", in: .tech, "https://www.theverge.com/rss/%index.xml", "", site: "theverge.com", logo: "https://www.theverge.com/static-assets/icons/apple-touch-icon.png", english: true, [.tech: "", .science: "science/", .entertainment: "entertainment/"]),
            paper("techcrunch", "TechCrunch", in: .tech, "https://techcrunch.com/%", "feed/", site: "techcrunch.com", logo: "https://techcrunch.com/wp-content/uploads/2015/02/cropped-cropped-favicon-gradient.png?w=180", english: true, [.tech: "feed/"]),
            paper("ars", "Ars Technica", in: .tech, "https://feeds.arstechnica.com/arstechnica/%", "index", site: "arstechnica.com", logo: "https://cdn.arstechnica.net/favicon.ico", english: true, [.tech: "index", .science: "science"]),
            paper("kenh14", "Kênh 14", in: .entertainment, "https://kenh14.vn/rss/%.rss", "home", site: "kenh14.vn", logo: "https://kenh14cdn.com/web_images/kenh14-favicon.ico",
                  [.nation: "xa-hoi", .tech: "tek-life", .sports: "sport", .entertainment: "star", .health: "suc-khoe"]),
            // All its topics give the same list, so it has none.
            paper("bbcvi", "BBC Tiếng Việt", in: .abroad, "https://feeds.bbci.co.uk/%/rss.xml", "vietnamese", site: "bbc.com/vietnamese", logo: "https://static.files.bbci.co.uk/ws/simorgh-assets/public/vietnamese/images/icons/icon-192x192.png"),
            paper("bbc", "BBC News", in: .abroad, "https://feeds.bbci.co.uk/%/rss.xml", "news", site: "bbc.com", logo: "https://static.files.bbci.co.uk/ws/simorgh-assets/public/news/images/icons/icon-192x192.png", english: true,
                  [.world: "news/world", .business: "news/business", .tech: "news/technology", .sports: "sport", .entertainment: "news/entertainment_and_arts", .health: "news/health", .science: "news/science_and_environment"]),
            paper("guardian", "The Guardian", in: .abroad, "https://www.theguardian.com/%/rss", "international", site: "theguardian.com", logo: "https://assets.guim.co.uk/static/frontend/icons/homescreen/apple-touch-icon-512.png", english: true,
                  [.world: "world", .business: "uk/business", .tech: "uk/technology", .sports: "uk/sport", .entertainment: "uk/culture", .health: "society/health", .science: "science"]),
        ]
    }
    /// Shown first to pick from, after those that are on.
    static let first = ["vnexpress", "tuoitre", "dantri", "genk", "cafef", "bbcvi"]
    static var usual: [String] { Lang.current == .vi ? ["vnexpress", "tuoitre", google] : [google] }
    static let mostOwn = 10

    /// A feed the person gave the address of; nil when it is no web address.
    static func own(_ link: String) -> NewsSource? {
        guard let f = Follow.target(link, now: 0), f.kind == .feed, let host = URL(string: f.url)?.host else { return nil }
        let site = host.replacingOccurrences(of: "www.", with: "")
        return NewsSource(id: f.url, name: site, home: f.url, site: site, logo: "https://\(host)/favicon.ico")
    }
    /// Those kept in the settings, in the order of the list; the usual ones when none is left.
    static func read(_ saved: [String]?, own: [String] = []) -> [NewsSource] {
        let list = all + own.compactMap(Self.own), s = Set(saved ?? []), on = list.filter { s.contains($0.id) }
        return on.isEmpty ? list.filter { usual.contains($0.id) } : on
    }
    static func named(_ name: String, in list: [NewsSource]) -> NewsSource? {
        // Google News writes "Báo Dân trí".
        let n = name.hasPrefix("Báo ") ? String(name.dropFirst(4)) : name
        return list.first { $0.name == name } ?? list.first { $0.name == n }
    }

    /// Whose story it is, for the mark beside it: there is always one. A known paper by name, then by site; a project by its owner;
    /// else the paper Google names, whose icon Google has too, so a site nobody picked is not visited for it.
    static func of(_ h: Headline, in list: [NewsSource], follow f: Follow? = nil) -> NewsSource {
        if let f, f.kind == .repo { return f.source }
        let host = (h.site ?? "").replacingOccurrences(of: "www.", with: "")
        if let s = named(h.source, in: list) ?? list.first(where: { !host.isEmpty && ($0.site == host || host.hasSuffix("." + $0.site)) }) { return s }
        if !host.isEmpty { return NewsSource(id: "site " + host, name: h.source.isEmpty ? host : h.source, home: "", site: host, logo: "https://www.google.com/s2/favicons?domain=\(host)&sz=64") }
        if let f, f.kind == .feed { return f.source }
        // Read by an older version, which did not keep the site.
        return NewsSource(id: "name " + h.source, name: h.source, home: "", site: "", logo: nil)
    }
    /// The feeds read for pictures of the words followed: the papers picked, then a few with short feeds, four in all.
    static func forPictures(_ picked: [NewsSource]) -> [NewsSource] {
        let more = Lang.current == .vi ? ["vnexpress", "tuoitre", "thanhnien", "vtv"] : ["bbc", "verge", "ars"]
        let mine = picked.filter { $0.id != google }, rest = all.filter { s in more.contains(s.id) && !mine.contains { $0.id == s.id } }
        return Array((mine + rest).prefix(4))
    }
    /// For when there is no logo: "Báo Lâm Đồng" is an L, not one more B.
    var letter: String {
        if id == "24h" { return "24" }
        let n = ["Báo ", "Tạp chí "].first(where: name.hasPrefix).map { String(name.dropFirst($0.count)) } ?? name
        return n.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? ""
    }

    /// One from each paper in turn, the same story once.
    static func mix(_ lists: [[Headline]], most: Int) -> [Headline] {
        var out: [Headline] = [], told = Told()
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for l in lists where i < l.count {
                if out.count >= most { return out }
                if told.isNew(l[i]) { out.append(l[i]) }
            }
        }
        return out
    }
}

extension Follow {
    /// Its own mark: a project's owner, a feed's site. A word has none of its own.
    var source: NewsSource {
        switch kind {
        case .repo:
            let owner = String(name.split(separator: "/").first ?? "")
            return NewsSource(id: "github " + owner, name: owner, home: "", site: "github.com", logo: "https://github.com/\(owner).png?size=88")
        case .feed: return NewsSource.own(url) ?? NewsSource(id: url, name: name, home: url, site: "", logo: nil)
        case .word: return NewsSource(id: "word", name: name, home: "", site: "", logo: nil)
        }
    }
}

/// The stories already in a list, to tell the same one from another paper by its title: two of three words shared. Measured on
/// 635 titles of 11 papers: "3 ca mắc MERS-CoV" told twice is caught, today's petrol price and today's dollar stay two stories.
struct Told {
    private var keys = Set<String>(), words: [Set<String>] = []
    mutating func isNew(_ h: Headline) -> Bool {
        let list = Fold.words(h.title), w = Set(list)
        guard keys.insert(list.joined(separator: " ")).inserted else { return false }
        // A short title says too little to compare.
        guard w.count >= 5 else { return true }
        if words.contains(where: { Double($0.intersection(w).count) >= 0.65 * Double($0.union(w).count) }) { return false }
        words.append(w)
        return true
    }
}

/// What the news is made of: the papers that are on and the topics picked. No topic: everything.
struct NewsChoice: Equatable {
    /// `topics`: a NewsField's own word, or what was typed.
    var sources: [NewsSource], topics: [String] = []
    static let mostTopics = 12, mostFeeds = 40, fresh = 3 * 86400.0
    /// Headlines kept of one reading, and how many are shown before "Show more". The feeds hold them all: more costs no reading.
    static let most = 60, counts = [5, 10, 20], usualCount = 10

    static func name(_ topic: String) -> String { NewsField(rawValue: topic)?.name ?? topic }
    static func icon(_ topic: String) -> String { NewsField(rawValue: topic)?.icon ?? "number" }
    /// The topic meant by what was typed: one of ours when it has that name.
    static func topic(_ typed: String) -> String? {
        let t = Headline.clean(typed, 40), w = Fold.words(t)
        guard !w.isEmpty else { return nil }
        return NewsField.allCases.first { Fold.words($0.name) == w }?.rawValue ?? t
    }
    /// "Công nghệ, xe điện · 5 báo".
    var line: String {
        let n = topics.map(Self.name), p = sources.count
        let about = n.isEmpty ? L("All topics", "Mọi chủ đề") : n.count < 3 ? n.joined(separator: ", ") : "\(n[0]), \(n[1]) " + L("and \(n.count - 2) more", "và \(n.count - 2) chủ đề nữa")
        return about + " · " + L(p == 1 ? "1 paper" : "\(p) papers", "\(p) báo")
    }

    // MARK: What to fetch

    /// One feed read for one topic. `word`: only the titles with it. `search`: Google's answer, which has no pictures and comes last.
    struct Job: Equatable { var topic: Int, source: String, url: String, word: String? = nil, search = false }
    var jobs: [Job] {
        if topics.isEmpty { return sources.map { Job(topic: 0, source: $0.id, url: $0.home) } }
        var out: [Job] = []
        for (i, t) in topics.enumerated() {
            if let f = NewsField(rawValue: t) { out += sources.compactMap { s in s.fields[f].map { Job(topic: i, source: s.id, url: $0) } } }
            else {
                out += sources.filter { $0.id != NewsSource.google }.map { Job(topic: i, source: $0.id, url: $0.home, word: t) }
                if let u = search(t) { out.append(Job(topic: i, source: NewsSource.google, url: u, search: true)) }
            }
        }
        // A great many of both: some of every topic rather than all of the first.
        var turn: [Int: Int] = [:], seen = Set<String>()
        let order = out.map { j -> (Job, Int) in defer { turn[j.topic, default: 0] += 1 }; return (j, j.search ? 0 : turn[j.topic, default: 0]) }
        let keep = Set(order.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0.url).filter { seen.insert($0).inserted }.prefix(Self.mostFeeds))
        return out.filter { keep.contains($0.url) }
    }
    /// The word in Google News: everywhere when Google News is on, else only in the papers that are.
    private func search(_ word: String) -> String? {
        var q = word
        if !sources.contains(where: { $0.id == NewsSource.google }) { q += " (" + sources.prefix(10).map { "site:" + $0.site }.joined(separator: " OR ") + ")" }
        return (q + " when:3d").addingPercentEncoding(withAllowedCharacters: .alphanumerics).map { "https://news.google.com/rss/search?q=\($0)&" + NewsSource.edition }
    }
    /// The word stands in the title. Typed with marks, the marks count: "vàng" is not "vắng".
    static func has(_ title: String, _ word: String) -> Bool {
        func parts(_ s: String) -> [String] { s.precomposedStringWithCanonicalMapping.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let plain = Fold.unmarked(word), t = plain ? Fold.words(title) : parts(title), w = plain ? Fold.words(word) : parts(word)
        guard !w.isEmpty, t.count >= w.count else { return false }
        return (0...(t.count - w.count)).contains { Array(t[$0..<($0 + w.count)]) == w }
    }
    /// The feeds as one list: every topic in turn, in each the papers in turn, the one with the latest story first.
    func put(_ got: [(job: Job, items: [Headline])], now: Double, most: Int) -> [Headline] {
        NewsSource.mix((0..<max(1, topics.count)).map { i in
            let mine = got.filter { $0.job.topic == i }
            func lists(_ search: Bool) -> [[Headline]] {
                mine.filter { $0.job.search == search }.map { g in g.items.filter { h in now - (h.at ?? now) < Self.fresh && (g.job.word.map { Self.has(h.title, $0) } ?? true) } }.filter { !$0.isEmpty }
                    .enumerated().sorted { a, b in let x = min(now, a.element[0].at ?? 0), y = min(now, b.element[0].at ?? 0); return x != y ? x > y : a.offset < b.offset }.map(\.element)
            }
            return NewsSource.mix(lists(false), most: most) + NewsSource.mix(lists(true), most: most)
        }, most: most)
    }

    // MARK: Picking

    enum Extra: Equatable { case word(String), link(String) }
    /// What the letters typed so far point at, marks or not, and what can be added when nothing has just that name.
    static func find(_ typed: String, topics: [String], sources: [NewsSource]) -> (topics: [String], sources: [NewsSource], add: Extra?) {
        let raw = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.contains("://") { return ([], [], NewsSource.own(raw).map { .link($0.id) }) }
        let q = Fold.words(raw), start = q.joined(separator: " ")
        guard !q.isEmpty else { return ([], [], nil) }
        func hit(_ name: String) -> Bool { let w = Fold.words(name); return w.indices.contains { w[$0...].joined(separator: " ").hasPrefix(start) } }
        var known = NewsField.allCases.map(\.rawValue)
        known += topics.filter { !known.contains($0) }
        let same = known.contains { Fold.words(name($0)) == q } || sources.contains { Fold.words($0.name) == q }
        return (known.filter { hit(name($0)) }, sources.filter { hit($0.name) }, same ? nil : .word(Headline.clean(raw, 40)))
    }
    /// Those that are on, then others up to six: a short page.
    static func six(_ on: [String], _ more: [String]) -> [String] {
        var out = on
        for m in more where out.count < 6 && !out.contains(m) { out.append(m) }
        return out
    }
}
