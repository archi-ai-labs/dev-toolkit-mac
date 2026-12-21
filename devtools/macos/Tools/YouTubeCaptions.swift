import Foundation

// The pure half of Dev › YouTube: the video id, the subtitle XML, the formats. No network, so Tests/YouTube runs it alone.
// The fetch, the summary and the page bridge are in YouTubeTranscript.swift.

enum YouTubeTranscript {
    struct Cue: Equatable { var start: Int; var duration: Int; var text: String }   // milliseconds
    struct Track: Equatable { var code: String; var name: String; var auto: Bool; var url: String }

    private static let hosts: Set<String> = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"]
    static let clientVersion = "20.10.38"   // the Android app YouTube answers as

    /// The 11-character id from a link (watch, youtu.be, shorts, embed, live) or the id itself.
    static func videoId(_ input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let idOK = { (x: String) in x.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil }
        if idOK(s) { return s }
        guard let u = URLComponents(string: s.contains("://") ? s : "https://" + s), let host = u.host?.lowercased(), hosts.contains(host) else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        if host == "youtu.be" { return parts.first.flatMap { idOK($0) ? $0 : nil } }
        if let v = u.queryItems?.first(where: { $0.name == "v" })?.value, idOK(v) { return v }
        if let i = parts.firstIndex(where: { ["shorts", "embed", "live", "v"].contains($0) }), i + 1 < parts.count, idOK(parts[i + 1]) { return parts[i + 1] }
        return nil
    }

    /// srv3 (`<p t="ms" d="ms">`, words in `<s>`) first, then the classic `<text start="s" dur="s">`.
    static func parse(_ xml: String) -> [Cue] {
        var cues: [Cue] = []
        let p = try! NSRegularExpression(pattern: #"<p\s+t="(\d+)"\s+d="(\d+)"[^>]*>([\s\S]*?)</p>"#)
        let s = try! NSRegularExpression(pattern: #"<s[^>]*>([^<]*)</s>"#)
        let ns = xml as NSString
        for m in p.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let inner = ns.substring(with: m.range(at: 3)) as NSString
            var text = s.matches(in: inner as String, range: NSRange(location: 0, length: inner.length)).map { inner.substring(with: $0.range(at: 1)) }.joined()
            if text.isEmpty { text = (inner as String).replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression) }
            text = clean(text)
            if !text.isEmpty { cues.append(Cue(start: Int(ns.substring(with: m.range(at: 1))) ?? 0, duration: Int(ns.substring(with: m.range(at: 2))) ?? 0, text: text)) }
        }
        if !cues.isEmpty { return cues }
        let c = try! NSRegularExpression(pattern: #"<text start="([^"]*)" dur="([^"]*)">([^<]*)</text>"#)
        for m in c.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let text = clean(ns.substring(with: m.range(at: 3)))
            let ms = { (r: NSRange) in Int(((Double(ns.substring(with: r)) ?? 0) * 1000).rounded()) }
            if !text.isEmpty { cues.append(Cue(start: ms(m.range(at: 1)), duration: ms(m.range(at: 2)), text: text)) }
        }
        return cues
    }

    /// Entities decoded (twice: the classic format escapes them again), line breaks and runs of spaces made single spaces.
    static func clean(_ raw: String) -> String {
        var t = decode(decode(raw))
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&apos;", with: "'")
        let num = try! NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|\d+);"#)
        for m in num.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length)).reversed() {
            let v = (out as NSString).substring(with: m.range(at: 1))
            let code = v.hasPrefix("x") ? UInt32(v.dropFirst(), radix: 16) : UInt32(v)
            if let code, let u = Unicode.Scalar(code) { out = (out as NSString).replacingCharacters(in: m.range, with: String(Character(u))) }
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: Formats

    static func clock(_ ms: Int, srt: Bool = false) -> String {
        let s = ms / 1000, h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if srt { return String(format: "%02d:%02d:%02d,%03d", h, m, sec, ms % 1000) }
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    /// One paragraph per minute of video, stamped with that minute (as youtube-transcript's "plain with timestamps").
    static func timed(_ cues: [Cue]) -> String {
        var byMinute: [(Int, [String])] = []
        for c in cues {
            let m = c.start / 60_000
            if byMinute.last?.0 == m { byMinute[byMinute.count - 1].1.append(c.text) } else { byMinute.append((m, [c.text])) }
        }
        return byMinute.map { "[\(clock($0.0 * 60_000))] " + $0.1.joined(separator: " ") }.joined(separator: "\n\n")
    }

    static func plain(_ cues: [Cue]) -> String { cues.map(\.text).joined(separator: " ") }

    static func srt(_ cues: [Cue]) -> String {
        cues.enumerated().map { i, c in
            let end = max(c.start + c.duration, c.start + 1)
            return "\(i + 1)\n\(clock(c.start, srt: true)) --> \(clock(end, srt: true))\n\(c.text)\n"
        }.joined(separator: "\n")
    }

    /// The track to show: the one asked for, else Vietnamese, else English, else the first; made by people over automatic.
    static func choose(_ tracks: [Track], want: String?) -> Track? {
        func best(_ code: String) -> Track? {
            let same = tracks.filter { $0.code == code || $0.code.hasPrefix(code + "-") }
            return same.first { !$0.auto } ?? same.first
        }
        if let want, !want.isEmpty, let t = tracks.first(where: { $0.code == want }) ?? best(want) { return t }
        return best("vi") ?? best("en") ?? tracks.first { !$0.auto } ?? tracks.first
    }
}
