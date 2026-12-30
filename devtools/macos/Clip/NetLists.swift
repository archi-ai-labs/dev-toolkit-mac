import Foundation

// What is asked of the lists of bad sites and of attackers, and how their answers read. All of it goes to one place, Quad9 (Switzerland,
// not for profit; it keeps no address of who asks), encrypted (DNS over HTTPS, RFC 8484), and never through this network's own DNS: some
// providers answer names they block with an address of their own. Quad9 passes the question about an address on to Team Cymru (whose
// network), DroneBL (attackers, open proxies) and the Tor Project (exits), which see Quad9 and not this Mac. All four are free and
// without an account; DroneBL allows it for everybody. Spamhaus, SANS ISC and Stop Forum Spam do not fit an app given to others.
// Pure and tested (Tests/Copy/trust.swift); NetLookup.swift sends.

/// One DNS answer, as far as it is needed.
struct NetReplyDNS: Equatable, Sendable {
    var code: Int, recursion: Bool, authority: Int
    var records: [String] = []

    /// Quad9 says "no such name" for a bad site too, but then without the zone's word for it and without recursion.
    var blocked: Bool { code == 3 && !recursion && authority == 0 }
    var absent: Bool { code == 3 && !blocked }

    /// The question as bytes; nil when the name cannot be one.
    static func question(_ q: NetQuestion) -> Data? {
        var d = Data([0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0])
        guard !q.name.isEmpty, q.name.utf8.count <= 250 else { return nil }
        for label in q.name.split(separator: ".", omittingEmptySubsequences: false) {
            guard (1...63).contains(label.utf8.count), label.utf8.allSatisfy({ $0 > 32 && $0 < 127 }) else { return nil }
            d.append(UInt8(label.utf8.count)); d.append(contentsOf: label.utf8)
        }
        return d + [0, 0, UInt8(q.kind.rawValue), 0, 1]
    }
    /// Reads an answer to `kind`. nil: broken, or no answer at all.
    static func read(_ data: Data, _ kind: NetQuestion.Kind) -> NetReplyDNS? {
        let b = [UInt8](data)
        func two(_ i: Int) -> Int { Int(b[i]) << 8 | Int(b[i + 1]) }
        guard b.count >= 12, b.count <= 65_535, b[2] & 0x80 != 0 else { return nil }
        /// The place after a name. Only skipped: nothing here needs a name packed into another.
        func past(_ i: Int) -> Int? {
            var i = i
            while i < b.count {
                if b[i] == 0 { return i + 1 }
                if b[i] >= 192 { return i + 2 <= b.count ? i + 2 : nil }
                guard b[i] < 64 else { return nil }
                i += Int(b[i]) + 1
            }
            return nil
        }
        var at = 12, out = NetReplyDNS(code: Int(b[3] & 15), recursion: b[3] & 0x80 != 0, authority: two(8))
        for _ in 0..<two(4) { guard let n = past(at), n + 4 <= b.count else { return nil }; at = n + 4 }
        for _ in 0..<min(two(6), 60) {
            guard let n = past(at), n + 10 <= b.count else { return nil }
            let size = two(n + 8), from = n + 10
            guard from + size <= b.count else { return nil }
            if two(n) == Int(kind.rawValue), let s = NetQuestion.text(Data(b[from..<(from + size)]), kind) { out.records.append(s) }
            at = from + size
        }
        return out
    }
}

extension NetQuestion {
    /// One record as text; the names in it must not be packed (the system's DNS unpacks them).
    static func text(_ d: Data, _ kind: Kind) -> String? {
        func name(_ d: Data) -> String? {
            var out: [String] = [], b = [UInt8](d)[...]
            while let n = b.popFirst(), n > 0 {
                guard n < 64, b.count >= Int(n), let s = String(bytes: b.prefix(Int(n)), encoding: .utf8) else { return nil }
                out.append(s); b = b.dropFirst(Int(n))
            }
            return out.joined(separator: ".")
        }
        switch kind {
        case .a: return d.count == 4 ? IPAddress.text(d.reduce(0) { $0 << 8 | UInt128($1) }, false) : nil
        case .aaaa: return d.count == 16 ? IPAddress.text(d.reduce(0) { $0 << 8 | UInt128($1) }, true) : nil
        case .name, .ns: return name(d)
        case .mx: return d.count < 3 ? nil : name(d.dropFirst(2)).map { String(format: "%05d ", Int(d[d.startIndex]) << 8 | Int(d[d.startIndex + 1])) + $0 }   // sorts by who comes first
        case .txt:
            var out = [UInt8](), b = [UInt8](d)[...]
            while let n = b.popFirst() { guard b.count >= Int(n) else { return nil }; out += b.prefix(Int(n)); b = b.dropFirst(Int(n)) }
            return String(bytes: out, encoding: .utf8)
        }
    }
}

/// What kind of network an address is in, for the ones that are certain; nothing is guessed about the rest.
enum NetKind: Equatable, Sendable {
    case cloud, shield, home
    // Numbers looked up at Team Cymru on 2026-12-30.
    private static let clouds: Set<Int> = [16509, 14618, 396982, 8075, 14061, 62567, 24940, 16276, 63949, 20473, 45102, 132203, 31898, 51167, 12876, 60781, 9009, 197540, 36351, 53667, 63737, 131353, 140810]
    private static let shields: Set<Int> = [13335, 54113, 20940, 16625]
    private static let homes: Set<Int> = [45899, 7552, 24086, 18403, 131429, 7922, 7018, 21928, 22394, 20057, 3320, 3215, 2856, 9506, 7545, 55836, 45609, 9808, 17676, 4766, 3462]
    static func of(_ number: Int) -> NetKind? { clouds.contains(number) ? .cloud : shields.contains(number) ? .shield : homes.contains(number) ? .home : nil }
    var word: String {
        switch self {
        case .cloud: L("Rented servers", "Máy chủ cho thuê")
        case .shield: L("Stands in front of other servers", "Đứng trước máy chủ khác (CDN)")
        case .home: L("An Internet provider, often homes and phones", "Nhà mạng, thường là mạng gia đình hoặc di động")
        }
    }
}

enum NetList {
    static func origin(_ a: IPAddress) -> NetQuestion { .init(name: a.reverse.replacingOccurrences(of: a.v6 ? ".ip6.arpa" : ".in-addr.arpa", with: a.v6 ? ".origin6.asn.cymru.com" : ".origin.asn.cymru.com"), kind: .txt) }
    static func network(_ number: Int) -> NetQuestion { .init(name: "AS\(number).asn.cymru.com", kind: .txt) }
    static func attackers(_ a: IPAddress) -> NetQuestion { .init(name: a.reverse.replacingOccurrences(of: a.v6 ? ".ip6.arpa" : ".in-addr.arpa", with: ".dnsbl.dronebl.org"), kind: .a) }
    static func tor(_ a: IPAddress) -> NetQuestion? { a.v6 ? nil : .init(name: a.reverse.replacingOccurrences(of: ".in-addr.arpa", with: ".dnsel.torproject.org"), kind: .a) }

    /// "15169 | 8.8.8.0/24 | US | arin | 2023-12-28", of the narrowest range.
    static func number(_ records: [String]) -> Int? {
        records.compactMap { r -> (Int, Int)? in
            let part = r.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard part.count >= 2, let n = part[0].split(separator: " ").first.flatMap({ Int($0) }), n > 0, n <= 4_294_967_295 else { return nil }
            return (part[1].split(separator: "/").last.flatMap { Int($0) } ?? 0, n)
        }.max { $0.0 < $1.0 }?.1
    }
    /// "15169 | US | arin | 2000-03-30 | GOOGLE - Google LLC, US" → Google LLC
    static func owner(_ records: [String]) -> String? {
        guard let r = records.first, case let part = r.split(separator: "|", maxSplits: 4).map({ $0.trimmingCharacters(in: .whitespaces) }), part.count == 5 else { return nil }
        var s = part[4]
        if let cut = s.range(of: " - ") { s = String(s[cut.upperBound...]) }
        if s.range(of: #", [A-Z]{2}$"#, options: .regularExpression) != nil { s = String(s.dropLast(4)) }
        return NetAnswer.clean(s)
    }
    /// DroneBL's classes. An open DNS server or one it is not sure about is no reason to warn.
    static func listed(_ r: NetReplyDNS?) -> NetFacts.Listed {
        guard let r else { return .quiet }
        if r.code == 3 { return .clean }
        let kinds = Set(r.records.compactMap { $0.hasPrefix("127.0.0.") ? Int($0.dropFirst(8)) : nil })
        guard r.code == 0, !kinds.isEmpty else { return .quiet }
        return !kinds.isDisjoint(with: [3, 5, 6, 7, 13, 15, 16, 17]) ? .attacks : !kinds.isDisjoint(with: [8, 9, 10, 11, 14, 19]) ? .proxy : .clean
    }
    static func exit(_ r: NetReplyDNS?) -> Bool? { r.flatMap { $0.code == 3 ? false : $0.code == 0 && $0.records.contains("127.0.0.2") ? true : nil } }

    // MARK: Whose DNS, whose e-mail

    private static let companies: [(String, String)] = [
        ("cloudflare.com", "Cloudflare"), ("cloudflare.net", "Cloudflare"), ("google.com", "Google"), ("googlemail.com", "Google"), ("googledomains.com", "Google"), ("outlook.com", "Microsoft"), ("azure-dns.com", "Microsoft"),
        ("azure-dns.net", "Microsoft"), ("azure-dns.org", "Microsoft"), ("azure-dns.info", "Microsoft"), ("microsoft.com", "Microsoft"), ("amazonaws.com", "Amazon"), ("akam.net", "Akamai"), ("nsone.net", "NS1"), ("ultradns.com", "UltraDNS"),
        ("ultradns.net", "UltraDNS"), ("domaincontrol.com", "GoDaddy"), ("registrar-servers.com", "Namecheap"), ("dnsimple.com", "DNSimple"), ("digitalocean.com", "DigitalOcean"), ("vercel-dns.com", "Vercel"), ("wixdns.net", "Wix"),
        ("pphosted.com", "Proofpoint"), ("mimecast.com", "Mimecast"), ("protonmail.ch", "Proton"), ("messagingengine.com", "Fastmail"), ("zoho.com", "Zoho"), ("icloud.com", "Apple"), ("yandex.net", "Yandex"),
    ]
    /// The company behind a server's name, or that name's main domain.
    static func company(_ host: String?, itself domain: String) -> String? {
        guard var h = host?.lowercased() else { return nil }
        while h.hasSuffix(".") { h.removeLast() }
        guard !h.isEmpty, h.utf8.count <= 253, h.contains("."), h.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0) }) else { return nil }
        if h.contains(".awsdns-") { return "Amazon" }
        if let known = companies.first(where: { h == $0.0 || h.hasSuffix("." + $0.0) }) { return known.1 }
        let main = NetNames.main(h.split(separator: "."))
        return main == domain ? L("Its own", "Tự quản lý") : main
    }
}
