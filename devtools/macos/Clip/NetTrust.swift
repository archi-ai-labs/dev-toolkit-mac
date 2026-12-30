import Foundation

// How far a copied address or link can be trusted, in one line with its reasons (NetVerdict). Pure and tested (Tests/Copy/trust.swift).
// It never says "safe": a good site can be broken into. What could not be asked is said, and no answer is never a good sign.
// Encryption, a hidden owner or a nice look do not count for a site.

struct NetVerdict: Equatable {
    enum Level: Equatable { case danger, caution, fine, unsure }
    var level: Level
    /// The heaviest first.
    var reasons: [String]

    var title: String {
        switch level {
        case .danger: L("Danger", "Nguy hiểm")
        case .caution: L("Be careful", "Cẩn thận")
        case .fine: L("No bad signs found", "Chưa thấy dấu hiệu xấu")
        case .unsure: L("Not enough to judge", "Chưa đủ để đánh giá")
        }
    }
    /// On one line, so that the card does not grow when it comes.
    var line: String {
        reasons.prefix(2).enumerated().map { i, s in i == 0 || s.hasPrefix("Quad9") || s.hasPrefix("DroneBL") ? s : s.prefix(1).lowercased() + s.dropFirst() }.joined(separator: " · ")
    }

    private static func made(_ danger: [String?], _ caution: [String?], _ unsure: [String?], _ fine: [String?]) -> NetVerdict? {
        for (level, all) in [(Level.danger, danger), (.caution, caution), (.unsure, unsure), (.fine, fine)] {
            var some = all.compactMap { $0 }
            guard !some.isEmpty else { continue }
            if level == .danger { some += caution.compactMap { $0 } }
            // A warning does not hide that the list of bad sites stayed silent.
            if level == .caution { some = Array(some.prefix(unsure.first.flatMap { $0 } == nil ? 2 : 1)) + (unsure.first.flatMap { $0 }.map { [$0] } ?? []) }
            return NetVerdict(level: level, reasons: some)
        }
        return nil
    }

    /// nil: nothing to say, or nothing yet. `facts` nil: only what this Mac sees by itself.
    static func of(_ copy: NetCopy, _ facts: NetFacts?, page: NetPage? = nil, now: Date = Date()) -> NetVerdict? {
        switch copy {
        case .address(let a, _, let plain):
            guard a.ask != nil else { return nil }
            let http = plain ? http : nil
            guard let f = facts else { return made([], [http], [], []) }
            let listed: String? = switch f.listed {
            case .attacks: L("Attacks or spams (DroneBL)", "Nguồn tấn công, thư rác (DroneBL)")
            case .proxy: L("An open proxy (DroneBL)", "Proxy ai cũng mượn được (DroneBL)")
            case .clean, .quiet, .off: nil
            }
            return made([], [listed, f.tor == true ? L("An exit of the Tor network", "Cổng ra của mạng Tor") : nil, http],
                        [f.listed == .quiet ? L("DroneBL did not answer", "DroneBL chưa trả lời") : f.listed == .off ? NetCard.off : nil],
                        [L("Not on the list of attackers (DroneBL)", "Không có trong danh sách nguồn tấn công (DroneBL)")])
        case .site(let s):
            guard s.place == .open || s.place == .rented else { return nil }
            let like = (facts?.own == s.like && s.like != nil ? s.twin : s.like ?? s.twin).map { L("Looks like \($0)", "Tên giống \($0)") }, http = s.plain ? http : nil
            if s.place == .rented { return made([], [like, http], [L("Anybody can open a page there", "Ai cũng mở được trang ở đây")], []) }
            guard let f = facts else { return made([], [like, http], [], []) }
            let age = f.since.map { Int(now.timeIntervalSince($0) / 86_400) }
            let new = age.flatMap { (0..<90).contains($0) ? $0 == 0 ? L("Registered today", "Đăng ký hôm nay") : L("Registered \($0) day\($0 == 1 ? "" : "s") ago", "Đăng ký \($0) ngày trước") : nil }
            let silent: String? = switch f.filter {
            case .off: NetCard.off
            case .quiet: L("Quad9 did not answer", "Quad9 chưa trả lời")
            case .absent where f.registry == .unknown: L("Nobody registered this name", "Tên miền chưa ai đăng ký")
            case .absent: L("The name leads nowhere", "Tên miền không dẫn tới đâu")
            case .clean, .blocked: nil
            }
            let known = f.popular.map { L("Among the \($0.formatted(.number.locale(Locale(identifier: "en_US")))) best-known sites", "Trong \($0.formatted(.number.locale(Locale(identifier: "vi_VN")))) website nổi tiếng nhất") }
            let old = f.since.flatMap { d in age.map { $0 >= 365 } == true ? L("Registered in \(year(d))", "Có từ năm \(year(d))") : nil }
            return made([f.filter == .blocked ? L("Quad9: phishing or malware", "Quad9 báo lừa đảo, mã độc") : nil,
                         f.hold == .registry ? L("Suspended by the registry", "Bị sổ đăng ký đình chỉ") : nil],
                        [like, new, page?.badCertificate == true ? L("Certificate not valid", "Chứng chỉ không hợp lệ") : nil,
                         f.hold == .registrar ? L("Switched off by registrar", "Nhà đăng ký tạm ngừng") : nil, f.hold == .ended ? L("The domain ran out", "Tên miền đã hết hạn") : nil, http],
                        [silent, s.open],
                        [old ?? known ?? L("Not on Quad9's list of bad sites", "Không có trong danh sách trang xấu của Quad9"), old == nil ? nil : known])
        }
    }
    private static var http: String { L("Not encrypted (http)", "Không mã hoá (http)") }
    private static func year(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return String(c.component(.year, from: d))
    }
}

/// Names made to be taken for another one. Worked out on this Mac; nobody is asked.
enum NetLikes {
    /// A name people are fooled with, its own domain first. `money`: also when it only stands before somebody else's domain.
    private struct Brand { var name: String, own: [String], money = false, word = false }
    // `word`: an everyday word or too short, so it counts only when written in disguise or beside a word that baits.
    private static let brands: [Brand] = [
        .init(name: "vietcombank", own: ["vietcombank.com.vn"], money: true), .init(name: "techcombank", own: ["techcombank.com", "techcombank.com.vn"], money: true),
        .init(name: "vietinbank", own: ["vietinbank.vn", "vietinbank.com.vn"], money: true), .init(name: "agribank", own: ["agribank.com.vn"], money: true),
        .init(name: "sacombank", own: ["sacombank.com.vn", "sacombank.com"], money: true), .init(name: "vpbank", own: ["vpbank.com.vn"], money: true),
        .init(name: "tpbank", own: ["tpb.vn", "tpbank.com.vn"], money: true), .init(name: "mbbank", own: ["mbbank.com.vn", "mbank.pl", "mbank.cz", "mbank.sk"], money: true), .init(name: "hdbank", own: ["hdbank.com.vn", "hdbank.vn"], money: true),
        .init(name: "seabank", own: ["seabank.com.vn"], money: true), .init(name: "lpbank", own: ["lpbank.com.vn"], money: true), .init(name: "eximbank", own: ["eximbank.com.vn"], money: true),
        .init(name: "vietabank", own: ["vietabank.com.vn"], money: true), .init(name: "pvcombank", own: ["pvcombank.com.vn"], money: true), .init(name: "namabank", own: ["namabank.com.vn"], money: true),
        .init(name: "kienlongbank", own: ["kienlongbank.com"], money: true), .init(name: "baovietbank", own: ["baovietbank.vn"], money: true),
        .init(name: "bidv", own: ["bidv.com.vn", "bidv.vn"], money: true, word: true), .init(name: "momo", own: ["momo.vn"], word: true), .init(name: "zalopay", own: ["zalopay.vn", "zalopay.com.vn"], money: true),
        .init(name: "vnpay", own: ["vnpay.vn"], money: true, word: true), .init(name: "viettelmoney", own: ["viettelmoney.vn"], money: true), .init(name: "shopeepay", own: ["shopeepay.vn"], money: true),
        .init(name: "vneid", own: ["vneid.gov.vn"], money: true, word: true), .init(name: "dichvucong", own: ["dichvucong.gov.vn"], money: true), .init(name: "shopee", own: ["shopee.vn", "shopee.com"]),
        .init(name: "lazada", own: ["lazada.vn", "lazada.com"]), .init(name: "tiki", own: ["tiki.vn"], word: true), .init(name: "zalo", own: ["zalo.me", "zalo.vn"], word: true),
        .init(name: "paypal", own: ["paypal.com"], money: true), .init(name: "binance", own: ["binance.com"], money: true), .init(name: "coinbase", own: ["coinbase.com"], money: true),
        .init(name: "metamask", own: ["metamask.io"], money: true), .init(name: "trustwallet", own: ["trustwallet.com"], money: true), .init(name: "tronlink", own: ["tronlink.org"], money: true),
        .init(name: "tronscan", own: ["tronscan.org"], money: true), .init(name: "ledger", own: ["ledger.com"], word: true), .init(name: "trezor", own: ["trezor.io"], money: true),
        .init(name: "google", own: ["google.com"]), .init(name: "gmail", own: ["gmail.com"], word: true), .init(name: "youtube", own: ["youtube.com"]), .init(name: "facebook", own: ["facebook.com"]),
        .init(name: "instagram", own: ["instagram.com"]), .init(name: "whatsapp", own: ["whatsapp.com"]), .init(name: "telegram", own: ["telegram.org"], word: true), .init(name: "microsoft", own: ["microsoft.com"]),
        .init(name: "apple", own: ["apple.com"], word: true), .init(name: "icloud", own: ["icloud.com"]), .init(name: "amazon", own: ["amazon.com"], word: true), .init(name: "netflix", own: ["netflix.com"]),
        .init(name: "github", own: ["github.com"]), .init(name: "dropbox", own: ["dropbox.com"]), .init(name: "linkedin", own: ["linkedin.com"]), .init(name: "steamcommunity", own: ["steamcommunity.com"]),
        .init(name: "openai", own: ["openai.com"]), .init(name: "anthropic", own: ["anthropic.com"]), .init(name: "claude", own: ["claude.ai", "claude.com"], word: true),
    ]
    private static let bait: Set<String> = [
        "login", "signin", "secure", "security", "verify", "verification", "account", "support", "help", "wallet", "update", "confirm", "bonus", "gift", "airdrop", "claim", "unlock", "recovery", "online", "service",
        "vn", "vietnam", "app", "bank", "banking", "ebank", "ebanking", "ibanking", "digibank", "pay", "dangnhap", "xacthuc", "xacminh", "hotro", "uudai", "khuyenmai", "nhanqua", "tangqua", "trungthuong", "vay", "vayvon", "hoantien", "nganhang", "cskh", "thetindung",
    ]

    /// Its name servers are the well-known site's own, so it is that site under another ending (facebook.it): nobody else can use them.
    static func own(_ servers: [String], _ like: String?) -> String? {
        guard let like, let b = brands.first(where: { $0.own[0] == like }), !servers.isEmpty else { return nil }
        return servers.allSatisfy { s in b.own.contains(NetNames.main(s.lowercased().trimmingCharacters(in: ["."]).split(separator: "."))) } ? like : nil
    }
    /// The site it can be taken for; nil for that site itself and for every well-known one.
    static func of(host: String, domain: String, known: (String) -> Bool = { PopularSites.shared.among($0) != nil }) -> String? {
        guard !brands.contains(where: { $0.own.contains(domain) }), let hit = hit(host, domain), !known(domain) else { return nil }
        return hit
    }
    private static func hit(_ host: String, _ domain: String) -> String? {
        let name = NetNames.shown(String(domain.split(separator: ".").first ?? "")).lowercased(), plain = fold(name), parts = plain.split(separator: "-").map(String.init)
        for b in brands {
            if plain == b.name, name != b.name || !b.word { return b.own[0] }
            if parts.count > 1, parts.contains(b.name), !b.word || parts.contains(where: bait.contains) { return b.own[0] }
            let ends: [String] = [plain.hasPrefix(b.name) ? String(plain.dropFirst(b.name.count)) : "", plain.hasSuffix(b.name) ? String(plain.dropLast(b.name.count)) : ""]
            for rest in ends where !rest.isEmpty {
                if bait.contains(rest.trimmingCharacters(in: ["-"])) { return b.own[0] }
            }
            if !b.word, near(plain, b.name) { return b.own[0] }
        }
        // vietcombank.com.vn.example.net, vietcombank.example.net
        guard host.count > domain.count else { return nil }
        let before = "." + host.dropLast(domain.count)
        for b in brands where b.own.contains(where: { before.contains("." + $0 + ".") }) || b.money && !b.word && before.split(separator: ".").contains(where: { fold(NetNames.shown(String($0))) == b.name }) { return b.own[0] }
        return nil
    }

    /// In plain Latin letters, with the usual disguises undone: 0 for o, 1 for l, rn for m, đ for d.
    static func fold(_ s: String) -> String {
        let latin = String(s.map { NetNames.alike[$0] ?? $0 }).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        let digits: [Character: Character] = ["0": "o", "1": "l", "3": "e", "4": "a", "5": "s", "đ": "d"]
        return String(latin.map { digits[$0] ?? $0 }).replacingOccurrences(of: "rn", with: "m").replacingOccurrences(of: "vv", with: "w")
    }
    /// One slip of the hand away: two letters swapped, one doubled, or in a longer name one letter other, more or less.
    static func near(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard a != b, abs(x.count - y.count) <= 1, x.first == y.first, y.count >= 6 else { return false }
        let n = zip(x, y).prefix { $0 == $1 }.count, m = zip(x.reversed(), y.reversed()).prefix { $0 == $1 }.count
        if x.count == y.count {
            if n + m == x.count - 2, x[n] == y[n + 1], x[n + 1] == y[n] { return true }
            return y.count >= 7 && n + m >= x.count - 1
        }
        let long = x.count > y.count ? x : y
        guard n + m >= long.count - 1 else { return false }
        let at = min(n, long.count - 1)
        return y.count >= 7 || at > 0 && long[at] == long[at - 1] || at + 1 < long.count && long[at] == long[at + 1]
    }
}

/// The best-known 100,000 main domains, on this Mac (make-popular.py). Opened when it is first needed; about 1.4 MB of memory then.
final class PopularSites: @unchecked Sendable {
    static let shared = PopularSites(Bundle.main.url(forResource: "popular-sites", withExtension: "xz").flatMap { try? Data(contentsOf: $0) })
    private let packed: Data?
    private lazy var groups: [ArraySlice<UInt8>] = {
        guard let packed, let text = try? (packed as NSData).decompressed(using: .lzma) as Data else { return [] }
        var out: [ArraySlice<UInt8>] = [], from = 0
        let b = [UInt8](text)
        for i in b.indices.dropLast() where b[i] == 10 && b[i + 1] == 10 { out.append(b[from...i]); from = i + 2 }
        return (out + [b[from...]]).dropFirst().map { $0 }   // the first is the day it was made
    }()
    private let lock = NSLock()
    init(_ packed: Data?) { self.packed = packed }

    /// 1,000, 10,000 or 100,000: the smallest group it is in.
    func among(_ domain: String) -> Int? {
        let want = [UInt8](domain.utf8)
        return lock.withLock { groups.firstIndex { Self.holds($0, want) } }.map { [1_000, 10_000, 100_000][min($0, 2)] }
    }
    /// Sorted lines, each with a line break at its end.
    private static func holds(_ b: ArraySlice<UInt8>, _ want: [UInt8]) -> Bool {
        var low = b.startIndex, high = b.endIndex
        while low < high {
            var from = (low + high) / 2
            while from > low, b[from - 1] != 10 { from -= 1 }
            let end = b[from..<high].firstIndex(of: 10) ?? high
            let line = b[from..<end]
            if line.elementsEqual(want) { return true }
            if line.lexicographicallyPrecedes(want) { low = end + 1 } else { high = from }
        }
        return false
    }
}
