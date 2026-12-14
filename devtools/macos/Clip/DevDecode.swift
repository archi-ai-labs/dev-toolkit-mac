import Foundation

/// Everyday developer values in a selection: a file path (with a line), a date written as text, a colour,
/// and a JavaScript or Python object that is almost JSON. Pure: the file check is injected for tests.
enum DevDecode {
    static let pathRule = DecodeRule(id: "dev.path", name: { L("File path", "Đường dẫn file") },
                                     detail: { L("Open at the line in Cursor, VS Code or Finder", "Mở đúng dòng trong Cursor, VS Code hoặc Finder") })
    static let dateRule = DecodeRule(id: "dev.date", name: { L("Date as text", "Ngày giờ dạng chữ") },
                                     detail: { L("ISO 8601, RFC 2822, 2026-12-12 08:00 → your time and Unix", "ISO 8601, RFC 2822, 2026-12-12 08:00 → giờ của bạn và Unix") })
    static let colorRule = DecodeRule(id: "dev.color", name: { L("Colour", "Màu") },
                                      detail: { L("#hex, rgb(), hsl() with a sample, SwiftUI and CSS forms", "#hex, rgb(), hsl() kèm ô màu, dạng SwiftUI và CSS") })
    static let objectRule = DecodeRule(id: "dev.object", name: { L("Object that is almost JSON", "Object gần giống JSON") },
                                       detail: { L("JS or Python objects: unquoted keys, single quotes, None…", "Object JS, Python: khoá không ngoặc kép, nháy đơn, None…") })

    nonisolated(unsafe) static var fileExists: (String) -> (exists: Bool, isDirectory: Bool) = { path in
        var dir: ObjCBool = false
        let ok = FileManager.default.fileExists(atPath: path, isDirectory: &dir)
        return (ok, dir.boolValue)
    }

    // MARK: File path

    /// `/abs/file.swift:42:7`, `~/x/y.ts:10`, `file:///…`. Only paths that exist on this Mac: a sentence with
    /// slashes is not a path.
    static func path(_ s: String) -> Decoded? {
        var raw = s
        if raw.hasPrefix("file://") { raw = URL(string: raw)?.path ?? raw }
        guard raw.hasPrefix("/") || raw.hasPrefix("~/"), !raw.contains("\n"),
              let m = raw.wholeMatch(of: try! Regex(#"(.+?)(?::(\d+))?(?::(\d+))?"#)), let p = m.output[1].substring else { return nil }
        let path = (String(p) as NSString).expandingTildeInPath
        let line = m.output[2].substring.flatMap { Int($0) }, column = m.output[3].substring.flatMap { Int($0) }
        let found = fileExists(path)
        guard found.exists else { return nil }
        var rows: [Decoded.Row] = [.init(label: L("Path", "Đường dẫn"), value: path),
                                   .init(label: L("Folder", "Thư mục"), value: (path as NSString).deletingLastPathComponent)]
        if let line { rows.append(.init(label: L("Line", "Dòng"), value: column.map { "\(line), " + L("column \($0)", "cột \($0)") } ?? "\(line)")) }
        let spot = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let at = line.map { ":\($0)" + (column.map { ":\($0)" } ?? "") } ?? ""
        let target = found.isDirectory ? L("Folder", "Thư mục") : L("File", "Tệp")   // the name is in the path above
        return Decoded(kind: found.isDirectory ? L("Folder path", "Đường dẫn thư mục") : L("File path", "Đường dẫn file"),
                       rows: rows, copy: path, copyLabel: L("path", "đường dẫn"),
                       links: [.init(target: target, title: "Cursor", url: "cursor://file\(spot)\(at)", key: "C", symbol: "chevron.left.forwardslash.chevron.right"),
                               .init(target: target, title: "VS Code", url: "vscode://file\(spot)\(at)", key: "V", symbol: "chevron.left.forwardslash.chevron.right"),
                               .init(target: target, title: "Finder", url: "reveal:\(path)", key: "F", symbol: "folder")])
    }

    // MARK: Date as text

    static func date(_ s: String, _ f: SelectionDecode.Formats) -> Decoded? {
        guard s.count <= 40, s.first?.isNumber == true || s.first?.isLetter == true, let (d, form) = parseDate(s, zone: f.zone) else { return nil }
        let seconds = Int(d.timeIntervalSince1970.rounded(.down))
        return Decoded(kind: L("Date (\(form))", "Ngày giờ (\(form))"),
                       rows: f.timeRows(d) + [.init(label: L("Unix seconds", "Unix giây"), value: String(seconds)),
                                              .init(label: L("Unix milliseconds", "Unix mili-giây"), value: String(Int((d.timeIntervalSince1970 * 1000).rounded(.down))))],
                       copy: f.local(d), copyLabel: L("local time", "giờ địa phương"))
    }

    private static func parseDate(_ s: String, zone: TimeZone) -> (Date, String)? {
        let iso = ISO8601DateFormatter()
        for opts: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            iso.formatOptions = opts
            if let d = iso.date(from: s) { return (d, "ISO 8601") }
        }
        let forms: [(String, String, TimeZone?)] = [
            ("EEE, dd MMM yyyy HH:mm:ss Z", "RFC 2822", nil), ("EEE, dd MMM yyyy HH:mm:ss zzz", "RFC 2822", nil),
            ("yyyy-MM-dd HH:mm:ss.SSS", L("no zone, read as yours", "không múi giờ, coi là giờ của bạn"), zone),
            ("yyyy-MM-dd HH:mm:ss", L("no zone, read as yours", "không múi giờ, coi là giờ của bạn"), zone),
            ("yyyy-MM-dd'T'HH:mm:ss", L("no zone, read as yours", "không múi giờ, coi là giờ của bạn"), zone),
            ("yyyy-MM-dd HH:mm", L("no zone, read as yours", "không múi giờ, coi là giờ của bạn"), zone),
            ("yyyy-MM-dd", L("date only", "chỉ có ngày"), zone),
        ]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.isLenient = false
        for (format, name, z) in forms {
            f.dateFormat = format
            f.timeZone = z ?? TimeZone(identifier: "UTC")
            if let d = f.date(from: s), f.string(from: d).count == s.count || format.hasPrefix("EEE") { return (d, name) }
        }
        return nil
    }

    // MARK: Colour

    static func color(_ s: String) -> Decoded? {
        guard let (r, g, b, a) = parseColor(s.lowercased()) else { return nil }
        func hex(_ v: Double) -> String { String(format: "%02X", Int((v * 255).rounded())) }
        func byte(_ v: Double) -> Int { Int((v * 255).rounded()) }
        func short(_ v: Double) -> String {
            let t = String(format: "%.3f", v)
            return t.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        }
        let hexText = "#" + hex(r) + hex(g) + hex(b) + (a < 1 ? hex(a) : "")
        let (h, sat, l) = hsl(r, g, b)
        let alpha = a < 1 ? " / \(short(a))" : ""
        return Decoded(kind: L("Colour", "Màu"),
                       rows: [.init(label: "HEX", value: hexText),
                              .init(label: "RGB", value: "rgb(\(byte(r)) \(byte(g)) \(byte(b))\(alpha))"),
                              .init(label: "HSL", value: "hsl(\(Int(h.rounded())) \(Int((sat * 100).rounded()))% \(Int((l * 100).rounded()))%\(alpha))"),
                              .init(label: "SwiftUI", value: "Color(red: \(short(r)), green: \(short(g)), blue: \(short(b))" + (a < 1 ? ", opacity: \(short(a)))" : ")")),
                              .init(label: "NSColor", value: "NSColor(srgbRed: \(short(r)), green: \(short(g)), blue: \(short(b)), alpha: \(short(a)))")],
                       copy: hexText, copyLabel: "HEX", swatch: [r, g, b, a])
    }

    private static func parseColor(_ s: String) -> (Double, Double, Double, Double)? {
        if let m = s.wholeMatch(of: try! Regex("#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})")), let g = m.output[1].substring {
            var h = String(g)
            // #123 is more often an issue number than a colour: a short form needs a letter.
            if h.count <= 4, h.allSatisfy(\.isNumber) { return nil }
            if h.count <= 4 { h = h.map { "\($0)\($0)" }.joined() }
            let v = (0..<h.count / 2).map { Double(Int(h.dropFirst($0 * 2).prefix(2), radix: 16)!) / 255 }
            return (v[0], v[1], v[2], v.count == 4 ? v[3] : 1)
        }
        let n = #"\s*([0-9.]+%?)\s*"#
        if let m = s.firstMatch(of: try! Regex(#"^rgba?\("# + n + "[, ]" + n + "[, ]" + n + #"(?:[,/]\s*([0-9.]+%?)\s*)?\)$"#)) {
            func c(_ i: Int) -> Double? { (m.output[i].substring).flatMap { channel(String($0), max: 255) } }
            guard let r = c(1), let g = c(2), let b = c(3) else { return nil }
            return (r, g, b, (m.output[4].substring).flatMap { channel(String($0), max: 1) } ?? 1)
        }
        if let m = s.firstMatch(of: try! Regex(#"^hsla?\(\s*([0-9.]+)(?:deg)?\s*[, ]"# + n + "[, ]" + n + #"(?:[,/]\s*([0-9.]+%?)\s*)?\)$"#)) {
            guard let h = Double(m.output[1].substring ?? ""), let sat = (m.output[2].substring).flatMap({ channel(String($0), max: 100) }),
                  let l = (m.output[3].substring).flatMap({ channel(String($0), max: 100) }) else { return nil }
            let (r, g, b) = rgb(h, sat, l)
            return (r, g, b, (m.output[4].substring).flatMap { channel(String($0), max: 1) } ?? 1)
        }
        return nil
    }

    private static func channel(_ t: String, max: Double) -> Double? {
        if t.hasSuffix("%") { return Double(t.dropLast()).map { min($0 / 100, 1) } }
        return Double(t).map { min($0 / max, 1) }
    }

    private static func hsl(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = Swift.max(r, g, b), mn = Swift.min(r, g, b), l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h = mx == r ? (g - b) / d + (g < b ? 6 : 0) : mx == g ? (b - r) / d + 2 : (r - g) / d + 4
        h *= 60
        return (h, s, l)
    }

    private static func rgb(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
        let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
        let (r, g, b): (Double, Double, Double) = switch h.truncatingRemainder(dividingBy: 360) {
        case ..<60: (c, x, 0); case ..<120: (x, c, 0); case ..<180: (0, c, x)
        case ..<240: (0, x, c); case ..<300: (x, 0, c); default: (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }

    // MARK: Object that is almost JSON

    /// `{name: 'a', ok: True, list: [1, 2,], // note }` → strict JSON, or nil when it still does not parse.
    static func relaxedJSON(_ s: String) -> String? {
        guard let first = s.first, first == "{" || first == "[" else { return nil }
        let c = Array(s)
        var out = "", i = 0
        func peekNonSpace(_ from: Int) -> Character? {
            var j = from
            while j < c.count {
                if c[j].isWhitespace { j += 1; continue }
                if c[j] == "/", j + 1 < c.count, c[j + 1] == "/" { while j < c.count, c[j] != "\n" { j += 1 }; continue }
                return c[j]
            }
            return nil
        }
        while i < c.count {
            let ch = c[i]
            if ch == "\"" || ch == "'" {   // a string: re-emit with double quotes and JSON escapes
                var j = i + 1, text = ""
                while j < c.count, c[j] != ch {
                    if c[j] == "\\", j + 1 < c.count {
                        let n = c[j + 1]
                        text += n == "'" ? "'" : "\\\(n)"; j += 2; continue
                    }
                    text += c[j] == "\"" ? "\\\"" : c[j] == "\n" ? "\\n" : String(c[j]); j += 1
                }
                guard j < c.count else { return nil }
                out += "\"\(text)\""; i = j + 1
            } else if ch == "/", i + 1 < c.count, c[i + 1] == "/" {
                while i < c.count, c[i] != "\n" { i += 1 }
            } else if ch == "/", i + 1 < c.count, c[i + 1] == "*" {
                i += 2
                while i + 1 < c.count, !(c[i] == "*" && c[i + 1] == "/") { i += 1 }
                i += 2
            } else if ch == ",", let next = peekNonSpace(i + 1), next == "}" || next == "]" {
                i += 1   // trailing comma
            } else if ch == "=", i + 1 < c.count, c[i + 1] == ">" {
                out += ":"; i += 2   // Ruby and PHP hashes
            } else if ch.isLetter, let last = out.last, last.isNumber || last == "." {
                out.append(ch); i += 1   // 1e5, 2.5E-3
            } else if ch.isLetter || ch == "_" || ch == "$" {
                var j = i
                while j < c.count, c[j].isLetter || c[j].isNumber || c[j] == "_" || c[j] == "$" { j += 1 }
                let word = String(c[i..<j])
                if peekNonSpace(j) == ":" { out += "\"\(word)\"" }
                else {
                    switch word {
                    case "true", "True": out += "true"
                    case "false", "False": out += "false"
                    case "null", "None", "undefined", "nil", "NaN": out += "null"
                    default: return nil   // a function call or a variable: not data
                    }
                }
                i = j
            } else {
                out.append(ch); i += 1
            }
        }
        return out
    }
}
