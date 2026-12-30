import Foundation

// What a copied address or link is (Clip/NetInfo.swift) and what is asked about it (Clip/NetLookup.swift). Every answer here is made
// up: nothing touches the network, and each question that would have left is written down and looked at.

private let hour = 3600.0
private func address(_ s: String) -> IPAddress? { IPAddress.parse(s) }
private func site(_ s: String) -> NetSite? { if case .site(let x)? = NetCopy.read(s) { x } else { nil } }
private func labels(_ c: NetCard) -> [String] { c.rows.map(\.label) }
private func value(_ c: NetCard, _ label: String) -> String? { (c.rows + c.more).first { $0.label == label }?.value }

/// Stands for the network, and remembers what it was asked.
private final class Wires: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []
    var said: [String] { lock.withLock { asked } }
    func note(_ s: String) { lock.withLock { asked.append(s) } }
}
private let list = #"{"services":[[["com","net"],["https://registry.example/com/v1/"]],[["uk"],["http://plain.example/","https://uk.example/rdap"]],[["mg"],["http://only-plain.example/"]]]}"#
private let fours = #"{"services":[[["8.0.0.0/8"],["https://wide.example/"]],[["8.8.0.0/16"],["https://near.example/rdap/"]]]}"#
private let sixes = #"{"services":[[["2600::/12"],["https://six.example/"]]]}"#
private let domain = #"{"ldhName":"EXAMPLE.COM","events":[{"eventAction":"registration","eventDate":"1995-08-14T04:00:00Z"},{"eventAction":"expiration","eventDate":"2027-08-13T04:00:00Z"}],"entities":[{"roles":["registrar"],"vcardArray":["vcard",[["version",{},"text","4.0"],["fn",{},"text","Made Up\u0007 Registrar\nInc."]]]}]}"#
private let network = #"{"startAddress":"8.8.8.0","endAddress":"8.8.8.255","name":"MADE-UP","entities":[{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","A Person"],["kind",{},"text","individual"]]]},{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","Made Up LLC"],["kind",{},"text","org"],["adr",{"label":"1 Road\nTown\nUnited States"},"text",["","","","","","",""]]]]}]}"#

@MainActor private func pure() {
    // MARK: Addresses
    for (s, kind) in [("8.8.8.8", IPAddress.Kind.open), ("10.1.2.3", .own), ("172.16.0.1", .own), ("172.32.0.1", .open), ("192.168.1.10", .own), ("127.0.0.1", .mac), ("0.0.0.0", .everywhere),
                      ("100.64.0.1", .carrier), ("100.128.0.1", .open), ("169.254.10.1", .link), ("203.0.113.7", .sample), ("192.0.2.1", .sample), ("198.51.100.9", .sample), ("198.18.0.1", .trial),
                      ("224.0.0.251", .many), ("255.255.255.255", .all), ("250.1.1.1", .spare), ("::1", .mac), ("fe80::1", .link), ("fe80::1%en0", .link), ("fd12:3456::1", .own), ("ff02::1", .many),
                      ("2001:db8::1", .sample), ("2606:4700::1111", .open), ("2002:a00:1::", .bridge), ("4000::1", .spare), ("::ffff:10.0.0.1", .own), ("::ffff:8.8.8.8", .open), ("64:ff9b::10.0.0.1", .own),
                      ("10.0.0.0/8", .own), ("203.0.113.0/24", .sample), ("8.8.8.0/24", .open), ("0.0.0.0/0", .mixed), ("100.0.0.0/8", .mixed), ("2001:db8::/32", .sample), ("::/0", .mixed)] {
        check(address(s)?.kind == kind, "\(s) is \(kind), not \(address(s).map { "\($0.kind)" } ?? "nothing")")
    }
    for s in ["1.2.3", "1.2.3.4.5", "256.1.1.1", "1.2.3.04", "125.000.000.000", "1.2.3.4:99999", "1.2.3.4/33", "1.2.3.4/", "1.2.3.4:", "a::b", "std::x", "::", "12:30:45", "1.2.3.4 5", "Dev Buddy", "",
              "[1.2.3.4]", "[::1]x", "1.2.3.4/8:80", "2001:db8::/129", "+1.2.3.4", "१.2.3.4"] { check(address(s) == nil, "not an address: \(s)") }
    check(address(" 203.0.113.7:8080\n")?.port == 8080 && address("[2001:db8::1]:443")?.port == 443 && address("[2001:db8::1]:443")?.text == "2001:db8::1", "with a port")
    check(address("8.8.8.8:53")?.ask == .address("8.8.8.8") && address("[2606:4700::1111]:443")?.ask == .address("2606:4700::1111"), "the port is not asked about")
    check(address("::ffff:8.8.8.8")?.ask == .address("8.8.8.8"), "the IPv4 address inside is what is asked about")
    check(address("8.8.8.8")?.reverse == "8.8.8.8.in-addr.arpa" && address("1.2.3.4")?.reverse == "4.3.2.1.in-addr.arpa", "reverse, IPv4")
    check(address("2001:db8::1")?.reverse == "1.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.0.8.b.d.0.1.0.0.2.ip6.arpa", "reverse, IPv6")
    let range = NetCard.make(.address(address("10.1.2.3/8")!, link: false, plain: false), nil)
    check(value(range, "Range") == "10.0.0.0 – 10.255.255.255" && value(range, "Kind") == "Private, at home or at work", "a range: \(range.rows)")

    // MARK: Links
    for (s, main) in [("https://kb.example.co.uk/a?b=c#d", "example.co.uk"), ("http://example.com", "example.com"), ("https://a.b.c.example.com:8443/x", "example.com"), ("https://www.example.com.vn/", "example.com.vn"),
                      ("https://shop.example.vn", "example.vn"), ("https://EXAMPLE.com./x", "example.com"), ("https://name:x@example.com/", "example.com"), ("https://bank.example.org@evil.example.net/", "example.net"),
                      ("https://evil.example.net\\@bank.example.org/", "example.net"), ("https://co.uk", "co.uk"), ("https://a.example.co.jp/", "example.co.jp"), ("https://a.b.example.de/", "example.de")] {
        check(site(s)?.domain == main, "\(s) → \(main), not \(site(s)?.domain ?? "nothing")")
    }
    for s in ["https://", "https://exa mple.com", "example.com", "ftp://example.com", "https://a..com/", "https://exa%6Dple.com/", "https://example.com:port/", "https://-", "see https://example.com now"] { check(site(s)?.ask == nil, "nothing to ask: \(s)") }
    check(site("https://bücher.example.com/")?.host == "xn--bcher-kva.example.com" && site("https://xn--bcher-kva.com/")?.domainShown == "bücher.com", "a name with other letters, both ways")
    check(site("https://tiếngviệt.vn/")?.twin == nil && site("https://xn--bcher-kva.com/")?.twin == nil && site("https://пример.com")?.twin == nil, "other letters alone are no warning")
    check(site("https://аррӏе.com/")?.twin == "apple.com" && site("https://exаmple.com/")?.twin == "example.com", "a name that looks like another")
    check(NetNames.unpuny("") == nil && NetNames.unpuny("99999999999") == nil && NetNames.unpuny("a-!") == nil, "broken punycode")
    // An address in a link, also written as one number.
    for s in ["http://127.1/", "http://2130706433/x", "http://0x7f000001/", "http://localhost:3000/a", "http://app.localhost/", "http://192.168.1.1/admin", "http://[::1]:3000/"] { check(NetCopy.read(s) != nil && NetCopy.read(s)?.ask == nil, "a place on this Mac or network: \(s)") }
    check(NetCopy.read("http://8.8.8.8:99/secret?x=1")?.ask == .address("8.8.8.8"), "an address in a link")

    // MARK: What never leaves
    for s in ["https://nas.local/x", "https://api.svc.internal/", "https://router/", "https://wiki.corp/", "https://x.test/", "https://me.github.io/", "https://abc.trycloudflare.com/", "10.0.0.1", "203.0.113.7", "100.64.0.1:22",
              "fd00::1", "192.168.0.0/16", "0.0.0.0/0", "Dev Buddy", "a@example.com"] { check(NetCopy.read(s)?.ask == nil, "never asked: \(s)") }
    for s in ["https://admin:Fak3Passw0rd@example.com/", "https://example.com/?api_key=sk-" + "a1FAKE" + String(repeating: "fake0", count: 8)] { check(!CopySecret.suspects(s).isEmpty, "a secret in a link comes first: \(s.prefix(30))") }
    check(CopySecret.suspects("fe80::1%en0").isEmpty && !CopySecret.suspects("Fake!Pass2026").isEmpty, "an address is no password")

    for (s, name) in [("192.168.1.1", "IP address"), ("192.168.100.200", "IP address"), ("10.0.0.0/8", "IP range"), ("125.000.000.000", "Number")] {
        check(CopyWhat.text(s, decoded: nil, found: [], target: "vi", language: { _ in nil }).name == name, "\(s) is called \(name)")
    }

    // MARK: The card
    let now = ISO8601DateFormatter().date(from: "2026-12-30T00:00:00Z")!
    func card(_ s: String, _ f: NetFacts? = nil) -> NetCard { NetCard.make(NetCopy.read(s)!, f, now: now) }
    check(card("https://kb.example.co.uk/x").rows == [.init(label: "Main domain", value: "example.co.uk"), .init(label: "Full name", value: "kb.example.co.uk")], "a link, before anybody asked")
    check(card("https://www.example.com/x").rows.count == 1, "www says nothing")
    check(card("https://exаmple.com/").rows.first?.value.hasPrefix("xn--") == true && card("https://exаmple.com/").rows.count == 1, "a double is shown as the network writes it")
    var f = NetFacts(registry: .said, registrar: "Made Up", since: now.addingTimeInterval(-5 * 86_400), until: now.addingTimeInterval(400 * 86_400), address: "203.0.113.7", dns: true)
    f.runBy = "Made Up Hosting"
    var c = card("https://a.example.com/", f)
    check(labels(c) == ["Main domain", "Registered", "Served by"] && c.more.map(\.label) == ["Registered with", "Expires", "Its IP address", "Full name"] && !c.again == false, "a link, answered, but the list of bad sites silent: ask again \(c)")
    f.filter = .clean; f.dnsBy = "Cloudflare"; f.noMail = true; f.locked = true; f.popular = 10_000
    c = card("https://a.example.com/", f)
    check(!c.again && value(c, "DNS by") == "Cloudflare" && value(c, "E-mail by") == "It takes no e-mail" && value(c, "Transfer lock") == "On" && value(c, "How well known") == "Among the 10,000 best known", "the rest: \(c.more)")
    check(value(c, "Registered") == "25 Dec 2026, 5 days ago", "a day: \(value(c, "Registered") ?? "")")
    f.since = now.addingTimeInterval(-9000 * 86_400); f.until = now.addingTimeInterval(3 * 86_400)
    c = card("https://a.example.com/", f)
    check(labels(c) == ["Main domain", "Expires", "Served by"] && c.more.first?.label == "Registered", "about to expire comes first")
    c = card("https://example.vn/", NetFacts(registry: .closed, address: "203.0.113.7", dns: true, runBy: "Made Up", filter: .clean))
    check(labels(c) == ["Main domain", "Registered", "Served by"] && value(c, "Registered") == ".vn does not publish it" && c.rows[1].words && !c.again, "an ending without a public registry: \(c)")
    // As many lines, by the same names, before, during and after: nothing moves.
    for s in ["https://example.com/", "8.8.8.8"] {
        let waiting = NetCard.make(NetCopy.read(s)!, nil, waiting: true, now: now)
        check(labels(waiting) == labels(card(s, NetFacts())) && waiting.rows.count == 3, "nothing moves: \(s)")
        check(card(s, NetFacts()).again && card(s, NetFacts()).rows.dropFirst(s.hasPrefix("h") ? 1 : 0).allSatisfy(\.words), "nothing answered: said in its place, and nothing to copy")
    }
}

@MainActor private func asking() async {
    let wires = Wires()
    var time = 0.0
    func made(_ patience: Double = 1, get: (@Sendable (URL) async -> NetReply)? = nil, dns: (@Sendable (NetQuestion) async -> [String]?)? = nil, quad: (@Sendable (NetQuestion, Bool) async -> NetReplyDNS?)? = nil) -> NetLookup {
        NetLookup(wires: NetWires(get: { url in
            wires.note(url.absoluteString)
            if let get { return await get(url) }
            switch url.absoluteString {
            case "https://data.iana.org/rdap/dns.json": return .ok(Data(list.utf8))
            case "https://data.iana.org/rdap/ipv4.json": return .ok(Data(fours.utf8))
            case "https://data.iana.org/rdap/ipv6.json": return .ok(Data(sixes.utf8))
            case "https://registry.example/com/v1/domain/example.com": return .ok(Data(domain.utf8))
            case "https://near.example/rdap/ip/8.8.8.8": return .ok(Data(network.utf8))
            default: return .missing
            }
        }, dns: { q in wires.note("dns \(q.kind) \(q.name)"); return if let dns { await dns(q) } else { q.kind == .name ? ["one.example.net."] : q.kind == .a ? ["203.0.113.9", "203.0.113.8"] : q.kind == .ns ? ["b.ns.cloudflare.com", "a.ns.cloudflare.com"] : q.kind == .mx ? ["00000 "] : [] } },
        quad: { q, filtered in
            wires.note("quad \(filtered ? "filtered" : "open") \(q.kind) \(q.name)")
            if let quad { return await quad(q, filtered) }
            func said(_ r: [String]) -> NetReplyDNS { .init(code: 0, recursion: true, authority: 0, records: r) }
            switch q.name {
            case "example.com", "example.vn", "example.mg": return said(["8.8.4.4"])
            case "4.4.8.8.origin.asn.cymru.com", "8.8.8.8.origin.asn.cymru.com": return said(["64500 | 8.8.0.0/16 | US | arin | 2023-12-28"])
            case "AS64500.asn.cymru.com": return said(["64500 | US | arin | 2000-03-30 | MADE-UP - Made Up Hosting, US"])
            default: return .init(code: 3, recursion: true, authority: 1)
            }
        }),
        patience: patience, clock: { time }, popular: { $0 == "example.com" ? 1_000 : nil })
    }
    // The whole link has a path, a query, a user name and a host of its own: only the main domain is in any question.
    var look = made()
    let ask = NetCopy.read("https://someone@private-host.example.com:8443/hidden/path?token=abc#part")!.ask!
    var f = await look.look(ask)
    check(Set(wires.said) == ["https://data.iana.org/rdap/dns.json", "https://registry.example/com/v1/domain/example.com", "dns a example.com", "dns ns example.com", "dns mx example.com",
                               "quad filtered a example.com", "quad open txt 4.4.8.8.origin.asn.cymru.com", "quad open txt AS64500.asn.cymru.com"], "asked: \(wires.said)")
    check(f.registry == .said && f.registrar == "Made Up Registrar Inc." && f.address == "8.8.4.4" && f.filter == .clean && f.runBy == "Made Up Hosting" && f.dnsBy == "Cloudflare" && f.noMail && f.popular == 1_000 && f.since != nil && f.until != nil, "read: \(f)")
    let before = wires.said.count
    _ = await look.look(ask)
    check(wires.said.count == before && look.remembered(ask) == f, "asked once")
    time = hour + 1
    check(look.remembered(ask) == nil, "forgotten after an hour")
    _ = await look.look(ask)
    check(wires.said.count == before * 2 - 1, "the list of registries is kept for a day")
    let both = made(), n = wires.said.count
    async let a = both.look(ask), b = both.look(ask)
    _ = await (a, b)
    check(wires.said.count == n + before, "two at once are one")

    f = await look.look(.address("8.8.8.8"))
    check(f.owner == "Made Up LLC" && f.country == "United States" && f.network == "MADE-UP" && f.range == "8.8.8.0 – 8.8.8.255" && f.name == "one.example.net", "an address, and no person's name: \(f)")
    check(f.runBy == "Made Up Hosting" && f.listed == .clean && f.tor == false && wires.said.contains("quad open a 8.8.8.8.dnsbl.dronebl.org") && wires.said.contains("quad open a 8.8.8.8.dnsel.torproject.org"), "its network and the lists")
    check(wires.said.contains("dns name 8.8.8.8.in-addr.arpa") && wires.said.contains("https://near.example/rdap/ip/8.8.8.8"), "the nearest range is in charge")
    f = await look.look(.domain("missing.com")); check(f.registry == .unknown, "not registered")
    f = await look.look(.domain("example.vn")); check(f.registry == .closed && f.address != nil && !wires.said.contains { $0.contains("example.vn") && $0.hasPrefix("http") }, "nobody to ask about .vn")
    f = await look.look(.domain("example.mg")); check(f.registry == .closed && !wires.said.contains { $0.hasPrefix("http:") }, "never over plain http")

    // MARK: Bad sites
    func bad(_ filtered: NetReplyDNS?, _ open: NetReplyDNS?) async -> NetFacts { await made(quad: { q, f in q.name == "example.com" ? f ? filtered : open : nil }).look(ask) }
    let blocked = NetReplyDNS(code: 3, recursion: false, authority: 0), absent = NetReplyDNS(code: 3, recursion: true, authority: 1), there = NetReplyDNS(code: 0, recursion: true, authority: 0, records: ["8.8.4.4"])
    f = await bad(blocked, there); check(f.filter == .blocked && f.address == "8.8.4.4", "on the list")
    f = await bad(blocked, absent); check(f.filter == .absent, "the filter alone is not enough: nobody knows the name")
    f = await bad(blocked, nil); check(f.filter == .quiet, "not confirmed: nothing is said")
    f = await bad(absent, there); check(f.filter == .absent, "no such name")
    f = await bad(.init(code: 2, recursion: true, authority: 0), there); check(f.filter == .quiet && f.address == "203.0.113.8", "trouble there: not known")
    // A public name that points into a private network: that address stays here.
    let sofar = wires.said.count
    f = await bad(.init(code: 0, recursion: true, authority: 0, records: ["192.168.1.7"]), nil)
    check(f.address == "192.168.1.7" && f.runBy == nil && !wires.said.dropFirst(sofar).contains { $0.contains("7.1.168.192") }, "a private address is never asked about")

    // MARK: Late and broken
    let start = Date()
    look = made(0.2, get: { _ in await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume(returning: .silent) } } }, dns: { _ in try? await Task.sleep(for: .seconds(3)); return ["203.0.113.1"] },
                quad: { _, _ in try? await Task.sleep(for: .seconds(3)); return nil })
    f = await look.look(ask)
    check(f == NetFacts(popular: 1_000) && Date().timeIntervalSince(start) < 1.5 && look.remembered(ask) == nil, "too late: not waited for, not kept")
    for (what, body) in [("a page", "<html>sign in to the wifi</html>"), ("nothing", ""), ("a list", "[1,2]"), ("an empty object", "{}"), ("odd shapes", #"{"services":[[[]],[["com"]],[["com"],[]]]}"#)] {
        look = made(get: { _ in .ok(Data(body.utf8)) }, dns: { _ in nil }, quad: { _, _ in nil })
        f = await look.look(ask); check(f.registry != .said && f.address == nil, "broken: \(what)")
    }
    for (what, body) in [("another domain", #"{"ldhName":"other.com","events":[{"eventAction":"registration","eventDate":"1995-08-14"}]}"#), ("wrong types", #"{"ldhName":7,"events":"x","entities":[1]}"#)] {
        look = made(get: { $0.host == "data.iana.org" ? .ok(Data(list.utf8)) : .ok(Data(body.utf8)) })
        f = await look.look(ask); check(f.registry == .quiet && f.since == nil, "not about it: \(what)")
    }
    look = made(get: { $0.host == "data.iana.org" ? .ok(Data(list.utf8)) : .ok(Data(#"{"ldhName":"example.com","events":[{"eventAction":"registration","eventDate":"soon"}],"entities":[{"roles":["registrar"],"vcardArray":["vcard",[["fn"]]]}]}"#.utf8)) })
    f = await look.look(ask); check(f.registry == .said && f.since == nil && f.registrar == nil, "half an answer is half an answer")
    look = made(dns: { _ in ["bad\u{1b}[31m name"] })
    f = await look.look(.address("8.8.8.8")); check(f.name == nil, "a name with control characters is left out")

    // MARK: Quad9 off
    var on = false
    look = made(); look.quad9 = { on }
    let quiet = wires.said.count
    f = await look.look(ask)
    check(f.filter == .off && f.registry == .said && f.address == "203.0.113.8" && f.runBy == nil && !NetCard.make(NetCopy.read("https://example.com")!, f).again, "the rest is still looked up: \(f)")
    check(NetVerdict.of(NetCopy.read("https://example.com")!, f)?.level == .unsure && NetVerdict.of(NetCopy.read("https://example.com")!, f)?.line.contains("Quad9 is off") == true, "never called fine when it was not asked")
    f = await look.look(.address("8.8.8.8")); check(f.listed == .off && f.tor == nil && f.owner == "Made Up LLC", "an address too")
    check(!wires.said.dropFirst(quiet).contains { $0.hasPrefix("quad") }, "nothing went to Quad9")
    on = true; look.forget(); f = await look.look(ask); check(f.filter == .clean, "switched on: asked again")

    // MARK: By itself
    look = made()
    check(!look.mayByItself(saving: true), "not in Low Power Mode")
    check((0..<NetLookup.perMinute).allSatisfy { _ in look.mayByItself(saving: false) } && !look.mayByItself(saving: false), "so many in a minute")
    time += 61; check(look.mayByItself(saving: false), "and again a minute later")
}

func netTests() {
    var done = false
    Task { @MainActor in pure(); trustTests(); await asking(); await pageTests(); done = true }
    while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
}
