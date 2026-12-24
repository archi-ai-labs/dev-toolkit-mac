import Foundation

// The world outside the Mac: weather, news and what you follow. Free sources, no key, no account. Every part is off until
// switched on. Pure: reads what was fetched (BuddyFetch.swift does the fetching). Tested in Tests/Buddy.

enum OutsidePart: String, CaseIterable {
    case weather, news, follow
    var name: String {
        switch self {
        case .weather: L("Weather", "Thời tiết")
        case .news: L("News", "Tin tức")
        case .follow: L("Following", "Theo dõi")
        }
    }
    var icon: String {
        switch self { case .weather: "cloud.sun"; case .news: "newspaper"; case .follow: "dot.radiowaves.left.and.right" }
    }
    /// Who learns what while it is on. Said before it is switched on.
    var told: String {
        switch self {
        case .weather: L("While on, Open-Meteo gets your city's coordinates.", "Khi bật, Open-Meteo biết toạ độ thành phố của bạn.")
        case .news: L("Read from the papers' own sites when you look: they see which topics you read. Google News gets the topics you type.", "Đọc từ trang của các báo khi bạn xem: báo biết máy bạn đọc mục nào. Google News biết chủ đề bạn tự gõ.")
        case .follow: L("While on, Google News gets the words you follow. Links and the papers' pictures are read from their own sites.", "Khi bật, Google News biết từ bạn theo dõi. Link và ảnh của các báo thì đọc thẳng từ trang của họ.")
        }
    }
    /// Where the Brief tab opens: the list under the weather strip, and whether the strip is open. The weather has a screen
    /// of its own only while it is off, for its switch. `was`: the list seen last.
    static func place(_ asked: OutsidePart?, was: OutsidePart, on: Set<OutsidePart>) -> (part: OutsidePart, sky: Bool) {
        if asked == .weather, !on.contains(.weather) { return (.weather, false) }
        let lists = [OutsidePart.news, .follow]
        let list = lists.first { $0 == asked } ?? lists.first { $0 == was && on.contains($0) } ?? lists.first(where: on.contains) ?? .news
        return (list, asked == .weather || on == [.weather])
    }
}

// MARK: Weather

struct City: Codable, Equatable {
    var name: String, lat: Double, lon: Double

    static let vietnam = [
        City(name: "Hà Nội", lat: 21.03, lon: 105.85), City(name: "TP.HCM", lat: 10.82, lon: 106.63), City(name: "Đà Nẵng", lat: 16.07, lon: 108.22),
        City(name: "Hải Phòng", lat: 20.86, lon: 106.68), City(name: "Cần Thơ", lat: 10.03, lon: 105.78), City(name: "Huế", lat: 16.47, lon: 107.6),
        City(name: "Nha Trang", lat: 12.24, lon: 109.19), City(name: "Đà Lạt", lat: 11.94, lon: 108.44),
    ]
    /// The city a time zone is named after, from macOS's own table (/usr/share/zoneinfo/zone.tab): a guess that needs no
    /// permission, right for the zone's main city only.
    static func guess(zone: String, table: String) -> City? {
        if ["Asia/Ho_Chi_Minh", "Asia/Saigon"].contains(zone) { return vietnam[1] }
        for line in table.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "\t")
            guard f.count >= 3, f[2] == zone, let (lat, lon) = degrees(String(f[1])) else { continue }
            return City(name: (zone.split(separator: "/").last.map(String.init) ?? zone).replacingOccurrences(of: "_", with: " "), lat: lat, lon: lon)
        }
        return nil
    }
    /// "+1045+10640" or "+404251-0740023": degrees and minutes, maybe seconds.
    static func degrees(_ s: String) -> (Double, Double)? {
        guard let m = s.wholeMatch(of: #/([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?/#) else { return nil }
        func d(_ sign: Substring, _ a: Substring, _ b: Substring, _ c: Substring?) -> Double {
            (sign == "-" ? -1 : 1) * ((Double(a) ?? 0) + (Double(b) ?? 0) / 60 + (c.flatMap { Double($0) } ?? 0) / 3600)
        }
        return (d(m.1, m.2, m.3, m.4), d(m.5, m.6, m.7, m.8))
    }
    /// A city of the short list, typed with or without marks.
    static func known(_ text: String) -> City? {
        let w = Fold.words(text)
        if [["sai", "gon"], ["ho", "chi", "minh"], ["tp", "ho", "chi", "minh"], ["hcm"], ["saigon"]].contains(w) { return vietnam[1] }
        return vietnam.first { Fold.words($0.name) == w }
    }
    static func searchURL(_ name: String) -> URL? {
        var u = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        u?.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1"), .init(name: "language", value: Lang.current == .vi ? "vi" : "en"), .init(name: "format", value: "json")]
        return u?.url
    }
    static func found(_ data: Data) -> City? {
        struct Answer: Decodable { struct Place: Decodable { var name: String, latitude: Double, longitude: Double }; var results: [Place]? }
        guard let p = (try? JSONDecoder().decode(Answer.self, from: data))?.results?.first else { return nil }
        return City(name: Headline.clean(p.name, 40), lat: p.latitude, lon: p.longitude)
    }
}

struct Weather: Codable, Equatable {
    struct Day: Codable, Equatable { var code: Int, high: Double, low: Double, rain: Int? }
    struct Hour: Codable, Equatable { var at: Double, rain: Int }
    var city: City, temp: Double, code: Int, daylight: Bool
    var today: Day, tomorrow: Day?, hours: [Hour]
    /// The day after tomorrow. nil too in a forecast kept by an older version.
    var later: Day? = nil
    /// When it was read, seconds since 1970, and the place's distance from UTC.
    var at: Double, offset: Int

    static func url(_ c: City) -> URL? {
        var u = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        u?.queryItems = [("latitude", String(format: "%.2f", c.lat)), ("longitude", String(format: "%.2f", c.lon)), ("current", "temperature_2m,weather_code,is_day"),
                         ("hourly", "precipitation_probability"), ("daily", "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
                         ("timezone", "auto"), ("timeformat", "unixtime"), ("forecast_days", "3")].map { URLQueryItem(name: $0.0, value: $0.1) }
        return u?.url
    }

    static func read(_ data: Data, city: City, now: Double) -> Weather? {
        struct Answer: Decodable {
            struct Current: Decodable { var temperature_2m: Double, weather_code: Int, is_day: Int? }
            struct Hourly: Decodable { var time: [Double], precipitation_probability: [Double?] }
            struct Daily: Decodable { var weather_code: [Int?], temperature_2m_max: [Double?], temperature_2m_min: [Double?], precipitation_probability_max: [Double?] }
            var utc_offset_seconds: Int?, current: Current, hourly: Hourly?, daily: Daily
        }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        func at<T>(_ list: [T?], _ i: Int) -> T? { list.indices.contains(i) ? list[i] : nil }
        func day(_ i: Int) -> Day? {
            guard let c = at(a.daily.weather_code, i), let h = at(a.daily.temperature_2m_max, i), let l = at(a.daily.temperature_2m_min, i) else { return nil }
            return Day(code: c, high: h, low: l, rain: at(a.daily.precipitation_probability_max, i).map { Int($0.rounded()) })
        }
        guard let today = day(0) else { return nil }
        let hours = a.hourly.map { h in zip(h.time, h.precipitation_probability).compactMap { t, p in p.map { Hour(at: t, rain: Int($0.rounded())) } } } ?? []
        return Weather(city: city, temp: a.current.temperature_2m, code: a.current.weather_code, daylight: a.current.is_day != 0, today: today, tomorrow: day(1), hours: hours,
                       later: day(2), at: now, offset: a.utc_offset_seconds ?? 0)
    }

    static let likely = 60, stale = 7200.0
    var raining: Bool { (51...67).contains(code) || (80...82).contains(code) || code >= 95 }
    /// The first hour within the next four when rain is likely; nil when it already rains.
    func rainSoon(_ now: Double) -> Hour? { raining ? nil : hours.first { $0.at > now - 1800 && $0.at <= now + 4 * 3600 && $0.rain >= Self.likely } }
    func old(_ now: Double) -> Bool { now - at > Self.stale }
    /// The hour on the clock there.
    func clock(_ t: Double) -> Int { ((Int(t) + offset) / 3600 % 24 + 24) % 24 }

    // MARK: At a glance (BuddyBriefView.swift)

    var snowing: Bool { (71...77).contains(code) || (85...86).contains(code) }
    private func day(_ t: Double) -> Int { Int((t + Double(offset)) / 86400) }
    /// The one thing worth knowing about the sky, in a few words.
    func line(_ now: Double) -> String {
        if raining { return L("Raining now", "Đang mưa") }
        if snowing { return L("Snowing now", "Đang có tuyết") }
        guard let r = hours.first(where: { $0.at > now - 1800 && $0.at < now + 18 * 3600 && $0.rain >= Self.likely }) else { return L("Rain unlikely", "Ít khả năng mưa") }
        let h = clock(r.at)
        return day(r.at) > day(now) ? L("Rain at \(h):00 tomorrow", "Mai mưa lúc \(h) giờ") : L("Rain at \(h):00", "Mưa lúc \(h) giờ")
    }
    /// The two days after the reading's own, by name: a reading from yesterday never calls today "tomorrow".
    func days(_ now: Double, short: Bool = false) -> [(name: String, day: Day)] {
        [tomorrow, later].enumerated().compactMap { i, d in
            d.map { (short && i == 0 && day(at) == day(now) && Lang.current == .vi ? "Mai" : Self.weekday(day(at) + i + 1, short: short), $0) }
        }
    }
    /// `n`: days since 1 January 1970, a Thursday.
    private static func weekday(_ n: Int, short: Bool) -> String {
        let i = (n + 4) % 7
        if short { return [L("Sun", "CN"), L("Mon", "Th 2"), L("Tue", "Th 3"), L("Wed", "Th 4"), L("Thu", "Th 5"), L("Fri", "Th 6"), L("Sat", "Th 7")][i] }
        return [L("Sunday", "Chủ Nhật"), L("Monday", "Thứ Hai"), L("Tuesday", "Thứ Ba"), L("Wednesday", "Thứ Tư"), L("Thursday", "Thứ Năm"), L("Friday", "Thứ Sáu"), L("Saturday", "Thứ Bảy")][i]
    }
    /// The next eight hours, for the hill of rain. Empty when there is too little left, or no rain worth drawing.
    func hill(_ now: Double) -> [Hour] {
        let next = Array(hours.filter { $0.at > now - 3600 }.prefix(8))
        return next.count >= 4 && next.contains { $0.rain >= 20 } ? next : []
    }

    static func degrees(_ v: Double) -> String { let n = Int(v.rounded()); return "\(n)°" }
    var icon: String { Self.icon(code, daylight: daylight) }

    /// The WMO weather codes Open-Meteo answers with.
    static func icon(_ code: Int, daylight: Bool = true) -> String {
        switch code {
        case 0: daylight ? "sun.max" : "moon.stars"
        case 1, 2: daylight ? "cloud.sun" : "cloud.moon"
        case 45, 48: "cloud.fog"
        case 51...57: "cloud.drizzle"
        case 61...67, 80...82: "cloud.rain"
        case 71...77, 85, 86: "cloud.snow"
        case 95...: "cloud.bolt.rain"
        default: "cloud"
        }
    }
    static func words(_ code: Int) -> String {
        switch code {
        case 0: L("Clear", "Trời quang")
        case 1, 2: L("Some clouds", "Ít mây")
        case 45, 48: L("Fog", "Sương mù")
        case 51...57: L("Drizzle", "Mưa phùn")
        case 61...67: L("Rain", "Mưa")
        case 71...77, 85, 86: L("Snow", "Tuyết")
        case 80...82: L("Showers", "Mưa rào")
        case 95...: L("Thunderstorm", "Mưa dông")
        default: L("Cloudy", "Nhiều mây")
        }
    }

    /// The answer in the chat: what to know first, the numbers as cards, tomorrow as a row.
    /// `ahead`: tomorrow was asked about, so tomorrow is what it says.
    func answer(_ now: Double, ahead: Bool = false) -> (text: String, facts: [MacFact], card: AnswerCard?) {
        let say: String
        if old(now) { say = L("\(city.name): this is what I last read. I can't reach the forecast now.", "\(city.name): đây là số đọc lần trước, giờ mình chưa kết nối được để cập nhật.") }
        else if ahead, let t = tomorrow {
            say = L("\(city.name) tomorrow: \(Self.words(t.code).lowercased()), \(Self.degrees(t.low)) to \(Self.degrees(t.high))", "\(city.name) ngày mai: \(Self.words(t.code).lowercased()), từ \(Self.degrees(t.low)) tới \(Self.degrees(t.high))")
                + (t.rain ?? 0 >= Self.likely ? L(". Take an umbrella.", ". Nhớ mang ô nhé.") : ".")
        }
        else if raining { say = L("\(city.name): it is raining now.", "\(city.name): trời đang mưa.") }
        else if let r = rainSoon(now) { say = L("\(city.name): rain is likely around \(clock(r.at)):00. Take an umbrella.", "\(city.name): khoảng \(clock(r.at)) giờ dễ có mưa, mang ô nhé.") }
        else if let r = hours.first(where: { $0.at > now && $0.rain >= Self.likely && $0.at < now + 18 * 3600 }) { say = L("\(city.name): dry for now, rain is likely around \(clock(r.at)):00.", "\(city.name): giờ chưa mưa, khoảng \(clock(r.at)) giờ dễ có mưa.") }
        else { say = L("\(city.name): no rain expected soon.", "\(city.name): sắp tới ít khả năng mưa.") }
        var facts = [MacFact(value: Self.degrees(temp), label: Self.words(code)),
                     MacFact(value: "\(Self.degrees(today.high)) / \(Self.degrees(today.low))", label: L("High / low today", "Cao / thấp hôm nay"))]
        if let r = today.rain { facts.append(MacFact(value: "\(r)%", label: L("Chance of rain", "Khả năng mưa"), share: Double(r) / 100)) }
        let card = tomorrow.map { t in
            AnswerCard(rows: [.init(icon: Self.icon(t.code), title: L("Tomorrow", "Ngày mai"),
                                    detail: Self.words(t.code) + (t.rain.map { L(" · rain \($0)%", " · mưa \($0)%") } ?? ""), value: "\(Self.degrees(t.high)) / \(Self.degrees(t.low))")])
        }
        return (say, facts, card)
    }
}

// MARK: Headlines

/// One title from a feed. Written by strangers: shown as plain text, never sent to the AI.
struct Headline: Codable, Equatable {
    var id: String, title: String, link: String, source: String, at: Double?
    /// The address of its picture, when the feed gives one.
    var image: String? = nil
    /// The paper's own site, when the feed names it: Google News does.
    var site: String? = nil

    private static let latin: [String: String] = {
        let names = "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml"
        var out = Dictionary(uniqueKeysWithValues: names.split(separator: " ").enumerated().map { (String($1), String(UnicodeScalar(UInt8(160 + $0)))) })
        for (n, c) in [("ndash", "–"), ("mdash", "—"), ("lsquo", "‘"), ("rsquo", "’"), ("ldquo", "“"), ("rdquo", "”"), ("hellip", "…"), ("bull", "•"), ("euro", "€"), ("trade", "™")] { out[n] = c }
        return out
    }()
    /// One line of plain text: entities decoded, tags and invisible characters gone.
    static func clean(_ s: String, _ most: Int = 200) -> String {
        var t = s
        for (a, b) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&nbsp;", " ")] { t = t.replacingOccurrences(of: a, with: b) }
        // Some papers write "qu&acirc;n" for "quân".
        t = t.replacing(#/&([A-Za-z]{2,8}\d{0,2});/#) { m in latin[String(m.1)] ?? String(m.0) }
        t = t.replacing(#/&#(x[0-9a-fA-F]{1,6}|\d{1,7});/#) { m in
            let n = m.1.hasPrefix("x") ? UInt32(m.1.dropFirst(), radix: 16) : UInt32(m.1)
            return n.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
        t = t.replacingOccurrences(of: "&amp;", with: "&").replacing(#/<\/?[a-zA-Z][^>]{0,300}>/#, with: "")
        t = String(String.UnicodeScalarView(t.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : $0 }.filter { $0.properties.generalCategory != .format || $0.value == 0x200D }))
        t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.count > most ? String(t.prefix(most - 1)) + "…" : t
    }
    /// Only web addresses are ever opened.
    static func web(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), let k = u.scheme?.lowercased(), k == "https" || k == "http", u.host?.isEmpty == false, u.user == nil else { return nil }
        return u
    }

    /// A picture's address, always over https.
    static func picture(_ s: String) -> String? {
        guard var c = web(clean(s, 1000).replacingOccurrences(of: " ", with: "%20")).flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else { return nil }
        c.scheme = "https"
        return c.url?.absoluteString
    }
    /// Two titles that are the same story have the same key.
    var key: String { Fold.words(title).joined(separator: " ") }

    static func date(_ s: String) -> Double? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // Thanh Niên writes the year as "26", VTV the zone as "+07".
        t.replace(#/^(\w{3}, \d{1,2} \w{3}) (\d\d) (\d\d:)/#) { "\($0.1) 20\($0.2) \($0.3)" }
        t.replace(#/ ([+-]\d\d)$/#) { " \($0.1)00" }
        if t.isEmpty { return nil }
        if t.contains("T"), let d = (try? Date(t, strategy: .iso8601)) ?? (try? Date(t, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) { return d.timeIntervalSince1970 }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        // Tuổi Trẻ writes "12/22/2026 10:29:00 PM", in Vietnam's time.
        f.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
        for p in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z", "M/d/yyyy h:mm:ss a"] {
            f.dateFormat = p
            if let d = f.date(from: t) { return d.timeIntervalSince1970 }
        }
        return nil
    }
    /// "12 phút trước".
    static func ago(_ t: Double, _ now: Double) -> String { now - t < 60 ? age(t, now) : L("\(age(t, now)) ago", "\(age(t, now)) trước") }
    /// "12 phút".
    static func age(_ t: Double, _ now: Double) -> String {
        let m = Int(max(0, now - t) / 60)
        if m < 1 { return L("just now", "vừa xong") }
        if m < 60 { return L("\(m) min", "\(m) phút") }
        if m < 1440 { return L("\(m / 60) h", "\(m / 60) giờ") }
        return L("\(m / 1440) d", "\(m / 1440) ngày")
    }
    /// The quiet line over a title: "VnExpress · 8 phút".
    func from(_ now: Double, about: String? = nil) -> String {
        [about ?? (source.isEmpty ? nil : source), at.map { Self.age($0, now) }].compactMap { $0 }.joined(separator: " · ")
    }
    func row(_ now: Double, fresh: Bool = false, about: String? = nil) -> AnswerCard.Row {
        AnswerCard.Row(icon: fresh ? "sparkle" : "newspaper", title: title, detail: [about, source.isEmpty ? nil : source, at.map { Self.ago($0, now) }].compactMap { $0 }.joined(separator: " · "),
                       value: fresh ? L("New", "Mới") : "", open: link)
    }
}

/// The sizes a picture is drawn in, in dots, and where to ask for just that. Measured on 2026-12-24: a small one is 5 to 35 KB
/// this way, the feed's own address up to 1.7 MB.
enum PictureSize: Int {
    case small = 160, large = 720
    private var box: (w: Int, h: Int) { self == .small ? (160, 120) : (720, 296) }
    /// The papers whose picture server cuts to any size asked for: /zoom/WIDTH_HEIGHT/.
    private static let zooms = ["tuoitre.vn", "thanhnien.vn", "vtv.vn", "mediacdn.vn", "cafefcdn.com", "cafebizcdn.vn", "kenh14cdn.com"]

    /// The addresses to try, best first. The feed's own is always the last. Others (VnExpress, Dân trí, VnEconomy) sign
    /// their addresses, and another size is refused.
    func tries(_ url: String) -> [String] {
        guard var c = URLComponents(string: url), let host = c.host else { return [url] }
        var sized: String?
        if Self.zooms.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
            let p = c.percentEncodedPath.replacing(#/^\/(?:thumb_w\/\d+|zoom\/\d+_\d+)\/(?=[0-9a-f]{10,}\/)/#) { _ in "/zoom/\(box.w)_\(box.h)/" }
            if p != c.percentEncodedPath { c.percentEncodedPath = p; sized = c.string }
        } else if host == "ichef.bbci.co.uk" {
            let p = c.percentEncodedPath.replacing(#/^(\/(?:ace|news)\/(?:[a-z]+\/)?)\d{3,4}\//#) { "\($0.1)\(self == .small ? 240 : 640)/" }
            if p != c.percentEncodedPath { c.percentEncodedPath = p; sized = c.string }
        } else if host == "platform.theverge.com" {
            c.queryItems = (c.queryItems ?? []).filter { $0.name != "w" } + [URLQueryItem(name: "w", value: "\(box.w)")]
            sized = c.string
        }
        return sized.map { [$0, url] } ?? [url]
    }
}

/// RSS 2.0 and Atom, with macOS's own XML reader. nil: not a feed at all.
final class FeedReader: NSObject, XMLParserDelegate {
    static let mostBytes = 3_000_000, mostItems = 120

    static func read(_ data: Data, source: String = "") -> [Headline]? {
        // No feed needs its own entities, and they can be made to grow without end.
        guard data.count <= mostBytes, data.range(of: Data("<!ENTITY".utf8)) == nil else { return nil }
        let r = FeedReader(), p = XMLParser(data: data)
        r.source = source; p.delegate = r; p.shouldResolveExternalEntities = false
        p.parse()
        return r.isFeed ? r.items : nil
    }

    private var source = "", isFeed = false, items: [Headline] = [], path: [String] = [], text = ""
    private var title = "", link = "", id = "", when = "", from = "", image = "", site = "", wide = -1

    func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        if path.isEmpty { isFeed = ["rss", "feed", "rdf:RDF"].contains(name) }
        path.append(name); text = ""
        if name == "item" || name == "entry" { title = ""; link = ""; id = ""; when = ""; from = ""; image = ""; site = ""; wide = -1 }
        if name == "source", inItem, let u = a["url"] { site = u }
        // Pictures: RSS's own enclosure, or Media RSS in several widths, the widest taken.
        if inItem, let u = a["url"], name == "media:thumbnail" || (name == "enclosure" || name == "media:content") && (a["type"]?.hasPrefix("image") ?? (name == "media:content" && a["medium"] ?? "image" == "image")) {
            let w = Int(a["width"] ?? "") ?? 0
            if w > wide { wide = w; image = u }
        }
        // Atom: <link rel="alternate" href="…"/>
        if name == "link", parent == "entry", let h = a["href"], a["rel"] ?? "alternate" == "alternate" { link = h }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if text.utf8.count < 4000 { text += s } }
    func parser(_ p: XMLParser, foundCDATA d: Data) { if text.utf8.count < 4000 { text += String(decoding: d.prefix(4000), as: UTF8.self) } }
    func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if parent == "item" || parent == "entry" {
            switch name {
            case "title": title = text
            case "link": if link.isEmpty { link = text }
            case "guid", "id": id = text
            case "pubDate", "published", "dc:date": when = text
            case "updated": if when.isEmpty { when = text }
            case "source": from = text
            // Else the first picture in the text.
            case "description", "summary", "content", "content:encoded": if image.isEmpty, let m = text.firstMatch(of: #/<img[^>]{0,400}?src=["']([^"']+)["']/#) { image = String(m.1) }
            default: break
            }
        }
        if name == "item" || name == "entry" { finish(); if items.count >= Self.mostItems { p.abortParsing() } }
        if !path.isEmpty { path.removeLast() }
        text = ""
    }
    private var inItem: Bool { path.contains("item") || path.contains("entry") }
    private var parent: String { path.count >= 2 ? path[path.count - 2] : "" }

    private func finish() {
        guard let url = Headline.web(link) else { return }
        var t = Headline.clean(title), s = Headline.clean(from, 60)
        // Google News puts the paper after the title: "… - Tuổi Trẻ".
        if !s.isEmpty, t.hasSuffix(" - " + s) { t = String(t.dropLast(s.count + 3)) }
        guard !t.isEmpty else { return }
        if s.isEmpty { s = source }
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines)
        items.append(Headline(id: String((key.isEmpty ? url.absoluteString : key).prefix(400)), title: t, link: url.absoluteString, source: s, at: Headline.date(when), image: Headline.picture(image),
                              site: Headline.web(site)?.host?.lowercased()))
    }
}

// MARK: Following

/// A word in the news, a feed, or the releases of a GitHub project: only what is new since last time is spoken of.
struct Follow: Codable, Equatable {
    enum Kind: String, Codable { case word, feed, repo }
    var kind: Kind, name: String, url: String
    /// Added at; read at, nil until the first time.
    var since: Double, readAt: Double? = nil
    var seen: [String] = [], latest: [Headline] = []
    /// Not looked at yet: ids of new ones.
    var fresh: [String] = []
    static let most = 12, kept = 10

    /// What to follow for what was typed; nil when there is nothing in it.
    static func target(_ typed: String, now: Double) -> Follow? {
        let t = typed.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\"“”"))
        guard !t.isEmpty else { return nil }
        if let m = t.wholeMatch(of: #/(?:(?:https?:\/\/)?(?:www\.)?github\.com\/)?([A-Za-z0-9][A-Za-z0-9-]{0,38})\/([A-Za-z0-9._-]{1,100})(?:\/(?:releases|tags).*|\/)?/#) {
            let repo = m.2.hasSuffix(".git") ? String(m.2.dropLast(4)) : String(m.2)
            return Follow(kind: .repo, name: "\(m.1)/\(repo)", url: "https://github.com/\(m.1)/\(repo)/releases.atom", since: now)
        }
        if t.contains("://") {
            guard var c = Headline.web(t).flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else { return nil }
            c.scheme = "https"
            return c.url.map { Follow(kind: .feed, name: Headline.clean((c.host ?? "").replacingOccurrences(of: "www.", with: "") + (c.path == "/" ? "" : c.path), 60), url: $0.absoluteString, since: now) }
        }
        return word(t, now: now)
    }
    static func word(_ t: String, now: Double) -> Follow? {
        let w = Headline.clean(t, 60)
        guard w.contains(where: { $0.isLetter || $0.isNumber }), let q = (w + " when:1d").addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return Follow(kind: .word, name: w, url: "https://news.google.com/rss/search?q=\(q)&" + NewsSource.edition, since: now)
    }

    /// Takes in a reading. The first one is only taken note of. Later, new means not seen before and written since the last
    /// reading (six hours of grace: papers show up late), so an old story that floats up is not news.
    mutating func take(_ read: [Headline], now: Double) {
        let items = settled(read)
        let known = Set(seen)
        if let last = readAt {
            let from = max(since, last - 6 * 3600)
            let new = items.filter { !known.contains($0.id) && ($0.at ?? now) >= from }
            fresh = Array((new.map(\.id) + fresh.filter { f in !new.contains { $0.id == f } }).prefix(50))
        }
        let ids = items.map(\.id), now_ = Set(ids)
        seen = Array((ids + seen.filter { !now_.contains($0) }).prefix(400))
        let old = latest.filter { !now_.contains($0.id) }
        latest = Self.keep((items + old).enumerated().sorted { ($0.element.at ?? 0, -$0.offset) > ($1.element.at ?? 0, -$1.offset) }.map(\.element), now: now)
        fresh = fresh.filter { f in latest.contains { $0.id == f } }
        readAt = now
    }

    /// What was read, made to fit what is kept. The pictures in release notes are badges and faces: left out. The same story about
    /// a word may come under two ids, from Google and from the paper: it stays the one already known, with the picture it had.
    private func settled(_ read: [Headline]) -> [Headline] {
        if kind == .repo { return read.map { var h = $0; h.image = nil; return h } }
        guard kind == .word else { return read }
        let had = Dictionary(latest.map { ($0.key, $0) }) { a, _ in a }
        var ids = Set<String>()
        return read.map { h in
            guard let old = had[h.key] else { return h }
            var h = h
            h.id = old.id
            if h.image == nil, old.image != nil { h.image = old.image; h.link = old.link }
            return h
        }.filter { ids.insert($0.id).inserted }
    }
    /// The newest, with room for a few that have a picture: Google News gives none, and fills the list within the hour.
    private static func keep(_ sorted: [Headline], now: Double) -> [Headline] {
        var out = Array(sorted.prefix(kept))
        for h in sorted.dropFirst(kept) where h.image != nil && now - (h.at ?? 0) < NewsChoice.fresh {
            guard out.count(where: { $0.image != nil }) < pictured, let i = out.lastIndex(where: { $0.image == nil }) else { break }
            out.remove(at: i); out.append(h)
        }
        return out
    }
    static let pictured = 3

    /// Google's answer about a word, with what the papers' own feeds have: a picture and a straight link for the same story, and
    /// their stories of the last day with the word in the title. The word itself never leaves for the papers.
    static func joined(_ google: [Headline], papers: [Headline], word: String, now: Double) -> [Headline] {
        let pool = Dictionary(papers.filter { $0.image != nil }.map { ($0.key, $0) }) { a, _ in a }
        var used = Set<String>()
        let out = google.map { h in
            guard let p = pool[h.key] else { return h }
            used.insert(h.key)
            var h = h
            h.image = p.image; h.link = p.link
            return h
        }
        return out + papers.filter { $0.image != nil && now - ($0.at ?? 0) < 86400 && NewsChoice.has($0.title, word) && used.insert($0.key).inserted }
    }

    /// The pictures that can stand for all of it: of something new first.
    var pictures: [String] { (latest.filter { fresh.contains($0.id) } + latest.filter { !fresh.contains($0.id) }).compactMap(\.image) }
    /// What its page shows: four, or everything that is new, and two more that have a picture.
    func shown(_ new: Set<String>) -> [Headline] {
        let n = max(4, latest.lastIndex { new.contains($0.id) }.map { $0 + 1 } ?? 0)
        return Array(latest.prefix(n)) + latest.dropFirst(n).filter { $0.image != nil }.prefix(2)
    }

    /// The one meant by a name (or its address), with or without marks.
    static func named(_ name: String, in all: [Follow]) -> Int? {
        let w = Fold.words(name)
        return all.firstIndex { $0.url == name } ?? (w.isEmpty ? nil : all.firstIndex { Fold.words($0.name) == w })
    }
    /// "3 mới" where the number of unread is shown; nil when there are none.
    static func unread(_ all: [Follow]) -> String? {
        let n = all.reduce(0) { $0 + $1.fresh.count }
        return n > 0 ? L("\(n) new", "\(n) mới") : nil
    }
    /// All of it in one line, for the small panel beside the buddy.
    static func line(_ all: [Follow]) -> String {
        let with = all.filter { !$0.fresh.isEmpty }
        if all.isEmpty { return L("Nothing followed yet", "Chưa theo dõi gì") }
        if with.isEmpty { return L("Nothing new", "Chưa có gì mới") }
        return with.count == 1 ? L("New in \(with[0].name)", "\(with[0].name) có tin mới") : L("New in \(with.count) topics", "\(with.count) mục có tin mới")
    }
    /// The latest title of each, those with something new first.
    static func tops(_ all: [Follow], most: Int) -> [(follow: Follow, top: Headline)] {
        let rows = all.compactMap { f in (f.latest.first { f.fresh.contains($0.id) } ?? f.latest.first).map { (follow: f, top: $0) } }
        return Array(rows.enumerated().sorted { a, b in
            let x = !a.element.follow.fresh.isEmpty, y = !b.element.follow.fresh.isEmpty
            if x != y { return x }
            let s = a.element.top.at ?? 0, t = b.element.top.at ?? 0
            return s != t ? s > t : a.offset < b.offset
        }.map(\.element).prefix(most))
    }
    var icon: String { switch kind { case .repo: "shippingbox"; case .feed: "link"; case .word: "text.magnifyingglass" } }
    /// Offered when asked what to follow: a topic of the day, another, and a project's releases.
    static var examples: [String] { [L("Gold price", "Giá vàng"), L("AI", "Bóng đá"), "ollama/ollama"] }

    /// Everything new, said as one thing; nil when nothing is.
    static func notice(_ all: [Follow]) -> (title: String, detail: String)? {
        let with = all.filter { !$0.fresh.isEmpty }, n = with.reduce(0) { $0 + $1.fresh.count }
        guard let f = with.first, let top = f.latest.first(where: { f.fresh.contains($0.id) }) else { return nil }
        if with.count == 1 {
            let title = f.kind == .repo ? L("\(f.name) has a new release", "\(f.name) có bản mới")
                : n == 1 ? L("New about \(f.name)", "Có bài mới về \(f.name)") : L("\(n) new about \(f.name)", "\(n) bài mới về \(f.name)")
            return (title, top.title)
        }
        return (L("\(n) new in what you follow", "\(n) tin mới ở mục bạn theo dõi"), with.prefix(3).map(\.name).joined(separator: ", ") + (with.count > 3 ? "…" : ""))
    }

    /// The list in the chat: what is new first, then the latest.
    static func card(_ all: [Follow], now: Double) -> AnswerCard {
        let rows = all.flatMap { f in f.latest.map { (h: $0, new: f.fresh.contains($0.id), name: f.name) } }
            .sorted { $0.new != $1.new ? $0.new : ($0.h.at ?? 0) > ($1.h.at ?? 0) }
        var seen = Set<String>()
        let once = rows.filter { seen.insert($0.h.link).inserted }.prefix(8)
        // One alone: its name is already in the words above.
        let one = all.count == 1
        return AnswerCard(rows: once.map { $0.h.row(now, fresh: $0.new, about: one ? nil : $0.name) }, tags: one ? [] : all.map(\.name),
                          note: one || all.isEmpty ? "" : L("To stop one: /follow stop \(all[0].name)", "Bỏ một mục: /follow stop \(all[0].name)"))
    }
}

// MARK: What was asked

/// A question about these, said plainly. The whole message must be about it: anything left over goes to the AI, so
/// "viết app thời tiết" and "theo dõi cổng 3000" never end up here. Marks may be left out.
enum OutsideAsk: Equatable {
    /// The city, when one was named: asked about once, not saved.
    case weather(String?)
    case news, following
    /// Only one of those followed, by its name or address.
    case reading(String)
    /// Asks what to follow; the next message, if it is a plain topic, is the answer.
    case choosing
    case follow(String), unfollow(String)

    static func ahead(_ text: String) -> Bool { let w = Fold.words(text); return w.contains("tomorrow") || zip(w, w.dropFirst()).contains { $0 == "ngay" && $1 == "mai" } }

    private static let filler: Set<String> = ["hom", "nay", "ngay", "mai", "bay", "gio", "hien", "tai", "luc", "nay", "chieu", "toi", "sang", "trua", "dem", "the", "nao", "sao", "ra", "roi", "nhi", "vay", "a",
                                              "khong", "ko", "k", "co", "gi", "la", "cho", "minh", "biet", "xem", "di", "oi", "buddy", "troi", "moi", "nhat", "hot", "nong", "nhe",
                                              "what", "whats", "s", "is", "it", "how", "hows", "like", "today", "tomorrow", "now", "tonight", "outside", "any", "latest", "me", "show", "please", "there", "going", "to", "right"]
    private static let sky = [["du", "bao", "thoi", "tiet"], ["thoi", "tiet"], ["co", "mua"], ["troi", "mua"], ["sap", "mua"], ["mua", "khong"], ["mang", "o", "khong"], ["weather", "forecast"], ["weather"], ["will", "it", "rain"], ["going", "to", "rain"], ["is", "it", "raining"]]
    private static let papers = [["tin", "tuc"], ["co", "tin", "gi"], ["tin", "moi"], ["tin", "nong"], ["tin", "hot"], ["diem", "tin"], ["doc", "bao"], ["headlines"], ["news"]]

    static func read(_ text: String) -> OutsideAsk? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines), w = Fold.words(raw)
        guard !w.isEmpty, w.count <= 14, !raw.contains("\n"), !raw.hasPrefix("/") else { return nil }
        func at(_ list: [[String]]) -> (Int, Int)? {
            for p in list { if w.count >= p.count, let i = (0...(w.count - p.count)).first(where: { Array(w[$0..<($0 + p.count)]) == p }) { return (i, i + p.count) } }
            return nil
        }
        func plain(_ s: ArraySlice<String>) -> Bool { s.allSatisfy(filler.contains) }
        // "theo dõi tin về giá vàng", "bỏ theo dõi giá vàng". Without "tin" it may be a port, a build, anything.
        for (start, stop) in [("bỏ theo dõi ", true), ("bo theo doi ", true), ("unfollow ", true), ("theo dõi tin tức về ", false), ("theo dõi tin về ", false), ("theo doi tin tuc ve ", false), ("theo doi tin ve ", false), ("follow news about ", false)] {
            if raw.lowercased().hasPrefix(start) {
                let rest = String(raw.dropFirst(start.count)).trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
                return rest.isEmpty ? nil : stop ? .unfollow(rest) : .follow(rest)
            }
        }
        if [["dang", "theo", "doi", "gi"], ["dang", "theo", "doi", "nhung", "gi"], ["what", "am", "i", "following"]].contains(w) { return .following }
        // Without marks "mưa" and "mua" (buy) are the same word: with marks, only the rain counts.
        let buys = !Fold.unmarked(raw) && w.contains("mua") && !raw.lowercased().contains("mưa")
        if !buys, let (a, b) = at(sky), plain(w[..<a]) {
            let rest = w[b...]
            if plain(rest) { return .weather(nil) }
            // Letters as typed, for the name of a place: "thời tiết ở Đà Lạt ngày mai".
            let typed = raw.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            guard typed.count == w.count else { return nil }
            let near = Set(["o", "tai", "in", "at"]).contains(w[b])
            var place = Array(typed[(near ? b + 1 : b)...])
            while let l = place.last, City.known(place.joined(separator: " ")) == nil, filler.contains(Fold.plain(l)) { place.removeLast() }
            let name = place.joined(separator: " ")
            if City.known(name) != nil || near && (1...4).contains(place.count) { return .weather(name) }
            return nil
        }
        if let (a, b) = at(papers), plain(w[..<a]), plain(w[b...]) { return .news }
        return nil
    }

    enum Topic: Equatable { case follow(String), no, other }
    /// What was typed right after "what do you want to follow?": a topic, a link or a project; "để sau"; or something else
    /// altogether, which goes where it always goes.
    static func topic(_ text: String) -> Topic {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.hasPrefix("/"), !t.contains("\n") else { return .other }
        for start in ["theo dõi ", "theo doi ", "follow "] where t.lowercased().hasPrefix(start) { t = String(t.dropFirst(start.count)).trimmingCharacters(in: .whitespaces) }
        if t.contains("://") { return t.contains(" ") ? .other : .follow(t) }
        let w = Fold.words(t), low = " " + t.lowercased() + " "
        if [["khong"], ["ko"], ["thoi"], ["de", "sau"], ["thoi", "de", "sau"], ["bo", "qua"], ["huy"], ["no"], ["skip"], ["later"], ["not", "now"], ["cancel"], ["never", "mind"]].contains(w) { return .no }
        guard !w.isEmpty, w.count <= 6, t.count <= 60, !t.contains("?"), !BuddyIntent.isTask(t), !BuddyIntent.asks.contains(where: { low.contains(" " + $0.trimmingCharacters(in: .whitespaces) + " ") }) else { return .other }
        // "chào", "mấy giờ rồi", "máy đang thế nào", "hôm nay còn việc gì": said to the buddy, not the name of a topic.
        if !Set(BuddyRouter.questions(t)).isDisjoint(with: [.hello, .time, .status, .busy, .habits, .devtools, .size]) { return .other }
        return .follow(t)
    }

    /// "/weather Huế", "/news", "/follow owner/repo", "/follow stop owner/repo", "/unfollow …".
    static func command(_ c: ChatCommand, _ text: String) -> OutsideAsk? {
        let f = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ", maxSplits: 1).map(String.init)
        let rest = f.count > 1 ? f[1].trimmingCharacters(in: .whitespaces) : ""
        switch c {
        case .weather: return .weather(rest.isEmpty ? nil : rest)
        case .news: return .news
        case .follow:
            if f[0].lowercased() == "/unfollow" { return rest.isEmpty ? .following : .unfollow(rest) }
            if rest.lowercased() == "stop" { return .following }
            if rest.lowercased().hasPrefix("stop ") { return .unfollow(String(rest.dropFirst(5)).trimmingCharacters(in: .whitespaces)) }
            return rest.isEmpty ? .following : .follow(rest)
        default: return nil
        }
    }
}
