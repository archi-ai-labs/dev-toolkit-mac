import Foundation

/// A machine value found in selected text, turned into readable rows.
struct Decoded: Equatable {
    struct Row: Equatable {
        var label: String
        var value: String
        /// Words in place of a value (nobody publishes it, still on its way): paler, and nothing to copy.
        var words = false
    }
    var kind: String      // shown in the panel header, e.g. "Timestamp (seconds)"
    var rows: [Row]
    var copy: String      // what ↩ / ⌘C copies
    var copyLabel: String // "local time", "payload"…
    /// One explorer page. `target` names what it shows ("Wallet", "Transaction", "Block #N"): the panel draws
    /// one line per target with its network buttons.
    struct Link: Equatable {
        var target: String   // what it opens ("Wallet", "File"): one line per target in the panel
        var title: String    // the button ("Tronscan · mainnet", "Cursor")
        var url: String      // http(s) opens the browser; cursor:// opens the editor; reveal:<path> shows it in Finder
        var key: String? = nil     // a letter that opens it from the panel (O, N…)
        var symbol: String = "globe"   // SF Symbol before the title: globe means a web page
        var isWeb: Bool { url.hasPrefix("http") }
    }
    var links: [Link] = [] // opened only on click, never fetched by the app
    var caution: String?   // a warning shown under the links (e.g. this could be a private key)
    var swatch: [Double]?  // r, g, b, a in 0…1: a colour sample above the values
    var autoOpen = false   // structured data (JSON, an object): open the panel at once instead of the small button
}

/// Recognises timestamps, Mongo ObjectIds, TRON addresses and hashes, JWTs, JSON, Base64 and percent-encoding in a selection.
/// The translate hotkey (⌃⇧T T) shows these rows instead of a translation: a timestamp has nothing to translate.
/// Pure and offline; the checks are strict so ordinary words and numbers still go to translation.
enum SelectionDecode {
    /// Rules the user can switch off in Settings, by stable id. The built-in decoders above JSON are always on.
    static let optionalRules = [TronDecode.addressRule, TronDecode.hashRule, DevDecode.pathRule, DevDecode.dateRule,
                                DevDecode.colorRule, DevDecode.objectRule]

    static func decode(_ raw: String, now: Date = Date(), zone: TimeZone = .current, disabled: Set<String> = []) -> Decoded? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.utf8.count <= 200_000 else { return nil }
        let f = Formats(now: now, zone: zone)
        // TRON rules run before Base64: a T… address and 64 hex both pass its character check.
        func on(_ r: DecodeRule) -> Bool { !disabled.contains(r.id) }
        // In order: the first that recognises the text wins. Base64 is near the end: many values pass its check.
        let steps: [() -> Decoded?] = [
            { objectId(s, f) }, { timestamp(s, f) },
            { on(TronDecode.addressRule) ? TronDecode.address(s) : nil }, { on(TronDecode.hashRule) ? TronDecode.hash(s) : nil },
            { jwt(s, f) }, { json(s) }, { on(DevDecode.objectRule) ? object(s) : nil },
            { on(DevDecode.pathRule) ? DevDecode.path(s) : nil }, { on(DevDecode.dateRule) ? DevDecode.date(s, f) : nil },
            { on(DevDecode.colorRule) ? DevDecode.color(s) : nil }, { base64(s) }, { percent(s) },
        ]
        for step in steps { if let d = step() { return d } }
        return nil
    }

    // MARK: Timestamp

    private static func timestamp(_ s: String, _ f: Formats) -> Decoded? {
        // Real timestamps never start with 0; 0912… is a phone number.
        guard s.range(of: #"^[1-9]\d{8,19}$"#, options: .regularExpression) != nil, let n = Double(s) else { return nil }
        let digits = s.count
        let (seconds, unit): (Double, String) =
            digits <= 11 ? (n, L("seconds", "giây")) : digits <= 14 ? (n / 1e3, L("milliseconds", "mili-giây")) : digits <= 17 ? (n / 1e6, L("microseconds", "micro-giây")) : (n / 1e9, L("nanoseconds", "nano-giây"))
        let date = Date(timeIntervalSince1970: seconds)
        guard (1990...2100).contains(f.year(date)) else { return nil } // a phone or order number is not a time
        return Decoded(kind: "Timestamp (\(unit))", rows: f.timeRows(date) + [.init(label: L("Unix seconds", "Unix giây"), value: String(Int(seconds.rounded(.down))))],
                       copy: f.local(date), copyLabel: L("local time", "giờ địa phương"))
    }

    // MARK: Mongo ObjectId

    private static func objectId(_ s: String, _ f: Formats) -> Decoded? {
        guard let m = s.range(of: #"^(?:ObjectId\(\s*["']?)?[0-9a-fA-F]{24}(?:["']?\s*\))?$"#, options: .regularExpression),
              m == s.startIndex..<s.endIndex,
              let hex = s.range(of: #"[0-9a-fA-F]{24}"#, options: .regularExpression).map({ String(s[$0]) }),
              let secs = UInt32(hex.prefix(8), radix: 16) else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(secs))
        return Decoded(kind: "Mongo ObjectId", rows: [.init(label: "ObjectId", value: hex.lowercased())] + f.timeRows(date),
                       copy: f.local(date), copyLabel: L("creation time", "thời điểm tạo"))
    }

    // MARK: JWT

    static let timeClaims: Set<String> = ["exp", "nbf", "iat", "auth_time", "updated_at"]
    static var claimNames: [String: String] {
        ["iss": L("Issuer", "Bên phát hành"), "sub": L("Subject", "Chủ thể"), "aud": L("Audience", "Người nhận"),
         "exp": L("Expires", "Hết hạn"), "nbf": L("Valid from", "Hiệu lực từ"), "iat": L("Issued at", "Phát hành lúc"),
         "jti": L("Token ID", "Mã token"), "scope": L("Scope", "Phạm vi"), "sid": L("Session ID", "Mã phiên")]
    }

    private static func jwt(_ s: String, _ f: Formats) -> Decoded? {
        let token = s.replacingOccurrences(of: #"^Bearer\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard token.range(of: #"^eyJ[\w-]*\.[\w-]*\.[\w-]*$"#, options: .regularExpression) != nil else { return nil }
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let head = base64URLData(parts[0]).flatMap(jsonObject) as? [String: Any],
              let bodyData = base64URLData(parts[1]), let body = jsonObject(bodyData) as? [String: Any] else { return nil }
        var rows: [Decoded.Row] = []
        if let exp = body["exp"] as? Double {
            let d = Date(timeIntervalSince1970: exp)
            rows.append(.init(label: L("Status", "Trạng thái"), value: d < f.now ? L("Expired, \(f.relative(d))", "Đã hết hạn, \(f.relative(d))") : L("Valid, expires \(f.relative(d))", "Còn hạn, hết hạn \(f.relative(d))")))
        } else {
            rows.append(.init(label: L("Status", "Trạng thái"), value: L("No expiry", "Không có hạn")))
        }
        rows.append(.init(label: L("Algorithm", "Thuật toán"), value: [head["alg"], head["typ"]].compactMap { $0 as? String }.joined(separator: " · ")))
        for key in body.keys.sorted() {
            let v = body[key]!
            var value = v is String ? v as! String : pretty(v, compact: true)
            if timeClaims.contains(key), let t = v as? Double {
                let d = Date(timeIntervalSince1970: t)
                value = "\(f.local(d)) (\(f.relative(d)))"
            }
            rows.append(.init(label: claimNames[key].map { "\(key) · \($0)" } ?? key, value: value))
        }
        let payload = pretty(body, compact: false)
        return Decoded(kind: "JWT", rows: rows, copy: payload, copyLabel: "payload")
    }

    // MARK: JSON

    private static func countText(_ v: Any) -> String {
        if let d = v as? [String: Any] { return L("\(d.count) \(d.count == 1 ? "key" : "keys")", "\(d.count) khoá") }
        if let a = v as? [Any] { return L("\(a.count) \(a.count == 1 ? "item" : "items")", "\(a.count) phần tử") }
        return ""
    }

    private static func json(_ s: String) -> Decoded? {
        guard let first = s.first, first == "{" || first == "[",
              let v = jsonObject(Data(s.utf8)) else { return nil }
        let text = pretty(v, compact: false)
        return Decoded(kind: "JSON · \(countText(v))", rows: [.init(label: L("Formatted, keys sorted A–Z", "Đã định dạng, khoá xếp A–Z"), value: text)],
                       copy: text, copyLabel: L("formatted JSON", "JSON đã định dạng"), autoOpen: true)
    }

    /// A JavaScript or Python object that is almost JSON: shown as the strict JSON it means.
    private static func object(_ s: String) -> Decoded? {
        guard let fixed = DevDecode.relaxedJSON(s), let v = jsonObject(Data(fixed.utf8)) else { return nil }
        let text = pretty(v, compact: false)
        return Decoded(kind: "Object → JSON · \(countText(v))",
                       rows: [.init(label: L("As strict JSON, keys sorted A–Z", "Thành JSON chuẩn, khoá xếp A–Z"), value: text)],
                       copy: text, copyLabel: "JSON", autoOpen: true)
    }

    // MARK: Base64

    private static func base64(_ s: String) -> Decoded? {
        let compact = s.filter { !$0.isWhitespace }
        guard compact.count >= 8, compact.count % 4 != 1,
              compact.range(of: #"^[A-Za-z0-9+/_-]+={0,2}$"#, options: .regularExpression) != nil,
              compact.contains(where: { $0.isNumber || $0 == "=" || $0 == "+" || $0 == "/" }) || compact.count >= 16,
              let data = base64URLData(compact), let text = String(data: data, encoding: .utf8), readable(text) else { return nil }
        if let v = jsonObject(data) {
            let p = pretty(v, compact: false)
            return Decoded(kind: "Base64 · JSON", rows: [.init(label: L("Decoded, keys sorted A–Z", "Đã giải mã, khoá xếp A–Z"), value: p)], copy: p, copyLabel: "JSON")
        }
        return Decoded(kind: "Base64", rows: [.init(label: L("Decoded (\(data.count) \(data.count == 1 ? "byte" : "bytes"))", "Đã giải mã (\(data.count) byte)"), value: text)], copy: text, copyLabel: L("text", "văn bản"))
    }

    // MARK: Percent-encoding

    private static func percent(_ s: String) -> Decoded? {
        guard s.range(of: "%[0-9A-Fa-f]{2}", options: .regularExpression) != nil,
              let out = s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding, out != s else { return nil }
        return Decoded(kind: L("URL encoding", "Mã hoá URL"), rows: [.init(label: L("Decoded", "Đã giải mã"), value: out)], copy: out, copyLabel: L("text", "văn bản"))
    }

    // MARK: Helpers

    static func base64URLData(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
        guard t.count % 4 != 1 else { return nil }
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }

    private static func jsonObject(_ d: Data) -> Any? {
        guard let v = try? JSONSerialization.jsonObject(with: d), v is [String: Any] || v is [Any] else { return nil }
        return v
    }

    private static func pretty(_ v: Any, compact: Bool) -> String {
        guard JSONSerialization.isValidJSONObject(v),
              let d = try? JSONSerialization.data(withJSONObject: v, options: compact ? [.sortedKeys, .withoutEscapingSlashes]
                                                                                       : [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: d, encoding: .utf8) else { return "\(v)" }
        return s
    }

    /// Decoded bytes count as text only when they read as text: no control characters beyond tab and newlines.
    private static func readable(_ t: String) -> Bool {
        guard !t.isEmpty else { return false }
        let bad = t.unicodeScalars.filter { $0.value < 0x20 && !"\t\n\r".unicodeScalars.contains($0) || $0 == "\u{FFFD}" }
        return bad.isEmpty
    }

    struct Formats {
        let now: Date
        let zone: TimeZone

        func year(_ d: Date) -> Int { Calendar(identifier: .gregorian).dateComponents(in: zone, from: d).year ?? 0 }

        private func string(_ d: Date, _ format: String, _ z: TimeZone) -> String {
            let f = DateFormatter()
            f.locale = Lang.current.locale
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = z
            f.dateFormat = format
            return f.string(from: d)
        }

        func local(_ d: Date) -> String { string(d, "yyyy-MM-dd HH:mm:ss xxx", zone) }

        func timeRows(_ d: Date) -> [Decoded.Row] {
            let utc = TimeZone(identifier: "UTC")!
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return [
                .init(label: L("Your time, \(zone.identifier)", "Giờ của bạn, \(zone.identifier)"), value: "\(local(d)), \(string(d, "EEEE", zone))"),
                .init(label: "UTC", value: string(d, "yyyy-MM-dd HH:mm:ss", utc)),
                .init(label: L("Relative", "Tương đối"), value: relative(d)),
                .init(label: "ISO 8601", value: iso.string(from: d)),
            ]
        }

        func relative(_ d: Date) -> String {
            let diff = d.timeIntervalSince(now), a = abs(diff)
            if a < 5 { return L("just now", "vừa xong") }
            let units: [(en: String, vi: String, size: Double)] = [("year", "năm", 31_557_600), ("month", "tháng", 2_629_800), ("day", "ngày", 86_400),
                                                                    ("hour", "giờ", 3_600), ("minute", "phút", 60), ("second", "giây", 1)]
            let u = units.first { a >= $0.size }!
            let n = Int(a / u.size)
            let w = L("\(n) \(u.en)\(n == 1 ? "" : "s")", "\(n) \(u.vi)")
            return diff < 0 ? L("\(w) ago", "\(w) trước") : L("in \(w)", "sau \(w)")
        }
    }
}
