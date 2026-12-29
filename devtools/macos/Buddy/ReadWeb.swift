import Foundation

// Small readings shared by the headlines (BuddyOutside.swift) and the reader: the names of signs, web addresses, dates. Pure.

enum WebText {
    static let latin: [String: String] = {
        let names = "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml"
        var out = Dictionary(uniqueKeysWithValues: names.split(separator: " ").enumerated().map { (String($1), String(UnicodeScalar(UInt8(160 + $0)))) })
        for (n, c) in [("ndash", "–"), ("mdash", "—"), ("lsquo", "‘"), ("rsquo", "’"), ("ldquo", "“"), ("rdquo", "”"), ("hellip", "…"), ("bull", "•"), ("euro", "€"), ("trade", "™")] { out[n] = c }
        return out
    }()

    /// Only web addresses are ever opened.
    static func link(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), let k = u.scheme?.lowercased(), k == "https" || k == "http", u.host?.isEmpty == false, u.user == nil else { return nil }
        return u
    }

    /// As the feeds and the pages write it.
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

    /// The papers whose picture server cuts to any size asked for: /zoom/WIDTH_HEIGHT/, /thumb_w/WIDTH/.
    static func zooms(_ host: String) -> Bool { ["tuoitre.vn", "thanhnien.vn", "vtv.vn", "mediacdn.vn", "cafefcdn.com", "cafebizcdn.vn", "kenh14cdn.com"].contains { host == $0 || host.hasSuffix("." + $0) } }
    /// The addresses to try for a picture as wide as the reader: the paper's own cut first, the one in the page last.
    static func wide(_ url: String) -> [String] {
        guard var c = URLComponents(string: url), let host = c.host, zooms(host) else { return [url] }
        let p = c.percentEncodedPath.replacing(#/^\/(?:thumb_w\/\d+\/|zoom\/\d+_\d+\/)?([0-9a-f]{10,}\/)/#) { "/thumb_w/1200/\($0.1)" }
        guard p != c.percentEncodedPath else { return [url] }
        c.percentEncodedPath = p
        return c.string.map { [$0, url] } ?? [url]
    }
}
