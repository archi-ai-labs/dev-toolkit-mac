import AppKit

// How far a copied address or link can be trusted (Clip/NetTrust.swift, NetLists.swift). Every answer is made up; nothing is sent.

private let now = ISO8601DateFormatter().date(from: "2026-12-30T00:00:00Z")!
private func judge(_ s: String, _ f: NetFacts? = nil, page: NetPage? = nil) -> NetVerdict? { NetVerdict.of(NetCopy.read(s)!, f, page: page, now: now) }
private func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }
private func like(_ host: String, known: Bool = false) -> String? {
    NetLikes.of(host: host, domain: NetNames.main(host.split(separator: "."))) { _ in known }
}

/// A DNS answer as bytes.
private func answer(code: UInt8, recursion: Bool = true, authority: UInt8 = 0, _ records: [(UInt16, [UInt8])] = []) -> Data {
    var d: [UInt8] = [0, 0, 0x81, (recursion ? 0x80 : 0) | code, 0, 1, 0, UInt8(records.count), 0, authority, 0, 0, 1, 97, 3, 99, 111, 109, 0, 0, 1, 0, 1]
    for (kind, r) in records { d += [0xC0, 12, UInt8(kind >> 8), UInt8(kind & 255), 0, 1, 0, 0, 0, 60, UInt8(r.count >> 8), UInt8(r.count & 255)] + r }
    return Data(d)
}

@MainActor func trustTests() {
    // MARK: The verdict
    var f = NetFacts(registry: .said, since: days(9_000), dns: true, filter: .clean, popular: 10_000)
    var v = judge("https://a.example.com/x", f)
    check(v?.level == .fine && v?.line == "Registered in 2002 · among the 10,000 best-known sites" && v?.title == "No bad signs found", "old and well known: \(v?.line ?? "")")
    f.popular = nil; f.since = nil; f.registry = .closed
    check(judge("https://example.vn", f) == NetVerdict(level: .fine, reasons: ["Not on Quad9's list of bad sites"]), "nothing for it but the list")
    f = NetFacts(registry: .said, since: days(9_000), dns: true, popular: 1_000)
    v = judge("https://example.com", f)
    check(v?.level == .unsure && v?.line.contains("did not answer") == true, "a silent list is never a good sign, however old the site")
    f.filter = .blocked
    v = judge("https://example.com", f)
    check(v?.level == .danger && v?.reasons.first?.contains("Quad9") == true, "reported, also when old and well known")
    f.filter = .clean; f.hold = .registry; check(judge("https://example.com", f)?.level == .danger, "suspended by the registry")
    f.hold = .registrar; check(judge("https://example.com", f)?.level == .caution, "switched off by the registrar: often only an unpaid bill")
    f.hold = .ended; check(judge("https://example.com", f)?.level == .caution, "run out")
    f = NetFacts(registry: .said, since: days(5), dns: true, filter: .clean, popular: 1_000)
    check(judge("https://example.com", f) == NetVerdict(level: .caution, reasons: ["Registered 5 days ago"]), "very new wins over well known")
    f.since = days(89); check(judge("https://example.com", f)?.level == .caution, "89 days"); f.since = days(91); check(judge("https://example.com", f)?.level == .fine, "91 days")
    f.since = days(-3); check(judge("https://example.com", f)?.level == .fine, "a day to come says nothing")
    f.filter = .quiet; f.since = days(5); check(judge("https://example.com", f)?.reasons.count == 2 && judge("https://example.com", f)?.reasons.last?.contains("did not answer") == true, "a warning still says what is missing")
    f.since = days(5); f.filter = .blocked; check(judge("http://example.com", f)?.reasons.count == 3, "danger keeps the other reasons")
    check(judge("http://example.com")?.level == .caution && judge("https://example.com") == nil, "before anybody is asked: only what this Mac sees")
    check(judge("https://me.github.io/")?.level == .unsure && judge("http://localhost:3000") == nil && judge("https://nas.local") == nil && judge("http://192.168.1.1") == nil && judge("203.0.113.7") == nil, "rented and local places")
    f = NetFacts(registry: .said, since: days(9_000), dns: true, filter: .clean, popular: 1_000)
    for s in ["https://docs.google.com/forms/x", "https://sites.google.com/x", "https://bit.ly/abc", "https://t.me/abc"] { check(judge(s, f)?.level == .unsure, "the good name of its domain says nothing: \(s)") }
    f.filter = .blocked; check(judge("https://bit.ly/abc", f)?.level == .danger, "but a bad one does")
    f = NetFacts(registry: .unknown, dns: true, filter: .absent); check(judge("https://example.com", f)?.line == "Nobody registered this name", "not registered")
    f = NetFacts(registry: .said, since: days(900), dns: true, filter: .clean)
    check(judge("https://example.com", f, page: NetPage(state: .badCertificate))?.level == .caution, "a page with a bad certificate")

    var a = NetFacts(registry: .said, dns: true, listed: .clean, tor: false)
    check(judge("8.8.8.8", a)?.level == .fine && judge("8.8.8.8") == nil, "an address on no list")
    a.listed = .quiet; check(judge("8.8.8.8", a)?.level == .unsure, "a silent list, an address")
    a.listed = .attacks; check(judge("8.8.8.8", a)?.level == .caution, "listed: caution, since addresses change hands")
    a.listed = .clean; a.tor = true; check(judge("8.8.8.8", a)?.level == .caution, "a Tor exit")
    check(judge("http://8.8.8.8/", NetFacts(listed: .clean, tor: false))?.reasons == ["Not encrypted (http)"], "an address in a plain link")
    let all: [NetVerdict.Level] = [.danger, .caution, .fine, .unsure]
    check(!all.contains { NetVerdict(level: $0, reasons: []).title.lowercased().contains("safe") }, "never called safe")

    // Every pair that can stand together fits on the line kept for it, in both languages.
    for lang in [Lang.en, .vi] {
        Lang.override = lang
        var seen = 0
        for host in ["https://vietcombank-login.xyz/", "https://example.com/", "http://example.com/"] {
            for filter in [NetFacts.Filter.clean, .blocked, .quiet, .absent, .off] { for hold in [nil, NetFacts.Hold.registry, .registrar, .ended] { for age in [nil, 0, 45, 9_000] as [Double?] { for known in [nil, 100_000] as [Int?] {
                let f = NetFacts(registry: .said, since: age.map(days), dns: true, hold: hold, filter: filter, popular: known)
                guard let v = judge(host, f) else { continue }
                let w = (v.line as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width
                seen += 1; check(w <= 376, "\(Int(w)) wide: \(v.line)")
            } } } }
        }
        for listed in [NetFacts.Listed.clean, .attacks, .proxy, .quiet, .off] { for tor in [true, false] {
            guard let v = judge("http://8.8.8.8/", NetFacts(listed: listed, tor: tor)) else { continue }
            check((v.line as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width <= 376, "too wide: \(v.line)")
        } }
        check(seen > 200, "judged \(seen)")
    }
    Lang.override = .en

    // MARK: Look-alikes
    for (host, own) in [("vietcombank-login.com", "vietcombank.com.vn"), ("vietcombank.xyz", "vietcombank.com.vn"), ("vietc0mbank.com", "vietcombank.com.vn"), ("vietconbank.com", "vietcombank.com.vn"), ("vietcombank.com.vn.example.net", "vietcombank.com.vn"),
                        ("vietcombank.example.net", "vietcombank.com.vn"), ("bidv-xacthuc.com", "bidv.com.vn"), ("momovn.com", "momo.vn"), ("paypa1.com", "paypal.com"), ("paypal.com.example.net", "paypal.com"), ("rnicrosoft.com", "microsoft.com"),
                        ("gooogle.com", "google.com"), ("googel.com", "google.com"), ("faceb00k.com", "facebook.com"), ("facebok.com", "facebook.com"), ("xn--mazon-3ve.com", nil), ("apple-verify.com", "apple.com"), ("app1e.com", "apple.com"),
                        ("tronlinks.org", "tronlink.org"), ("dichvucong-gov.com", "dichvucong.gov.vn"), ("xn--vietcombnk-n6a.com", nil)] as [(String, String?)] where own != nil {
        check(like(host) == own, "\(host) is taken for \(own!), not \(like(host) ?? "nothing")")
        check(like(host, known: true) == nil, "a well-known site is itself: \(host)")
    }
    for host in ["google.com", "www.vietcombank.com.vn", "accounts.google.com", "example.com", "finance.com", "apple-pie.com", "applepie.com", "ledger-lines.com", "bookface.com", "github.example.com", "microsoft.example.com", "tiki.com",
                 "momoshop.com", "payday.com", "claudette.com", "goggle.com", "netflow.com", "shop.example.com", "amazonia.com", "bank.com", "telegraph.com"] { check(like(host) == nil, "no look-alike: \(host), not \(like(host) ?? "")") }
    if case .site(let s)? = NetCopy.read("https://vietcombạnk.com/") { check(s.like == "vietcombank.com.vn", "a dot under a letter: \(s.like ?? "nothing")") } else { check(false, "a name with marks") }

    check(NetLikes.own(["a.ns.facebook.com.", "b.ns.facebook.com"], "facebook.com") == "facebook.com" && NetLikes.own(["a.ns.facebook.com", "ns1.example.net"], "facebook.com") == nil && NetLikes.own([], "facebook.com") == nil, "the site itself under another ending")
    check(judge("https://facebook.example", NetFacts(filter: .clean)) == nil && judge("https://facebook.it", NetFacts(filter: .clean, own: "facebook.com"))?.level == .fine && judge("https://facebook.it", NetFacts(filter: .clean))?.level == .caution, "no warning about it")

    // MARK: The list of well-known sites
    let made = "2026-12-29\n\nalpha.com\nzeta.com\n\nbeta.com\ngamma.com.vn\n\na.org\nmiddle.net\nz.org\n"
    let sites = PopularSites(try? (Data(made.utf8) as NSData).compressed(using: .lzma) as Data)
    for (s, n) in [("alpha.com", 1_000), ("zeta.com", 1_000), ("beta.com", 10_000), ("gamma.com.vn", 10_000), ("a.org", 100_000), ("middle.net", 100_000), ("z.org", 100_000)] { check(sites.among(s) == n, "\(s) among \(n)") }
    for s in ["", "alpha", "alpha.co", "lpha.com", "alpha.com\n", "2026-12-29", "zz.org", "\n"] { check(sites.among(s) == nil, "not on the list: \(s.debugDescription)") }
    check(PopularSites(nil).among("alpha.com") == nil && PopularSites(Data("x".utf8)).among("alpha.com") == nil, "no list, or a broken one")
    if let real = try? Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Clip/popular-sites.xz")) {
        let began = Date(), sites = PopularSites(real)
        check(sites.among("google.com") == 1_000 && sites.among("vietcombank.com.vn") == 100_000 && sites.among("shopee.vn") == 10_000 && sites.among("no-such-site-zz91x.com") == nil, "the real list")
        check(Date().timeIntervalSince(began) < 3, "opened quickly")
    } else { check(false, "Clip/popular-sites.xz is there") }

    // MARK: DNS over HTTPS
    check(NetReplyDNS.question(.init(name: "a.com", kind: .a)).map { [UInt8]($0) } == [0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 97, 3, 99, 111, 109, 0, 0, 1, 0, 1], "a question")
    for s in ["", "a..com", "a b.com", String(repeating: "a", count: 64) + ".com", "ä.com"] { check(NetReplyDNS.question(.init(name: s, kind: .a)) == nil, "no question: \(s)") }
    check(NetReplyDNS.read(answer(code: 0, [(5, [1, 98, 0]), (1, [203, 0, 113, 7])]), .a)?.records == ["203.0.113.7"], "an address behind another name")
    check(NetReplyDNS.read(answer(code: 0, [(16, [2, 104, 105, 1, 33])]), .txt)?.records == ["hi!"], "a text in two pieces")
    let blocked = NetReplyDNS.read(answer(code: 3, recursion: false), .a)!, absent = NetReplyDNS.read(answer(code: 3, authority: 1), .a)!
    check(blocked.blocked && !blocked.absent && absent.absent && !absent.blocked && !NetReplyDNS.read(answer(code: 0), .a)!.blocked, "blocked is not the same as absent")
    let whole = answer(code: 0, [(1, [203, 0, 113, 7]), (16, [3, 97, 98, 99])])
    for n in 0..<whole.count { _ = NetReplyDNS.read(whole.prefix(n), .a) }   // cut anywhere: no crash
    for i in 0..<whole.count { for b in [0, 63, 64, 192, 255] as [UInt8] { var d = whole; d[i] = b; _ = NetReplyDNS.read(d, .txt); _ = NetReplyDNS.read(d, .a) } }
    check(NetReplyDNS.read(Data(repeating: 255, count: 300), .a) == nil && NetReplyDNS.read(Data(), .a) == nil, "noise")

    // MARK: The lists
    let one = IPAddress.parse("8.8.4.4")!, six = IPAddress.parse("2606:4700::1111")!
    check(NetList.origin(one).name == "4.4.8.8.origin.asn.cymru.com" && NetList.attackers(one).name == "4.4.8.8.dnsbl.dronebl.org" && NetList.tor(one)?.name == "4.4.8.8.dnsel.torproject.org", "questions about an address")
    check(NetList.origin(six).name.hasSuffix(".6.0.6.2.origin6.asn.cymru.com") && NetList.attackers(six).name.hasSuffix(".6.0.6.2.dnsbl.dronebl.org") && NetList.tor(six) == nil, "and an IPv6 one")
    check(NetList.number(["1 | 8.0.0.0/8 | US | arin | x", "15169 3356 | 8.8.8.0/24 | US | arin | 2023-12-28"]) == 15169 && NetList.number(["", "x | y", "-1 | 8.0.0.0/8"]) == nil, "the narrowest network")
    check(NetList.owner(["15169 | US | arin | 2000-03-30 | GOOGLE - Google LLC, US"]) == "Google LLC" && NetList.owner(["1 | US | arin | x | JUST-A-NAME, US"]) == "JUST-A-NAME" && NetList.owner(["x"]) == nil && NetList.owner([]) == nil, "its owner")
    check(NetList.owner(["1 | US | arin | x | A - Evil\u{202E}\u{1b}[31m\nName, US"])?.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202E } == false, "a name with marks that turn the text round")
    func said(_ code: Int, _ r: [String] = []) -> NetReplyDNS { .init(code: code, recursion: true, authority: 0, records: r) }
    check(NetList.listed(said(0, ["127.0.0.13"])) == .attacks && NetList.listed(said(0, ["127.0.0.8"])) == .proxy && NetList.listed(said(0, ["127.0.0.12"])) == .clean && NetList.listed(said(3)) == .clean, "DroneBL's classes")
    check(NetList.listed(nil) == .quiet && NetList.listed(said(2)) == .quiet && NetList.listed(said(0, ["203.0.113.9"])) == .quiet && NetList.listed(said(0)) == .quiet, "a provider's own page is no answer")
    check(NetList.exit(said(0, ["127.0.0.2"])) == true && NetList.exit(said(3)) == false && NetList.exit(said(0, ["203.0.113.9"])) == nil && NetList.exit(nil) == nil, "Tor")
    check(NetList.company("NS1.Cloudflare.com.", itself: "example.com") == "Cloudflare" && NetList.company("ns-1.awsdns-02.co.uk", itself: "example.com") == "Amazon" && NetList.company("ns1.example.com", itself: "example.com") == "Its own"
          && NetList.company("ns.host.example.co.uk", itself: "example.com") == "example.co.uk" && NetList.company("evil\u{1b}[0m.com", itself: "example.com") == nil && NetList.company(nil, itself: "x") == nil, "whose DNS")
    check(NetKind.of(16509) == .cloud && NetKind.of(45899) == .home && NetKind.of(1) == nil, "kinds of networks")

    // MARK: What the registry adds
    f = NetFacts()
    func read(_ status: String) -> NetFacts { var f = NetFacts(); _ = NetAnswer.read(Data(#"{"ldhName":"example.com","status":\#(status)}"#.utf8), for: .domain("example.com"), into: &f); return f }
    check(read(#"["client transfer prohibited"]"#).locked == true && read(#"["active"]"#).locked == false && read("7").locked == nil, "the transfer lock")
    check(read(#"["server hold"]"#).hold == .registry && read(#"["clientHold"]"#).hold == .registrar && read(#"["pending delete"]"#).hold == .ended && read(#"["ok"]"#).hold == nil, "suspended")
    func complaints(_ mail: String) -> String? {
        var f = NetFacts()
        _ = NetAnswer.read(Data(#"{"startAddress":"8.8.8.0","endAddress":"8.8.8.255","events":[{"eventAction":"registration","eventDate":"2014-03-14T00:00:00Z"}],"entities":[{"roles":["registrant"],"entities":[{"roles":["abuse"],"vcardArray":["vcard",[["email",{},"text","\#(mail)"]]]}]}]}"#.utf8), for: .address("8.8.8.8"), into: &f)
        check(f.given != nil, "when it was given out")
        return f.abuse
    }
    check(complaints("abuse@example.com") == "abuse@example.com" && complaints("call us now <x>") == nil, "where to complain")
}
