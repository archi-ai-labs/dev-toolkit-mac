import AppKit

/// Fetches what BuddyOutside.swift reads, and keeps the last of it: weather every 30 minutes, followed things every hour,
/// news only when asked. It has no timer of its own: the readings the buddy takes anyway call `tick`, and those stop when
/// nobody can see it. A part that is off fetches nothing.
@MainActor final class BuddyOutside {
    private static let d = UserDefaults.standard
    static let every = 1800.0, followEvery = 3600.0, retry = 300.0, newsKeeps = 900.0
    /// Between two words about new things in what you follow.
    static let followGap = 3 * 3600.0

    // MARK: Kept

    static func isOn(_ p: OutsidePart) -> Bool { d.bool(forKey: "buddy.out." + p.rawValue) }
    static func set(_ p: OutsidePart, _ on: Bool) {
        d.set(on, forKey: "buddy.out." + p.rawValue)
        if !on, !isOn(.news), !isOn(.follow) { onIdle() }
    }
    /// Neither news nor following is on: the kept pictures can go. Set by NewsPictures.
    static var onIdle: () -> Void = {}
    private static func load<T: Decodable>(_ key: String, _: T.Type) -> T? { d.data(forKey: "buddy.out." + key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func save<T: Encodable>(_ key: String, _ v: T?) { d.set(v.flatMap { try? JSONEncoder().encode($0) }, forKey: "buddy.out." + key) }

    /// The city picked, or the one the time zone points to.
    static var city: City? {
        get { load("city", City.self) ?? guessed }
        set { save("city", newValue) }
    }
    private static let guessed: City? = City.guess(zone: TimeZone.current.identifier, table: (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? "")
    /// The papers and topics of the news, and the feeds the person added.
    static var choice: NewsChoice {
        get { NewsChoice(sources: NewsSource.read(d.stringArray(forKey: "buddy.out.sources"), own: ownPapers), topics: d.stringArray(forKey: "buddy.out.topics") ?? []) }
        set { d.set(newValue.sources.map(\.id), forKey: "buddy.out.sources"); d.set(newValue.topics, forKey: "buddy.out.topics") }
    }
    /// How many headlines are shown before "Show more".
    static var count: Int {
        get { let n = d.integer(forKey: "buddy.out.count"); return NewsChoice.counts.contains(n) ? n : NewsChoice.usualCount }
        set { d.set(newValue, forKey: "buddy.out.count") }
    }
    static var ownPapers: [String] {
        get { d.stringArray(forKey: "buddy.out.ownPapers") ?? [] }
        set { d.set(newValue, forKey: "buddy.out.ownPapers") }
    }

    private(set) var weather: Weather? = load("forecast", Weather.self) { didSet { Self.save("forecast", weather); onRead() } }
    /// The list as last saved, for when the buddy is off and there is no reader (AgentHost/).
    static var kept: [Follow] { load("follows", [Follow].self) ?? [] }
    private(set) var follows: [Follow] = load("follows", [Follow].self) ?? [] { didSet { Self.save("follows", follows); onRead() } }
    /// The headlines as last read. `failed`: the papers that did not answer.
    struct News { var at: Double, items: [Headline], failed: Set<String> = [], from: NewsChoice }
    private var news: News?
    private var weatherNext = 0.0, followNext = 0.0, reading: Task<Bool, Never>?, busyFollow = false
    /// Says something through the buddy's own gate.
    var post: (BuddyCue, String, String) -> Void = { _, _, _ in }
    /// The weather or what you follow changed: the brief shows it at once (BuddyBrief.swift).
    var onRead: () -> Void = {}
    /// The last look at what you follow found no network. A feed that is gone does not count.
    private(set) var followLost = false
    /// A new number for the strip.
    var onChange: () -> Void = {}

    /// What the strip shows: nothing while the part is off.
    var shown: Weather? { Self.isOn(.weather) ? weather : nil }

    // MARK: By itself

    func tick(_ now: Double = Date().timeIntervalSince1970) {
        if Self.isOn(.weather) {
            if let c = Self.city, now >= weatherNext, reading == nil, now - (weather?.at ?? 0) >= Self.every || weather?.city != c { Task { await readWeather() } }
            sayRain(now)
        }
        if Self.isOn(.follow), !follows.isEmpty, now >= followNext, !busyFollow, follows.contains(where: { now - ($0.readAt ?? 0) >= Self.followEvery }) { Task { await readFollows() } }
        if Self.isOn(.follow) { sayNew(now) }
    }

    /// Once a day, in waking hours, up to four hours ahead.
    private func sayRain(_ now: Double) {
        guard BuddySettings.news, BuddySettings.energy != .quiet, let w = weather, !w.old(now), (6..<22).contains(Calendar.current.component(.hour, from: Date(timeIntervalSince1970: now))) else { return }
        let day = BuddyStorage.History.day(Date(timeIntervalSince1970: now))
        guard Self.d.string(forKey: "buddy.out.rainTold") != day, let r = w.rainSoon(now) else { return }
        Self.d.set(day, forKey: "buddy.out.rainTold")
        post(.rain, L("Rain is likely around \(w.clock(r.at)):00", "Khoảng \(w.clock(r.at)) giờ dễ có mưa"), L("\(w.city.name), \(r.rain)% chance. Take an umbrella.", "\(w.city.name), khả năng \(r.rain)%. Mang ô nhé."))
    }

    private func sayNew(_ now: Double) {
        guard BuddySettings.news, BuddySettings.energy != .quiet, now - Self.d.double(forKey: "buddy.out.newTold") >= Self.followGap else { return }
        let ids = Set(follows.flatMap(\.fresh)), told = Set(Self.d.stringArray(forKey: "buddy.out.newIds") ?? [])
        guard !ids.subtracting(told).isEmpty, let n = Follow.notice(follows) else { return }
        Self.d.set(now, forKey: "buddy.out.newTold"); Self.d.set(Array(ids), forKey: "buddy.out.newIds")
        post(.follow, n.title, n.detail)
    }

    // MARK: Reading

    /// The forecast for the saved city. false: nothing came, the last one stays.
    @discardableResult func readWeather() async -> Bool {
        // One at a time: whoever asks meanwhile waits for the same reading, unless the city changed under it.
        if let r = reading, await r.value, weather?.city == Self.city { return true }
        guard let c = Self.city else { return false }
        let t = Task { () -> Bool in
            let w = await Self.forecast(c)
            // Switched off, or another city picked meanwhile.
            guard Self.isOn(.weather), c == Self.city else { return false }
            guard let w else { weatherNext = Date().timeIntervalSince1970 + Self.retry; return false }
            weather = w; onChange()
            return true
        }
        reading = t
        let ok = await t.value
        if reading == t { reading = nil }
        return ok
    }
    /// For an answer: a reading of the last ten minutes will do.
    func freshWeather() async -> Weather? {
        if weather?.city != Self.city || Date().timeIntervalSince1970 - (weather?.at ?? 0) > 600 { await readWeather() }
        return weather?.city == Self.city ? weather : nil
    }
    static func forecast(_ c: City) async -> Weather? {
        guard let u = Weather.url(c), case .ok(let data) = await get(u) else { return nil }
        return Weather.read(data, city: c, now: Date().timeIntervalSince1970)
    }

    enum Place { case found(City), unknown, offline }
    static func find(_ name: String) async -> Place {
        if let c = City.known(name) { return .found(c) }
        guard let u = City.searchURL(name) else { return .unknown }
        guard case .ok(let data) = await get(u) else { return .offline }
        return City.found(data).map { .found($0) } ?? .unknown
    }

    /// nil: no paper could be read and nothing is kept for this choice. No items: they were read, and have nothing on it.
    func readNews() async -> News? {
        let now = Date().timeIntervalSince1970, from = Self.choice
        if let n = news, n.from == from, now - n.at < Self.newsKeeps { return n }
        let jobs = from.jobs, names = Dictionary(from.sources.map { ($0.id, $0.name) }) { a, _ in a }
        let feeds = await withTaskGroup(of: (String, [Headline]?).self) { g in
            for u in Set(jobs.map(\.url)) {
                g.addTask { if let a = URL(string: u), case .ok(let d) = await Self.get(a) { return (u, FeedReader.read(d)) } else { return (u, nil) } }
            }
            var out: [String: [Headline]] = [:]
            for await (u, items) in g { if let items { out[u] = items } }
            return out
        }
        // Google names the paper of each story itself.
        let got = jobs.compactMap { j in feeds[j.url].map { (job: j, items: $0.map { h in var h = h; if h.source.isEmpty { h.source = names[j.source] ?? "" }; return h }) } }
        if got.isEmpty, !jobs.isEmpty { return news.flatMap { $0.from == from ? $0 : nil } }
        let bad = Set(jobs.map(\.source)).subtracting(got.map(\.job.source))
        news = News(at: now, items: from.put(got, now: now, most: NewsChoice.most), failed: bad, from: from)
        return news
    }

    enum Paper { case ok(NewsSource), full, notFeed, offline }
    /// Reads the feed once before it is kept, as `add` does.
    static func paper(_ link: String) async -> Paper {
        guard let s = NewsSource.own(link), let u = URL(string: s.home) else { return .notFeed }
        if ownPapers.contains(s.id) { return .ok(s) }
        guard ownPapers.count < NewsSource.mostOwn else { return .full }
        switch await get(u) {
        case .offline: return .offline
        case .refused: return .notFeed
        case .ok(let d): guard FeedReader.read(d) != nil else { return .notFeed }
        }
        if !ownPapers.contains(s.id) { ownPapers.append(s.id) }
        return .ok(s)
    }

    /// The latest of a few papers, with their pictures: Google News, asked about a word, gives none. Read once for all words.
    private var pool: (at: Double, from: [String], items: [Headline])?
    private func fromPapers(_ now: Double) async -> [Headline] {
        let papers = NewsSource.forPictures(Self.choice.sources), ids = papers.map(\.id)
        if let p = pool, p.from == ids, now - p.at < Self.newsKeeps { return p.items }
        let items = await withTaskGroup(of: (Int, [Headline]).self) { g in
            for (i, s) in papers.enumerated() {
                g.addTask {
                    guard let u = URL(string: s.home), case .ok(let d) = await Self.get(u) else { return (i, []) }
                    return (i, (FeedReader.read(d) ?? []).map { h in var h = h; if h.source.isEmpty { h.source = s.name }; return h })
                }
            }
            var out: [Int: [Headline]] = [:]
            for await (i, l) in g { out[i] = l }
            return papers.indices.flatMap { out[$0] ?? [] }
        }
        if !items.isEmpty { pool = (now, ids, items) }
        return items
    }

    /// Reads what is due, a few at a time.
    func readFollows() async {
        guard !busyFollow else { return }
        busyFollow = true
        defer { busyFollow = false }
        let now = Date().timeIntervalSince1970
        var failed = false, lost = false
        for f in follows where now - (f.readAt ?? 0) >= Self.followEvery {
            guard Self.isOn(.follow) else { return }
            guard let u = URL(string: f.url) else { failed = true; continue }
            let got = await Self.get(u)
            guard case .ok(let data) = got, var items = FeedReader.read(data) else { failed = true; if case .offline = got { lost = true }; continue }
            if f.kind == .word { items = Follow.joined(items, papers: await fromPapers(now), word: f.name, now: now) }
            if let i = follows.firstIndex(where: { $0.url == f.url }) { follows[i].take(items, now: now) }
        }
        followLost = lost
        if failed { followNext = now + Self.retry }
    }

    enum Added { case ok(Follow), already(String), full, notFeed, offline, empty }
    /// Reads it once before it is kept, so a link that is no feed is said right away.
    func add(_ typed: String) async -> Added {
        let now = Date().timeIntervalSince1970
        guard var f = Follow.target(typed, now: now) else { return .empty }
        if follows.contains(where: { $0.url == f.url }) { return .already(f.name) }
        guard follows.count < Follow.most else { return .full }
        var got = await Self.get(URL(string: f.url)!)
        // "AC/DC" looks like a GitHub project and is none: then it is words.
        if case .refused = got, f.kind == .repo, !typed.lowercased().contains("github.com"), let w = Follow.word(typed, now: now) { f = w; got = await Self.get(URL(string: f.url)!) }
        switch got {
        case .offline: return .offline
        case .refused: return .notFeed
        case .ok(let data):
            guard var items = FeedReader.read(data) else { return .notFeed }
            if f.kind == .word { items = Follow.joined(items, papers: await fromPapers(now), word: f.name, now: now) }
            f.take(items, now: now)
        }
        if follows.contains(where: { $0.url == f.url }) { return .already(f.name) }
        guard follows.count < Follow.most else { return .full }
        follows.append(f)
        return .ok(f)
    }
    /// The name of what was dropped, matched without marks or case.
    func drop(_ name: String) -> String? {
        Follow.named(name, in: follows).map { follows.remove(at: $0).name }
    }
    /// Takes one out and says where it stood, so it can be put back.
    func remove(_ url: String) -> (follow: Follow, at: Int)? {
        follows.firstIndex { $0.url == url }.map { (follows.remove(at: $0), $0) }
    }
    func restore(_ f: Follow, at i: Int) {
        guard !follows.contains(where: { $0.url == f.url }), follows.count < Follow.most else { return }
        follows.insert(f, at: min(i, follows.count))
    }
    /// Seen: all of them, or only the one with this address.
    func looked(_ url: String? = nil) { for i in follows.indices where !follows[i].fresh.isEmpty && (url == nil || follows[i].url == url) { follows[i].fresh = [] } }

    // MARK: The network

    enum Got: Sendable { case ok(Data), refused, offline }
    nonisolated static let mostPicture = 1_500_000
    private nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 20
        c.httpCookieStorage = nil; c.urlCache = nil
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) FeedReader"]   // nothing about the person or the app
        return URLSession(configuration: c)
    }()
    /// Stops reading past the size a feed can have. `picture`: a smaller limit, WebP welcome (some papers send a tenth of the
    /// size then), and nothing at all in macOS's Low Data Mode.
    nonisolated static func get(_ u: URL, picture: Bool = false) async -> Got {
        guard u.scheme == "https" else { return .refused }
        let most = picture ? mostPicture : FeedReader.mostBytes
        var q = URLRequest(url: u)
        if picture { q.setValue("image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept"); q.allowsConstrainedNetworkAccess = false }
        do {
            let (bytes, r) = try await session.bytes(for: q)
            if r.expectedContentLength > Int64(most) { bytes.task.cancel(); return .refused }
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { bytes.task.cancel(); return ((r as? HTTPURLResponse)?.statusCode ?? 500) >= 500 ? .offline : .refused }
            var data = Data(); data.reserveCapacity(65_536)
            for try await b in bytes { data.append(b); if data.count > most { bytes.task.cancel(); return .refused } }
            return .ok(data)
        } catch { return .offline }
    }
}
