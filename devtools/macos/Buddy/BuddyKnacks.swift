import Foundation

// The small things the buddy can do besides standing there. Every rule here is pure: what to say about a copied text,
// when a reminder is due, what a finished command said, which watched port changed, what face the Mac's state calls
// for, which day it is, where a stroll goes, when the pointer is petting it. Whether any of it is shown is up to
// BuddyManners. Tested in Tests/Buddy.

// MARK: What you copied

/// A sign pointing at a copied text that a tool can read. It names the kind only: the copied value never goes into
/// the words, since it may be a token or a key.
struct ClipHint: Equatable {
    var kind: String
    var strong: Bool
    /// Decoded on this Mac, or (an error log) offered to the chat, where you send it yourself.
    var ask: Bool = false
    var action: String { ask ? L("Ask the chat?", "Hỏi chat?") : L("Decode?", "Giải mã?") }
}

struct ClipSense: Equatable {
    /// Two signs at least this far apart, and the same kind not again for ten minutes.
    static let spacing = 90.0, sameKind = 600.0, longest = 100_000
    private(set) var lastAt = -Double.infinity
    private(set) var kinds: [String: Double] = [:]

    /// What a copied text is worth pointing at. `decoded`: the decoder's name for it, nil when it found nothing.
    static func judge(_ text: String, decoded: String?) -> ClipHint? {
        guard !text.isEmpty, text.utf8.count <= longest else { return nil }
        if let d = decoded {
            let base = d.components(separatedBy: " ·").first?.components(separatedBy: " (").first?.trimmingCharacters(in: .whitespaces) ?? d
            let strong = ["JWT", "Timestamp", "JSON", "Mongo ObjectId", "Object → JSON", "Đối tượng → JSON"].contains { base.hasPrefix($0) }
                || d.hasPrefix("Base64 · JSON")
            return ClipHint(kind: base, strong: strong)
        }
        if errorLog(text) { return ClipHint(kind: L("Error log", "Log lỗi"), strong: true, ask: true) }
        return nil
    }

    /// A stack trace or a crash: several frames, or the first line of one.
    static func errorLog(_ text: String) -> Bool {
        let lines = text.split(whereSeparator: \.isNewline).prefix(200).map(String.init)
        guard lines.count >= 2 else { return false }
        let heads = ["Traceback (most recent call last)", "Exception in thread", "Fatal error:", "panicked at", "Uncaught ", "Unhandled exception"]
        if lines.contains(where: { l in heads.contains { l.contains($0) } }) { return true }
        let frames = lines.filter { l in
            let t = l.trimmingCharacters(in: .whitespaces)
            return (t.hasPrefix("at ") && (t.contains("(") || t.contains(":")))
                || (t.hasPrefix("File \"") && t.contains("line "))
                || t.range(of: #"^\d+\s+\S+\s+0x[0-9a-f]+"#, options: .regularExpression) != nil
        }
        return frames.count >= 2
    }

    /// The sign to show now, or nil. Quiet shows none; balanced only the kinds people decode most; lively all of them.
    mutating func offer(_ text: String, decoded: String?, level: BuddyEnergy, now: Double) -> ClipHint? {
        guard level != .quiet, let h = Self.judge(text, decoded: decoded), h.strong || level == .lively,
              now - lastAt >= Self.spacing, now - (kinds[h.kind] ?? -.infinity) >= Self.sameKind else { return nil }
        lastAt = now
        kinds = kinds.filter { now - $0.value < Self.sameKind }
        kinds[h.kind] = now
        return h
    }
}

// MARK: Reminders you set

struct BuddyReminder: Equatable, Codable {
    var id: String
    var at: Double      // seconds since 1970
    var what: String
}

/// The reminders you set. A reminder that came due while the Mac slept or the app was closed is still said, as missed.
struct ReminderBook: Equatable {
    private(set) var items: [BuddyReminder] = []
    static let most = 20, lateAfter = 300.0

    init(_ items: [BuddyReminder] = []) { self.items = items.sorted { $0.at < $1.at } }

    @discardableResult mutating func add(_ r: BuddyReminder) -> Bool {
        guard items.count < Self.most else { return false }
        items.append(r); items.sort { $0.at < $1.at }
        return true
    }
    mutating func remove(_ id: String) { items.removeAll { $0.id == id } }
    /// When the one timer has to fire next.
    var nextAt: Double? { items.first?.at }
    /// Takes what is due. `late`: it was due more than five minutes ago.
    mutating func due(_ now: Double) -> [(item: BuddyReminder, late: Bool)] {
        let out = items.filter { $0.at <= now }.map { ($0, now - $0.at > Self.lateAfter) }
        items.removeAll { $0.at <= now }
        return out
    }
    static func title(_ r: BuddyReminder, late: Bool, cal: Calendar = .current) -> String {
        guard late else { return L("Reminder", "Tới giờ rồi") }
        let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: r.at))
        let hm = String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
        return L("Missed at \(hm)", "Lỡ hẹn lúc \(hm)")
    }
}

enum ReminderWords {
    /// "nhắc tôi lúc 15:30 gọi anh A", "sau 20 phút uống nước", "remind me in 2 hours to stretch", "nhắc tôi 3 giờ chiều họp".
    /// A clock time that has passed today means tomorrow; "3 giờ" with no part of the day means the next 3 or 15 o'clock.
    static func read(_ raw: String, now: Date, cal: Calendar = .current) -> (at: Date, what: String)? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lead = s.range(of: #"^(hãy\s+|please\s+)?(nhắc\s+(tôi|mình|em|anh|chị)?|remind\s+(me)?)\s*"#,
                                 options: [.regularExpression, .caseInsensitive]) else { return nil }
        s.removeSubrange(lead)
        var at: Date?
        // In a while: "sau 20 phút", "20 phút nữa", "in 2 hours", "sau 1 tiếng".
        let span = #"(?:sau|in|trong)?\s*(\d{1,3})\s*(phút|phut|p|min|mins|minutes?|giờ|gio|tiếng|tieng|h|hours?|hrs?)\s*(?:nữa|nua)?"#
        if let r = s.range(of: "^" + span + #"(?=\s|$|,)"#, options: [.regularExpression, .caseInsensitive]) {
            let part = String(s[r])
            let hasLead = part.range(of: #"^(sau|in|trong)\s"#, options: [.regularExpression, .caseInsensitive]) != nil
            let hasTail = part.range(of: #"(nữa|nua)\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil
            let n = Double(part.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) ?? 0
            let unit = part.lowercased()
            let minutes = unit.range(of: #"(phút|phut|min|\dp\b|\d\s*p\b)"#, options: .regularExpression) != nil
            let english = unit.range(of: #"(min|hour|hr)"#, options: .regularExpression) != nil
            // "3 giờ" alone is a time of day; it is a span only with "sau", "trong", "in" or "nữa".
            if minutes || english || hasLead || hasTail {
                if n > 0 { at = now.addingTimeInterval(n * (minutes ? 60 : 3600)) }
                s.removeSubrange(r)
            }
        }
        if at == nil, let (date, r) = clock(s, now: now, cal: cal) {
            at = date; s.removeSubrange(r)
        }
        guard let when = at, when > now else { return nil }
        var what = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = what.range(of: #"^(để|de|rằng|rang|là|la|to|that|về|ve|:|-|,)\s*"#, options: [.regularExpression, .caseInsensitive]) { what.removeSubrange(r) }
        what = String(what.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        return (when, what)
    }

    /// "lúc 15:30", "15h30", "3 giờ chiều", "at 3pm", "at 15:00".
    private static func clock(_ s: String, now: Date, cal: Calendar) -> (Date, Range<String.Index>)? {
        let p = #"^(?:lúc|luc|at|vào|vao)?\s*(\d{1,2})(?:\s*(?::|h|g|giờ|gio)\s*(\d{2})?)?\s*(sáng|sang|trưa|trua|chiều|chieu|tối|toi|đêm|dem|am|pm)?(?=\s|$|,)"#
        guard let r = s.range(of: p, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let part = String(s[r])
        // A bare number is not a time: "nhắc tôi 2 việc" has none.
        let marked = part.range(of: #"(:|h|g|giờ|gio|sáng|sang|trưa|trua|chiều|chieu|tối|toi|đêm|dem|am|pm|lúc|luc|at\s|vào|vao)"#,
                                options: [.regularExpression, .caseInsensitive]) != nil
        guard marked else { return nil }
        let nums = part.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }.compactMap(Int.init)
        guard var h = nums.first, h <= 23 else { return nil }
        let m = nums.count > 1 ? nums[1] : 0
        guard m < 60 else { return nil }
        let low = part.lowercased()
        let pm = ["chiều", "chieu", "tối", "toi", "pm"].contains { low.contains($0) }
        let am = ["sáng", "sang", "am"].contains { low.contains($0) }
        let noon = ["trưa", "trua"].contains { low.contains($0) }
        if pm, h < 12 { h += 12 }
        if am, h == 12 { h = 0 }
        if noon, h < 6 { h += 12 }   // "1 giờ trưa" is 13:00
        func next(_ hour: Int) -> Date? {
            guard let d = cal.date(bySettingHour: hour, minute: m, second: 0, of: now) else { return nil }
            return d > now ? d : cal.date(byAdding: .day, value: 1, to: d)
        }
        guard let first = next(h) else { return nil }
        // No part of the day and a morning hour: whichever of h and h + 12 comes first.
        if !pm, !am, !noon, h >= 1, h <= 11, let later = next(h + 12), later < first { return (later, r) }
        return (first, r)
    }
}

// MARK: A command you marked

/// `devtools://buddy/done?code=$?&title=npm%20test`: a command you ran says it is finished. Any app can open such a link,
/// so the words are short and plain and nothing in it is run or opened.
struct DoneNote: Equatable {
    var ok: Bool?
    var title: String

    static func read(_ url: URL) -> DoneNote? {
        guard url.scheme == "devtools", url.host == "buddy", url.path == "/done" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ k: String) -> String? { items.first { $0.name == k }?.value }
        let ok = value("code").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }.map { $0 == 0 }
        let clean = (value("title") ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        var title = String(String.UnicodeScalarView(clean)).trimmingCharacters(in: .whitespacesAndNewlines)
        if title.count > 60 { title = String(title.prefix(59)) + "…" }
        return DoneNote(ok: ok, title: title)
    }

    var headline: String {
        switch ok {
        case true?: L("Done", "Xong rồi")
        case false?: L("It failed", "Lệnh bị lỗi")
        case nil: L("Finished", "Lệnh đã chạy xong")
        }
    }
    var detail: String { title.isEmpty ? L("Your command has finished.", "Lệnh bạn đánh dấu đã chạy xong.") : title }
}

/// Links can come from anywhere: at most one every 3 seconds and 30 an hour.
struct DoneLimit: Equatable {
    private(set) var times: [Double] = []
    mutating func allow(_ now: Double) -> Bool {
        times = times.filter { now - $0 < 3600 }
        guard times.count < 30, now - (times.last ?? -.infinity) >= 3 else { return false }
        times.append(now)
        return true
    }
}

// MARK: Ports you watch

enum PortEvent: Equatable {
    case up(Int, String), down(Int, String)
    var port: Int { switch self { case .up(let p, _), .down(let p, _): p } }
    var title: String {
        switch self {
        case .up(let p, let who): L("Port \(p) is up: \(who)", "Cổng \(p) đã chạy: \(who)")
        case .down(let p, let who): L("Port \(p) stopped: \(who)", "Cổng \(p) vừa tắt: \(who)")
        }
    }
}

/// Watches the ports you pinned. The first look is taken in silence; a change has to hold for two readings, so a
/// server that restarts in a second says nothing.
struct PortWatch: Equatable {
    private(set) var known: [Int: String]?           // port → the program listening; absent: free
    private var maybe: [Int: String?] = [:]          // seen once, not yet believed

    mutating func see(_ listening: [Int: String], pinned: Set<Int>) -> [PortEvent] {
        let now = listening.filter { pinned.contains($0.key) }
        guard var was = known else { known = now; return [] }
        was = was.filter { pinned.contains($0.key) }
        var out: [PortEvent] = []
        for p in pinned.sorted() {
            let a = was[p], b = now[p]
            if a == b { maybe[p] = nil; continue }
            if let m = maybe[p], m == b {
                maybe[p] = nil
                if let b { was[p] = b; out.append(.up(p, b)) } else if let a { was[p] = nil; out.append(.down(p, a)) }
            } else { maybe[p] = .some(b) }
        }
        known = was
        return out
    }
}

// MARK: The Mac's state, in the face

/// A face for how the Mac is doing: hot, tired, plugged in, gone offline, late at night. A held mood clears with some
/// room (hot from 85%, cool again under 70%), so it does not flicker.
struct MacMood: Equatable {
    private(set) var hotSince: Double?
    private(set) var hot = false
    private var onAC: Bool?, online: Bool?

    mutating func read(cpu: Double?, battery: Int?, onAC ac: Bool, online net: Bool?, hour: Int, now: Double) -> (hold: Mood?, flash: Mood?) {
        var flash: Mood?
        if let was = onAC, !was, ac { flash = .happy }
        onAC = ac
        if let was = online, let net, was, !net { flash = .surprised }
        if let net { online = net }
        if let c = cpu {
            if c >= 85 { hotSince = hotSince ?? now } else if c < 70 { hotSince = nil; hot = false }
            if let s = hotSince, now - s >= 30 { hot = true }
        }
        let hold: Mood? = hot ? .worried
            : (battery.map { $0 <= 15 } ?? false) && !ac ? .sleepy
            : (hour >= 23 || hour < 5) ? .sleepy
            : nil
        return (hold, flash)
    }
}

// MARK: Days

enum BuddyDay: String, CaseIterable {
    case newYear, tet, midAutumn, christmas

    var name: String {
        switch self {
        case .newYear: L("New Year", "Năm mới")
        case .tet: L("Lunar New Year", "Tết")
        case .midAutumn: L("Mid-Autumn", "Trung thu")
        case .christmas: L("Christmas", "Giáng sinh")
        }
    }

    /// Lunar days follow Vietnam's time zone (UTC+7).
    static func on(_ date: Date) -> BuddyDay? {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let d = g.dateComponents([.month, .day], from: date)
        if d.month == 1, d.day == 1 { return .newYear }
        if d.month == 12, d.day == 24 || d.day == 25 { return .christmas }
        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = g.timeZone
        let l = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        guard l.isLeapMonth != true else { return nil }
        if l.month == 1, let day = l.day, day <= 3 { return .tet }
        if l.month == 8, l.day == 15 { return .midAutumn }
        return nil
    }
}

// MARK: Where it goes

enum BuddyWalk {
    /// When strolls come at the Lively level, in seconds: soon after the level is picked, so that you see it, then every few
    /// minutes. One it had to skip (the chat was open, a call was in front) is tried again sooner.
    static let first = 25.0...40, every = 90.0...150, retry = 45.0...75
    /// Of the outings on the ground, this many are pull-ups instead of a walk.
    static let workoutShare = 0.35

    /// How far one stroll goes out, in points, for `pick` in 0...1: a fair way, never past a third of the screen.
    static func reach(area: CGRect, pick: Double) -> Double { min(220 + 140 * min(max(pick, 0), 1), Double(area.width) / 3) }

    /// Standing on the bottom of the screen: the window's lower edge within a little of the Dock or the screen's edge.
    static func grounded(_ frame: CGRect, area: CGRect) -> Bool { frame.minY - area.minY <= 30 }

    /// The next step of a stroll along the bottom of the screen, `step` points at a time. It turns at the ends.
    static func stroll(x: Double, toRight: Bool, area: CGRect, width: Double, step: Double) -> (x: Double, toRight: Bool) {
        let lo = Double(area.minX) + 8, hi = Double(area.maxX) - width - 8
        guard hi > lo else { return (lo, toRight) }
        var nx = x + (toRight ? step : -step), right = toRight
        if nx >= hi { nx = hi; right = false }
        if nx <= lo { nx = lo; right = true }
        return (nx, right)
    }

    /// A seat on top of a window (screen points, origin at the bottom left): near its right end, feet on its top edge.
    /// nil when the window is too narrow, fills the screen, or has no room above it.
    static func perch(on w: CGRect, area: CGRect, size: CGSize) -> CGPoint? {
        guard w.width >= size.width * 3, w.height >= 120 else { return nil }
        if w.width >= area.width - 4, w.height >= area.height - 4 { return nil }
        let y = w.maxY - 4
        guard y + size.height <= area.maxY, y >= area.minY else { return nil }
        let x = min(max(w.maxX - size.width - 24, area.minX), area.maxX - size.width)
        guard x >= w.minX else { return nil }
        return CGPoint(x: x, y: y)
    }
}

// MARK: Petting

/// The pointer rubbing back and forth over its head: four turns, each at least 6 points, within a second and a half.
struct PetSense: Equatable {
    private var turns: [Double] = []
    private var lastX: Double?, dir = 0, travel = 0.0, quietUntil = -Double.infinity
    static let turnsNeeded = 4, window = 1.5, swing = 6.0, rest = 3.0

    mutating func move(x: Double, t: Double, overHead: Bool) -> Bool {
        guard overHead else { reset(); return false }
        defer { lastX = x }
        guard let lx = lastX else { return false }
        let dx = x - lx
        guard dx != 0 else { return false }
        let d = dx > 0 ? 1 : -1
        if d == dir { travel += abs(dx); return false }
        if dir != 0, travel >= Self.swing { turns.append(t) }
        dir = d; travel = abs(dx)
        turns = turns.filter { t - $0 < Self.window }
        guard turns.count >= Self.turnsNeeded, t >= quietUntil else { return false }
        turns = []; quietUntil = t + Self.rest
        return true
    }
    mutating func reset() { turns = []; lastX = nil; dir = 0; travel = 0 }
}

// MARK: Dropped on it

enum DropThing: Equatable {
    case text(String), image, file(name: String, bytes: Int, isText: Bool)
}

enum DropAction: String, Equatable {
    case decode, translate, readText, hash, ask, send
    var title: String {
        switch self {
        case .decode: L("Decode", "Giải mã")
        case .translate: L("Translate", "Dịch")
        case .readText: L("Read the text in it", "Lấy chữ trong ảnh")
        case .hash: L("Size and SHA-256", "Dung lượng và SHA-256")
        case .ask: L("Ask the chat…", "Hỏi chat…")
        case .send: L("Send to another buddy…", "Gửi sang buddy khác…")
        }
    }
    /// Done on this Mac. Asking puts the content into the chat box, and you send it yourself.
    var local: Bool { self != .ask && self != .send }

    /// `file`: it came from a file (a picture too), so it can go to a paired buddy.
    static func offers(for t: DropThing, decodable: Bool, file: Bool = false) -> [DropAction] {
        let send: [DropAction] = file ? [.send] : []
        switch t {
        case .text(let s): return (decodable ? [.decode] : []) + [.translate] + (s.utf8.count <= 100_000 ? [.ask] : [])
        case .image: return [.readText] + send
        case .file(_, let bytes, let isText): return send + [.hash] + (isText && bytes <= 100_000 ? [.ask] : [])
        }
    }
}
