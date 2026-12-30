import Foundation

// What a copied IP address or web link is, worked out on this Mac, and what the card says about it. Pure and tested (Tests/Copy/net.swift).
// `NetAsk` is the only thing NetLookup.swift takes: a public address alone, or the main domain of a public link. Nothing else of
// what was copied can reach the network, because nothing else fits in it.

/// An address as people copy it: alone, with a port, or a range (10.0.0.0/8).
struct IPAddress: Equatable {
    var value: UInt128, v6: Bool, prefix: Int?, port: Int?
    var bits: Int { v6 ? 128 : 32 }

    static func parse(_ raw: String) -> IPAddress? {
        var s = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines)), port: Int?, prefix: Int?
        guard (3...60).contains(s.utf8.count) else { return nil }
        func number(_ t: Substring, _ most: Int) -> Int? { !t.isEmpty && t.count < 6 && t.allSatisfy { $0.isASCII && $0.isNumber } ? Int(t).flatMap { $0 <= most ? $0 : nil } : nil }
        if let slash = s.lastIndex(of: "/") {
            guard let n = number(s[s.index(after: slash)...], 128) else { return nil }
            prefix = n; s = s[..<slash]
        }
        let boxed = s.hasPrefix("[")
        if boxed {
            guard let end = s.lastIndex(of: "]") else { return nil }
            let after = s[s.index(after: end)...]
            if !after.isEmpty { guard after.hasPrefix(":"), let n = number(after.dropFirst(), 65535) else { return nil }; port = n }
            s = s[s.index(after: s.startIndex)..<end]
        } else if s.contains("."), s.filter({ $0 == ":" }).count == 1, let colon = s.lastIndex(of: ":") {
            guard let n = number(s[s.index(after: colon)...], 65535) else { return nil }
            port = n; s = s[..<colon]
        }
        guard prefix == nil || port == nil else { return nil }
        if s.contains(":") {
            let zone = s.split(separator: "%", maxSplits: 1)   // fe80::1%en0
            guard let bare = zone.first, let v = six(bare), boxed || prefix != nil || bare.contains(where: \.isNumber) else { return nil }   // `a::b` is a name in code
            return IPAddress(value: v, v6: true, prefix: prefix, port: port)
        }
        guard !boxed, prefix ?? 0 <= 32 else { return nil }
        let four = s.split(separator: ".", omittingEmptySubsequences: false)
        guard four.count == 4 else { return nil }
        var v: UInt128 = 0
        for part in four {   // 125.000.000.000 is an amount of money
            guard part.count == 1 || !part.hasPrefix("0"), let n = number(part, 255) else { return nil }
            v = v << 8 | UInt128(n)
        }
        return IPAddress(value: v, v6: false, prefix: prefix, port: port)
    }
    private static func six(_ s: Substring) -> UInt128? {
        var a = in6_addr()
        guard inet_pton(AF_INET6, String(s), &a) == 1 else { return nil }
        return withUnsafeBytes(of: a) { $0.reduce(0) { $0 << 8 | UInt128($1) } }
    }

    /// The address alone, in its usual form.
    var text: String { Self.text(value, v6) }
    static func text(_ v: UInt128, _ v6: Bool) -> String {
        if !v6 { return (0..<4).map { String(UInt8(truncatingIfNeeded: v >> (24 - 8 * $0))) }.joined(separator: ".") }
        var a = in6_addr(), out = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        withUnsafeMutableBytes(of: &a) { p in for i in 0..<16 { p[i] = UInt8(truncatingIfNeeded: v >> (120 - 8 * i)) } }
        return inet_ntop(AF_INET6, &a, &out, socklen_t(out.count)) == nil ? "" : String(cString: out)
    }
    var first: UInt128 { value & ~rest }
    var last: UInt128 { value | rest }
    private var rest: UInt128 { let n = bits - (prefix ?? bits); return n == 0 ? 0 : n == 128 ? .max : (1 << UInt128(n)) - 1 }
    /// Its place in the DNS, for the name it goes by.
    var reverse: String {
        if !v6 { return text.split(separator: ".").reversed().joined(separator: ".") + ".in-addr.arpa" }
        return (0..<32).map { String(UInt8(truncatingIfNeeded: (value >> (4 * $0)) & 15), radix: 16) }.joined(separator: ".") + ".ip6.arpa"
    }

    enum Kind: Equatable { case open, own, mac, everywhere, link, carrier, sample, trial, many, all, spare, bridge, mixed }

    // The special ranges of the IANA registries (RFC 6890 and those after it). The first that holds it wins.
    private static let four: [(String, Kind)] = [
        ("0.0.0.0/32", .everywhere), ("0.0.0.0/8", .spare), ("10.0.0.0/8", .own), ("172.16.0.0/12", .own), ("192.168.0.0/16", .own), ("100.64.0.0/10", .carrier),
        ("127.0.0.0/8", .mac), ("169.254.0.0/16", .link), ("192.0.2.0/24", .sample), ("198.51.100.0/24", .sample), ("203.0.113.0/24", .sample), ("192.0.0.0/24", .spare),
        ("192.88.99.0/24", .bridge), ("198.18.0.0/15", .trial), ("224.0.0.0/4", .many), ("255.255.255.255/32", .all), ("240.0.0.0/4", .spare),
    ]
    private static let sixes: [(String, Kind)] = [
        ("::/128", .everywhere), ("::1/128", .mac), ("64:ff9b:1::/48", .own), ("100::/64", .spare), ("2001:db8::/32", .sample), ("3fff::/20", .sample), ("2001:2::/48", .trial),
        ("2001::/32", .bridge), ("2002::/16", .bridge), ("2001::/23", .spare), ("fc00::/7", .own), ("fe80::/10", .link), ("ff00::/8", .many),
    ]
    private static func read(_ list: [(String, Kind)]) -> [(IPAddress, Kind)] {
        list.map { t, k in
            let cut = t.split(separator: "/"), v6 = t.contains(":")
            return (IPAddress(value: v6 ? six(cut[0])! : parse(String(cut[0]))!.value, v6: v6, prefix: Int(cut[1]), port: nil), k)
        }
    }
    private static let tables = (read(four), read(sixes))

    /// An IPv4 address written as IPv6 (::ffff:1.2.3.4, 64:ff9b::1.2.3.4).
    private var inner: IPAddress? {
        guard v6, prefix == nil, value >> 32 == 0xFFFF || value >> 32 == 0x0064_FF9B << 64 else { return nil }
        return IPAddress(value: value & 0xFFFF_FFFF, v6: false, prefix: nil, port: nil)
    }
    var kind: Kind {
        if let inner { return inner.kind }
        for (range, kind) in v6 ? Self.tables.1 : Self.tables.0 where range.first <= last && first <= range.last {
            return range.first <= first && last <= range.last ? kind : .mixed
        }
        if v6 { return first >> 125 == 1 && last >> 125 == 1 ? .open : first >> 125 == last >> 125 ? .spare : .mixed }
        return .open
    }
    /// What may be asked about it: the bare address, never the port.
    var ask: NetAsk? { kind == .open ? .address(inner?.text ?? text) : nil }
}

/// The one thing that may leave this Mac.
enum NetAsk: Hashable, Sendable {
    case address(String), domain(String)
    var text: String { switch self { case .address(let s), .domain(let s): s } }
}

/// A web link's host and its main domain.
struct NetSite: Equatable {
    enum Place: Equatable { case open, mac, home, rented }
    /// As the network writes it (xn--…), and as people read it.
    var host: String, shown: String
    var domain: String
    var place: Place
    var plain: Bool     // http, without encryption
    /// The name it can be taken for, letter by letter.
    var twin: String?
    /// A well-known site whose name it borrows (NetTrust.swift).
    var like: String?
    /// Where anybody can put a page, or a short link, on a well-known domain: that domain's good name says nothing about it.
    var open: String?

    /// One that looks like another is shown as the network writes it: in the usual letters nobody could tell.
    var domainShown: String { twin == nil ? NetNames.shown(domain) : domain }
    /// Other people's pages under one name say nothing about each other: those are not asked about.
    var ask: NetAsk? { place == .open ? .domain(domain) : nil }
}

enum NetCopy: Equatable {
    case address(IPAddress, link: Bool, plain: Bool)
    case site(NetSite)

    var ask: NetAsk? { switch self { case .address(let a, _, _): a.ask; case .site(let s): s.ask } }

    /// nil for anything but one address or one web link.
    static func read(_ raw: String) -> NetCopy? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = IPAddress.parse(s) { return .address(a, link: false, plain: false) }
        guard s.utf8.count <= 8_000, CopyWhat.isLink(s), let mark = s.range(of: "://") else { return nil }
        let plain = s[..<mark.lowerBound].lowercased() == "http"
        // As browsers read it: a backslash ends the host too, and what stands before the last @ is a user name.
        let site = s[mark.upperBound...].prefix { !"/?#\\".contains($0) }
        let place = site.lastIndex(of: "@").map { site[site.index(after: $0)...] } ?? site
        if place.hasPrefix("[") {
            guard let a = IPAddress.parse(String(place)), a.v6, a.prefix == nil else { return nil }
            return .address(a, link: true, plain: plain)
        }
        let cut = place.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard var host = NetNames.ascii(String(cut[0])), cut.count == 1 || cut[1].isEmpty || (UInt16(cut[1]) != nil) else { return nil }
        while host.hasSuffix(".") { host.removeLast() }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !host.isEmpty, host.utf8.count <= 253, labels.allSatisfy({ (1...63).contains($0.utf8.count) && $0.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 } }),
              let last = labels.last else { return nil }
        if last.first?.isNumber == true {   // 127.1 and 2130706433 are addresses too
            var a = in_addr()
            guard inet_aton(host, &a) != 0 else { return nil }
            return .address(IPAddress(value: UInt128(UInt32(bigEndian: a.s_addr)), v6: false, prefix: nil, port: nil), link: true, plain: plain)
        }
        let shown = NetNames.shown(host), domain = NetNames.main(labels)
        func made(_ place: NetSite.Place, _ domain: String) -> NetCopy { .site(NetSite(host: host, shown: shown, domain: domain, place: place, plain: plain, twin: place == .open ? NetNames.twin(domain) : nil,
                                                                                                          like: place == .open ? NetLikes.of(host: host, domain: domain) : nil, open: place == .open ? NetNames.open(host) : nil)) }
        if last == "localhost" { return made(.mac, host) }
        if labels.count == 1 || NetNames.home.contains(String(last)) { return made(.home, host) }
        if let service = NetNames.rented.first(where: { host == $0 || host.hasSuffix("." + $0) }) { return made(host == service ? .open : .rented, service) }
        return made(.open, domain)
    }
}

enum NetNames {
    /// Endings that only mean something inside a network, or are kept for tests.
    static let home: Set<String> = ["local", "internal", "intranet", "intra", "lan", "home", "corp", "private", "localdomain", "arpa", "test", "example", "invalid", "onion", "alt"]
    /// Services where anybody opens a page under a name of their own.
    static let rented = ["github.io", "gitlab.io", "pages.dev", "workers.dev", "r2.dev", "vercel.app", "netlify.app", "web.app", "firebaseapp.com", "herokuapp.com", "onrender.com", "fly.dev",
                         "railway.app", "replit.app", "lovable.app", "streamlit.app", "surge.sh", "glitch.me", "blogspot.com", "wordpress.com", "weebly.com", "wixsite.com", "webflow.io", "framer.app",
                         "notion.site", "myshopify.com", "azurewebsites.net", "cloudfront.net", "amazonaws.com", "trycloudflare.com", "ngrok.io", "ngrok.app", "ngrok-free.app", "ts.net", "duckdns.org"]

    private static let short: Set<String> = ["bit.ly", "goo.gl", "tinyurl.com", "t.co", "ow.ly", "is.gd", "cutt.ly", "rebrand.ly", "s.id", "rb.gy", "shorturl.at", "t.ly", "lnkd.in", "bom.so", "s.shopee.vn", "maps.app.goo.gl", "tiny.cc"]
    private static let shared = ["docs.google.com", "sites.google.com", "drive.google.com", "script.google.com", "forms.gle", "storage.googleapis.com", "forms.office.com", "sharepoint.com", "1drv.ms", "dropbox.com",
                                 "notion.so", "canva.com", "linktr.ee", "typeform.com", "jotform.com", "telegra.ph", "t.me", "zalo.me", "pastebin.com", "raw.githubusercontent.com", "gist.github.com", "medium.com", "translate.goog", "ipfs.io", "mediafire.com", "mega.nz"]
    static func open(_ host: String) -> String? {
        if short.contains(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) { return L("A short link: where it leads is not known", "Link rút gọn, chưa rõ dẫn tới đâu") }
        return shared.contains { host == $0 || host.hasSuffix("." + $0) } ? L("Anybody can put a page there", "Ai cũng đăng được trang ở đây") : nil
    }

    // Where names are registered one level further down. The full public suffix list has some ten thousand lines and is not in the app:
    // these are the countries with such levels that matter most, and the usual four for every other country.
    private static let usual: Set<String> = ["com", "net", "org", "gov", "edu"]
    private static let second: [String: Set<String>] = [
        "vn": ["ac", "ai", "biz", "health", "id", "info", "int", "io", "name", "pro"], "uk": ["ac", "co", "ltd", "me", "nhs", "plc", "police", "sch"],
        "jp": ["ac", "ad", "co", "ed", "go", "gr", "lg", "ne", "or"], "kr": ["ac", "co", "go", "mil", "ne", "or", "pe", "re"], "cn": ["ac", "mil"], "tw": ["idv", "mil", "game", "ebiz", "club"],
        "hk": ["idv"], "sg": ["per"], "my": ["mil", "name", "biz"], "th": ["ac", "co", "go", "in", "mi", "or"], "id": ["ac", "biz", "co", "desa", "go", "mil", "my", "or", "sch", "web"],
        "in": ["ac", "co", "firm", "gen", "ind", "mil", "nic", "res"], "au": ["asn", "id"], "nz": ["ac", "co", "geek", "gen", "govt", "health", "iwi", "kiwi", "maori", "school"],
        "za": ["ac", "co", "law", "nom", "school", "web"], "br": ["app", "art", "blog", "dev", "eco", "ind", "inf", "jus", "leg", "mil", "tv", "wiki"], "mx": ["gob"], "ar": ["gob", "int", "mil", "tur"],
        "es": ["nom", "gob"], "il": ["ac", "co", "k12", "muni"], "tr": ["av", "bel", "bbs", "biz", "dr", "gen", "info", "k12", "name", "pol", "tel", "tv", "web"], "at": ["ac", "co", "gv", "or"],
        "fr": ["asso", "gouv", "nom", "prd", "tm"], "hu": ["co", "info", "priv"], "pl": ["biz", "info", "waw"], "ua": ["in", "kiev", "kyiv", "lviv"], "ke": ["ac", "co", "go", "ne", "or"], "ph": ["mil", "ngo"],
    ]
    static func main(_ labels: [Substring]) -> String {
        guard labels.count > 2, let last = labels.last, last.count == 2 else { return labels.suffix(2).joined(separator: ".") }
        let below = String(labels[labels.count - 2])
        return labels.suffix(usual.contains(below) || second[String(last)]?.contains(below) == true ? 3 : 2).joined(separator: ".")
    }

    static func ascii(_ host: String) -> String? {
        let h = host.lowercased()
        guard !h.contains("%"), !h.isEmpty else { return nil }
        return h.utf8.allSatisfy { $0 < 128 } ? h : URLComponents(string: "https://\(h)/")?.encodedHost.flatMap { $0.contains("%") ? nil : $0.lowercased() }
    }
    static func shown(_ host: String) -> String {
        host.split(separator: ".", omittingEmptySubsequences: false).map { $0.hasPrefix("xn--") ? unpuny($0.dropFirst(4)) ?? String($0) : String($0) }.joined(separator: ".")
    }
    /// RFC 3492. nil: it is not written right.
    static func unpuny(_ s: Substring) -> String? {
        var out: [UInt32] = [], rest = s
        if let dash = s.lastIndex(of: "-") { out = s[..<dash].unicodeScalars.map(\.value); rest = s[s.index(after: dash)...] }
        var n: UInt32 = 128, i = 0, bias = 72, at = rest.utf8.makeIterator(), more = at.next(), first = true
        guard more != nil else { return nil }
        while more != nil {
            let old = i
            var w = 1, k = 36
            while true {
                guard let c = more else { return nil }
                more = at.next()
                let digit = (97...122).contains(c) ? Int(c) - 97 : (48...57).contains(c) ? Int(c) - 22 : 99
                guard digit < 36, i < 1 << 30, w < 1 << 30 else { return nil }
                i += digit * w
                let t = max(1, min(26, k - bias))
                if digit < t { break }
                w *= 36 - t; k += 36
            }
            let count = out.count + 1
            var delta = first ? (i - old) / 700 : (i - old) / 2
            first = false
            delta += delta / count
            var step = 0
            while delta > 455 { delta /= 35; step += 36 }
            bias = step + 36 * delta / (delta + 38)
            guard i / count < 0x110000 else { return nil }
            n += UInt32(i / count); i %= count
            guard n < 0x110000, Unicode.Scalar(n) != nil, out.count < 64 else { return nil }
            out.insert(n, at: i); i += 1
        }
        return String(String.UnicodeScalarView(out.compactMap(Unicode.Scalar.init)))
    }

    // Letters that cannot be told from Latin ones in the usual fonts.
    static let alike: [Character: Character] = [
        "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "i", "ј": "j", "ѕ": "s", "ԁ": "d", "ԛ": "q", "ԝ": "w", "һ": "h", "ӏ": "l", "ο": "o", "ν": "v", "ɡ": "g", "ı": "i", "ɑ": "a",
    ]
    /// The Latin name it looks exactly like; only when every other letter in it has such a double, and the ending is a Latin one.
    static func twin(_ domain: String) -> String? {
        let s = shown(domain)
        guard s != domain, let last = s.split(separator: ".").last, last.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let same = String(s.map { alike[$0] ?? $0 })
        return same != s && same.utf8.allSatisfy { $0 < 128 } ? same : nil
    }
}

/// What came back. Empty until somebody asked.
struct NetFacts: Equatable, Sendable {
    /// `quiet`: it did not answer in time, or not in a way that can be read. `closed`: nobody publishes it for this ending.
    enum Registry: Equatable, Sendable { case said, unknown, closed, quiet }
    var registry = Registry.quiet
    /// Of an address.
    var owner: String?, country: String?, network: String?, range: String?, name: String?
    /// Of a domain.
    var registrar: String?, since: Date?, until: Date?, address: String?
    /// The DNS answered, be it that there is nothing.
    var dns = false
    /// `registry`: suspended there. `registrar`: switched off by whom it was bought from, often for an unpaid bill. `ended`: run out.
    enum Hold: Equatable, Sendable { case registry, registrar, ended }
    var hold: Hold?, locked: Bool?
    /// Whose DNS and whose e-mail; `noMail`: it says that it takes none.
    var dnsBy: String?, mailBy: String?, noMail = false
    /// Who runs the network the address, or the site's address, is in; what kind of network.
    var runBy: String?, kindOf: NetKind?
    /// When the address was given out, and where to report abuse.
    var given: Date?, abuse: String?
    /// `absent`: there is no such name. `quiet`: not known, which is never taken for a good sign. `off`: Quad9 was not asked (NetLookup.quad9).
    enum Filter: Equatable, Sendable { case clean, blocked, absent, quiet, off }
    var filter = Filter.quiet
    enum Listed: Equatable, Sendable { case clean, attacks, proxy, quiet, off }
    var listed = Listed.quiet
    var tor: Bool?
    /// Among so many best-known sites (PopularSites).
    var popular: Int?
    /// The well-known site it looks like, when it belongs to it (NetLikes.own).
    var own: String?
}

/// The lines under the copied thing.
struct NetCard: Equatable {
    var rows: [Decoded.Row], more: [Decoded.Row] = []
    /// Something did not answer: worth asking again.
    var again = false

    static func make(_ copy: NetCopy, _ facts: NetFacts?, waiting: Bool = false, now: Date = Date(), zone: TimeZone = .current) -> NetCard {
        switch copy {
        case .address(let a, let link, _): address(a, link, facts, waiting)
        case .site(let s): site(s, facts, waiting, SelectionDecode.Formats(now: now, zone: zone))
        }
    }
    /// The first three stand there from the start, so that nothing moves when the answers come; what is missing is said in its place.
    private static let shownFirst = 3
    private static func said(_ label: String, _ value: String?, _ missing: String? = nil) -> Decoded.Row? {
        value.map { .init(label: label, value: $0) } ?? missing.map { .init(label: label, value: $0, words: true) }
    }
    static let later = "…"
    private static func made(_ all: [Decoded.Row?], again: Bool = false) -> NetCard {
        let rows = all.compactMap { $0 }
        return NetCard(rows: Array(rows.prefix(shownFirst)), more: Array(rows.dropFirst(shownFirst)), again: again)
    }
    static var off: String { L("Quad9 is off in Settings", "Quad9 đang tắt trong Cài đặt") }
    private static var silent: String { L("No answer just now", "Chưa trả lời") }

    private static func address(_ a: IPAddress, _ link: Bool, _ f: NetFacts?, _ waiting: Bool) -> NetCard {
        let whole = a.prefix.map { $0 < a.bits } ?? false
        let known = [whole ? said(L("Range", "Dải"), "\(IPAddress.text(a.first, a.v6)) – \(IPAddress.text(a.last, a.v6))") : nil, link ? said(L("Address", "Địa chỉ"), a.text) : nil, said(L("Kind", "Loại"), word(a.kind))]
        guard a.ask != nil, f != nil || waiting else { return made(known) }
        let none: String? = switch f?.registry {
        case nil: later
        case .said: L("Not published", "Không công bố")
        case .unknown, .closed: L("Not in the registry", "Không có trong sổ đăng ký")
        case .quiet: silent
        }
        let given = f?.given.map(date)
        return made([said(L("Registered to", "Đăng ký cho"), f?.owner, none), said(L("Network by", "Nhà mạng"), f?.runBy, f == nil ? later : f?.listed == .quiet ? silent : f?.listed == .off ? off : L("Not on the Internet now", "Hiện không ai dùng")),
                     said(L("Registered in", "Nước đăng ký"), f?.country, none),
                     said(L("Kind of network", "Loại mạng"), f?.kindOf?.word), said(L("Name", "Tên máy"), f?.name), said(L("Given out", "Cấp từ"), given), said(L("Report abuse", "Báo lạm dụng"), f?.abuse),
                     said(L("Network", "Mạng"), f?.network), said(L("Network range", "Dải mạng"), f?.range)] + known,
                    again: f.map { $0.registry == .quiet || !$0.dns || $0.listed == .quiet } ?? false)
    }
    static func word(_ k: IPAddress.Kind) -> String {
        switch k {
        case .open: L("Public, on the Internet", "Công cộng, trên Internet")
        case .own: L("Private, at home or at work", "Mạng riêng, ở nhà hoặc công ty")
        case .mac: L("This Mac itself", "Chính máy này")
        case .everywhere: L("Every address of this Mac", "Mọi địa chỉ của máy này")
        case .link: L("Self-assigned, only on this network", "Máy tự đặt, chỉ dùng trong mạng này")
        case .carrier: L("Shared by a carrier or a VPN (CGNAT)", "Nhà mạng hoặc VPN dùng chung (CGNAT)")
        case .sample: L("An example, for documentation", "Địa chỉ mẫu trong tài liệu")
        case .trial: L("For network tests, or a VPN", "Để thử mạng, hoặc của VPN")
        case .many: L("To many machines at once (multicast)", "Gửi tới nhiều máy (multicast)")
        case .all: L("To the whole network (broadcast)", "Gửi tới cả mạng (broadcast)")
        case .spare: L("Set aside, not in use", "Để dành, không dùng")
        case .bridge: L("Carries IPv4 inside IPv6", "Để nối IPv4 với IPv6")
        case .mixed: L("Several kinds", "Gồm nhiều loại")
        }
    }

    private static func site(_ s: NetSite, _ f: NetFacts?, _ waiting: Bool, _ t: SelectionDecode.Formats) -> NetCard {
        if s.place == .mac { return made([said(L("Kind", "Loại"), L("This Mac itself", "Chính máy này"))]) }
        if s.place == .home { return made([said(L("Kind", "Loại"), L("A name inside a network", "Tên trong mạng nội bộ"))]) }
        let name = said(L("Main domain", "Tên miền chính"), s.domainShown), full = s.host == s.domain || s.host == "www." + s.domain ? nil : said(L("Full name", "Tên đầy đủ"), s.shown)
        guard s.place == .open, f != nil || waiting else { return made([name, full]) }
        func day(_ d: Date) -> String { "\(date(d)), \(t.relative(d))" }
        let ending = s.domainShown.split(separator: ".").last ?? ""
        let none: String? = switch f?.registry {
        case nil: later
        case .said: L("Not published", "Không công bố")
        case .unknown: L("Not in the registry", "Không có trong sổ đăng ký")
        case .closed: L(".\(ending) does not publish it", "Đuôi .\(ending) không công bố")
        case .quiet: L("The registry did not answer", "Sổ đăng ký chưa trả lời")
        }
        let soon = f?.until.map { $0.timeIntervalSince(t.now) < 30 * 86_400 } ?? false
        let since = said(L("Registered", "Đăng ký"), f?.since.map(day), none), ends = said(L("Expires", "Hết hạn"), f?.until.map(day))
        let server = said(L("Served by", "Máy chủ của"), f?.runBy, f == nil ? later : f?.address == nil && f?.dns == true ? L("It has no server", "Không có máy chủ") : f?.filter == .off ? off : silent)
        let place = f?.popular.map { L("Among the \($0.formatted(.number.locale(Locale(identifier: "en_US")))) best known", "Trong \($0.formatted(.number.locale(Locale(identifier: "vi_VN")))) website nổi tiếng nhất") }
        return made([name, soon ? ends : since, server, soon ? since : nil, said(L("Registered with", "Nhà đăng ký"), f?.registrar), soon ? nil : ends, said(L("How well known", "Độ phổ biến"), place),
                     said(L("DNS by", "DNS của"), f?.dnsBy), said(L("E-mail by", "Email của"), f?.mailBy, f?.noMail == true ? L("It takes no e-mail", "Không nhận email") : nil),
                     said(L("Transfer lock", "Khoá chuyển nhượng"), nil, f?.locked.map { $0 ? L("On", "Đang bật") : L("Off", "Đang tắt") }),
                     said(full == nil ? L("IP address", "Địa chỉ IP") : L("Its IP address", "IP tên miền chính"), f?.address), full],
                    again: f.map { $0.registry == .quiet || !$0.dns || $0.filter == .quiet } ?? false)
    }
    /// The registries write days in UTC.
    private static func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Lang.current.locale; f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = L("d MMM yyyy", "dd/MM/yyyy")
        return f.string(from: d)
    }
}

/// Reads what the registries answer (RDAP, RFC 9083) and the list of who answers for what (RFC 9224). Anything odd is left out.
enum NetAnswer {
    private static func object(_ d: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: d) as? [String: Any] }
    /// One line of plain text from outside.
    static func clean(_ any: Any?) -> String? {
        guard let s = any as? String else { return nil }
        let line = String(String.UnicodeScalarView(s.unicodeScalars.map { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format ? " " : $0 }))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : line.count > 80 ? line.prefix(79) + "…" : line
    }

    /// Where to ask, from IANA's list; only over https.
    static func server(_ list: Data, for ask: NetAsk) -> URL? {
        guard let services = object(list)?["services"] as? [[[String]]] else { return nil }
        var best: (Int, String)?
        for s in services where s.count >= 2 {
            guard let base = s[1].first(where: { $0.hasPrefix("https://") }) else { continue }
            for key in s[0] {
                let fit: Int
                switch ask {
                case .domain(let d): guard !key.isEmpty, d.hasSuffix("." + key.lowercased()) else { continue }; fit = key.count
                case .address(let a):
                    // 41.0.0.0/8, and 2c00::/12, which has no digit rule here
                    guard let range = IPAddress.parse(key), let one = IPAddress.parse(a), range.v6 == one.v6, let n = range.prefix, range.first <= one.value, one.value <= range.last else { continue }
                    fit = n
                }
                if fit >= best?.0 ?? 0 { best = (fit, base) }
            }
        }
        guard let best else { return nil }
        let part = switch ask { case .domain: "domain"; case .address: "ip" }
        return URL(string: best.1 + (best.1.hasSuffix("/") ? "" : "/") + part + "/" + ask.text)
    }

    private static func people(_ j: [String: Any], _ role: String) -> [(name: String, kind: String, place: String?)] {
        (j["entities"] as? [[String: Any]] ?? []).filter { ($0["roles"] as? [String])?.contains(role) == true }.compactMap { e in
            guard let card = e["vcardArray"] as? [Any], card.count == 2, let lines = card[1] as? [[Any]] else { return nil }
            func line(_ n: String) -> [Any]? { lines.first { $0.count >= 4 && $0[0] as? String == n } }
            guard let name = clean(line("fn")?[3]) else { return nil }
            let label = (line("adr")?[1] as? [String: Any])?["label"] as? String
            return (name, line("kind")?[3] as? String ?? "", label?.split(separator: "\n").last.map(String.init))
        }
    }
    /// The address for complaints, two levels down at most.
    private static func abuse(_ j: [String: Any], _ depth: Int = 0) -> String? {
        for e in (j["entities"] as? [[String: Any]] ?? []).prefix(20) {
            if (e["roles"] as? [String])?.contains("abuse") == true, let card = e["vcardArray"] as? [Any], card.count == 2, let lines = card[1] as? [[Any]],
               let mail = clean(lines.first { $0.count >= 4 && $0[0] as? String == "email" }?[3]), mail.utf8.count < 80, mail.range(of: #"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil { return mail }
            if depth < 2, let found = abuse(e, depth + 1) { return found }
        }
        return nil
    }
    private static func day(_ j: [String: Any], _ what: String) -> Date? {
        guard let e = (j["events"] as? [[String: Any]])?.first(where: { $0["eventAction"] as? String == what }), let s = e["eventDate"] as? String, s.count >= 10 else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f.date(from: String(s.prefix(10)))
    }
    static func country(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let regions = Locale.Region.isoRegions.filter { $0.identifier.count == 2 }, en = Locale(identifier: "en_US")
        guard let code = regions.first(where: { $0.identifier == s.uppercased() || en.localizedString(forRegionCode: $0.identifier)?.lowercased() == s.lowercased() }) else { return nil }
        return Lang.current.locale.localizedString(forRegionCode: code.identifier)
    }

    /// False: the answer is not about what was asked, or cannot be read.
    static func read(_ d: Data, for ask: NetAsk, into f: inout NetFacts) -> Bool {
        guard let j = object(d) else { return false }
        switch ask {
        case .domain(let name):
            guard (j["ldhName"] as? String)?.lowercased().trimmingCharacters(in: ["."]) == name else { return false }
            f.since = day(j, "registration"); f.until = day(j, "expiration")
            f.registrar = people(j, "registrar").first?.name
            // The words of RFC 8056; some registries write them joined, as in EPP.
            let marks = Set((j["status"] as? [String] ?? []).prefix(40).map { $0.lowercased().filter(\.isLetter) })
            if j["status"] is [String] { f.locked = !marks.isDisjoint(with: ["clienttransferprohibited", "servertransferprohibited", "transferprohibited"]) }
            f.hold = marks.contains("serverhold") ? .registry : !marks.isDisjoint(with: ["redemptionperiod", "pendingdelete"]) ? .ended : marks.contains("clienthold") ? .registrar : nil
        case .address(let a):
            guard let one = IPAddress.parse(a), let from = (j["startAddress"] as? String).flatMap(IPAddress.parse), let to = (j["endAddress"] as? String).flatMap(IPAddress.parse),
                  from.v6 == one.v6, to.v6 == one.v6, from.value <= one.value, one.value <= to.value else { return false }
            if from.value == 0 { f.registry = .unknown; return true }   // "the whole Internet": nobody has it
            let all = people(j, "registrant"), org = all.first { $0.kind == "org" } ?? all.first { $0.kind != "individual" }
            f.network = clean(j["name"])
            f.owner = org?.name ?? f.network
            if f.owner == f.network { f.network = nil }
            f.country = country(j["country"] as? String) ?? country(org?.place)
            f.range = "\(from.text) – \(to.text)"
            f.given = day(j, "registration")
            f.abuse = abuse(j)
        }
        f.registry = .said
        return true
    }
}
