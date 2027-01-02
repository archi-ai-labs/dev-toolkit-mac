import Foundation

// How lively the buddy is, and the one gate that everything it does unasked goes through. Pure: the caller hands in the
// moment (clock, keyboard, front app); nothing here reads the system. Tested in Tests/Buddy.

enum BuddyEnergy: String, CaseIterable {
    case quiet, balanced, lively

    var name: String {
        switch self {
        case .quiet: L("Quiet", "Im lặng")
        case .balanced: L("Balanced", "Vừa phải")
        case .lively: L("Lively", "Năng nổ")
        }
    }
    var about: String {
        switch self {
        case .quiet: L("speaks only when you asked for something or something needs you", "chỉ lên tiếng khi bạn nhờ hoặc khi có việc cần bạn")
        case .balanced: L("adds small tips, at most \(perHour) an hour", "thêm gợi ý nhỏ, tối đa \(perHour) lần mỗi giờ")
        case .lively: L("reacts more, strolls, more tips: still at most \(perHour) an hour", "phản ứng nhiều hơn, đi dạo, gợi ý nhiều hơn: vẫn tối đa \(perHour) lần mỗi giờ")
        }
    }
    var rank: Int { switch self { case .quiet: 0; case .balanced: 1; case .lively: 2 } }
    /// Seconds between two tips. Balanced keeps the gap the reminders always had.
    var gap: Double { switch self { case .quiet: .infinity; case .balanced: 600; case .lively: 300 } }
    /// Seconds between two things that need you (a Claude session waiting is the exception: it never waits for a gap).
    var urgentGap: Double { self == .lively ? 300 : 600 }
    var perHour: Int { switch self { case .quiet: 0; case .balanced: 4; case .lively: 8 } }
    static let standard = BuddyEnergy.balanced
}

/// Everything the buddy may do without being asked right then. Who started it decides how it is treated.
enum BuddyCue: String, CaseIterable {
    // You started it: a command you marked, a reminder you set, the focus timer, something you dropped, petting.
    case done, reminder, focusEnd, dropped, petted
    // Something needs you.
    case session, memory, battery, port
    // Tips.
    case quota, health, rest, clipboard, stretch, rain, follow
    // No words: the face and where it stands.
    case macMood, dayHat, holiday, stroll, perch

    enum Kind { case asked, needsYou, tip, wordless }
    var kind: Kind {
        switch self {
        case .done, .reminder, .focusEnd, .dropped, .petted: .asked
        case .session, .memory, .battery, .port: .needsYou
        case .quota, .health, .rest, .clipboard, .stretch, .rain, .follow: .tip
        case .macMood, .dayHat, .holiday, .stroll, .perch: .wordless
        }
    }
    /// The lowest level it happens at.
    var from: BuddyEnergy {
        switch self {
        case .done, .reminder, .focusEnd, .dropped, .petted, .session, .memory, .battery, .port: .quiet
        case .quota, .health, .rest, .clipboard, .stretch, .rain, .follow, .macMood, .dayHat, .holiday: .balanced
        case .stroll, .perch: .lively
        }
    }
    /// It moves the buddy across the screen: never with Reduce Motion, never while presenting.
    var moves: Bool { self == .stroll || self == .perch }
    /// Said at the moment or not at all: a clipboard hint an hour later points at nothing.
    var now: Bool { self == .clipboard }
    var name: String {
        switch self {
        case .done: L("Finished commands", "Lệnh chạy xong")
        case .reminder: L("Your reminders", "Lời hẹn của bạn")
        case .focusEnd: L("Focus timer", "Hẹn giờ tập trung")
        case .dropped: L("Things you drop on it", "Thứ bạn thả lên nhân vật")
        case .petted: L("Petting", "Xoa đầu")
        case .session: L("A Claude session waits", "Phiên Claude chờ bạn")
        case .memory: L("Memory almost full", "Máy sắp hết bộ nhớ")
        case .battery: L("Battery low", "Pin yếu")
        case .port: L("Watched ports", "Cổng đang theo dõi")
        case .quota: L("Claude quota", "Hạn mức Claude")
        case .health: L("Mac health", "Sức khoẻ máy")
        case .rest: L("Breaks", "Nghỉ giải lao")
        case .clipboard: L("What you copy", "Thứ bạn vừa chép")
        case .stretch: L("Pull-ups and water after long work", "Hít xà, uống nước khi làm lâu")
        case .rain: L("Rain on its way", "Sắp có mưa")
        case .follow: L("News in what you follow", "Tin mới ở mục theo dõi")
        case .macMood: L("Face follows the Mac", "Nét mặt theo tình trạng máy")
        case .dayHat: L("Holiday hats", "Mũ ngày lễ")
        case .holiday: L("Holiday scenes", "Cảnh ngày lễ")
        case .stroll: L("Strolls", "Đi dạo")
        case .perch: L("Sits on your window", "Ngồi trên cửa sổ")
        }
    }
}

/// What is going on around it right now. The caller measures; the gate only reads.
struct BuddyMoment: Equatable {
    var now: Double
    /// A key went down in the last two seconds.
    var typing = false
    /// Nothing touched for a minute.
    var away = false
    /// A call or a slide show in front, or the screen mirrored: others may be looking. Full screen alone is not it:
    /// people code in full screen.
    var presenting = false
    /// It is another Mac's window that is in front: nobody else is looking, so a call still rings (Tools/StepBack.swift).
    var watching = false
    /// Being dragged, the chat at work, or words already up.
    var busy = false
    var reduceMotion = false
    /// The Mac is in trouble, or less was asked for (Ease): nothing strolls or plays by itself.
    var eased = false
}

/// The one gate. Levels say what may happen; the rest keeps it from piling up: a gap and an hourly budget for tips,
/// silence while you type, present or focus, and backing off from what you keep closing.
struct BuddyManners: Equatable {
    enum Form: Equatable { case bubble, badge, face }
    enum Verdict: Equatable { case now(Form), later, never }

    var level: BuddyEnergy
    private(set) var spoken: [Double] = []           // tips said in the last hour
    private(set) var last = -Double.infinity          // the last tip or urgent word
    private(set) var snoozed = -Double.infinity       // silent until
    private(set) var focus = -Double.infinity         // focus timer runs until
    private(set) var closes: [BuddyCue: Int] = [:]    // closed with × in a row
    private(set) var unread: [BuddyCue: Int] = [:]    // went away by itself in a row
    private(set) var muted: [BuddyCue: Double] = [:]  // until
    static let closesToMute = 3, mutedFor = 86_400.0

    init(level: BuddyEnergy = .standard) { self.level = level }

    func verdict(_ c: BuddyCue, _ m: BuddyMoment) -> Verdict {
        let t = m.now, snoozing = snoozed > t
        if level.rank < c.from.rank { return .never }
        switch c.kind {
        case .wordless:
            // A scene is for your eyes, and only when they are free; with Reduce Motion it is one still picture.
            if c == .holiday { return m.eased || m.presenting || m.away || m.typing || m.busy || snoozing || focus > t ? .later : .now(.face) }
            if c == .stroll, m.eased { return .never }
            if c.moves, m.reduceMotion || m.presenting || snoozing { return .never }
            return .now(.face)
        case .asked:
            // Answers to what you just did come at once.
            if c == .petted { return .now(.face) }
            if c == .dropped { return .now(.bubble) }
            if m.away { return .later }
            let timed = c == .reminder || c == .focusEnd
            // What you set for a time still comes: as a small sign while others may be looking.
            if m.presenting { return timed ? .now(.badge) : .later }
            if snoozing, !timed { return .later }
            if m.busy { return .later }
            return .now(.bubble)
        case .needsYou, .tip:
            if let until = muted[c], until > t { return .never }
            if c.now, m.presenting || m.away || snoozing || m.busy || focus > t { return .never }
            if m.away || m.presenting || m.busy || snoozing { return .later }
            // Copying is typing: a clipboard hint has to come right after ⌘C or not at all.
            if m.typing, c != .memory, c != .battery, c != .clipboard { return .later }
            if focus > t, c != .memory, c != .battery { return .later }
            if c == .session { return .now(.bubble) }
            if c.kind == .needsYou { return t - last >= level.urgentGap ? .now(.bubble) : .later }
            if c == .clipboard, level == .balanced { return .now(.badge) }   // a small sign, not words
            let backOff = Double(1 << min(unread[c] ?? 0, 3))
            if t - last < level.gap * backOff { return c.now ? .never : .later }
            if spoken.filter({ t - $0 < 3600 }).count >= level.perHour { return c.now ? .never : .later }
            return .now(.bubble)
        }
    }

    /// You asked for quiet, are focusing, or others may be looking: a ping or a call from another buddy leaves a mark
    /// and makes no sound (BuddyCalls).
    func hushed(_ m: BuddyMoment) -> Bool { level == .quiet || snoozed > m.now || focus > m.now || m.presenting && !m.watching }

    /// It was said. Only words count against the gap and the budget; a face or a small sign does not.
    mutating func said(_ c: BuddyCue, _ form: Form, now: Double) {
        guard form == .bubble else { return }
        switch c.kind {
        case .tip: spoken = spoken.filter { now - $0 < 3600 } + [now]; last = now
        case .needsYou where c != .session: last = now
        default: break
        }
    }

    /// Closed with ×. Three times in a row and that kind goes quiet for a day: true then, so it can say so once.
    mutating func closed(_ c: BuddyCue, now: Double) -> Bool {
        guard c.kind == .tip || c.kind == .needsYou, c != .session, c != .memory, c != .battery else { return false }
        unread[c] = nil
        let n = (closes[c] ?? 0) + 1
        guard n >= Self.closesToMute else { closes[c] = n; return false }
        closes[c] = nil; muted[c] = now + Self.mutedFor
        return true
    }
    /// It went away unread: the next one of that kind waits twice as long, up to eight times.
    mutating func unseen(_ c: BuddyCue) { unread[c] = min((unread[c] ?? 0) + 1, 3) }
    /// Its button was used: it was wanted after all.
    mutating func used(_ c: BuddyCue) { closes[c] = nil; unread[c] = nil; muted[c] = nil }

    mutating func snooze(until t: Double) { snoozed = t }
    mutating func wake() { snoozed = -.infinity }
    func snoozing(_ now: Double) -> Bool { snoozed > now }
    mutating func focus(until t: Double) { focus = t }
    func focusing(_ now: Double) -> Bool { focus > now }
    var mutedCues: [BuddyCue] { muted.keys.sorted { $0.rawValue < $1.rawValue } }
    mutating func unmute(_ c: BuddyCue) { muted[c] = nil; closes[c] = nil }

    /// The morning after: 8 o'clock tomorrow, for "quiet until tomorrow".
    static func tomorrowMorning(_ now: Date, _ cal: Calendar = .current) -> Date {
        let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        return cal.date(bySettingHour: 8, minute: 0, second: 0, of: next) ?? next
    }
}

/// Everything that wants to speak, in one place: one bubble at a time, what has to wait is kept (and merged with more of
/// the same), and a reminder topic is only spent when it is actually said.
struct BuddyHerald {
    struct Word: Equatable {
        var cue: BuddyCue
        var form: BuddyManners.Form
        var title: String
        var detail: String
        var notice: BuddyNotice?
    }
    struct Pending: Equatable {
        var cue: BuddyCue
        var titles: [String]
        var detail: String
        var at: Double
    }
    var manners: BuddyManners
    var news: BuddyNews
    private(set) var queue: [Pending] = []
    static let most = 6
    /// Kept this long and then dropped: news of a finished command or a port is old after a while. Reminders wait.
    static func keeps(_ c: BuddyCue) -> Double { c == .reminder || c == .focusEnd ? .infinity : c == .done ? 1800 : c == .rain ? 7200 : c == .follow ? 12 * 3600 : 600 }

    init(manners: BuddyManners, news: BuddyNews) { self.manners = manners; self.news = news }

    /// Something that happened: a finished command, a reminder that came due, a port that changed, the timer.
    mutating func post(_ c: BuddyCue, title: String, detail: String, now: Double) {
        if let i = queue.firstIndex(where: { $0.cue == c }) {
            queue[i].titles.append(title); queue[i].detail = detail; queue[i].at = now
            return
        }
        queue.append(Pending(cue: c, titles: [title], detail: detail, at: now))
        if queue.count > Self.most, let i = queue.firstIndex(where: { $0.cue.kind != .asked }) ?? queue.indices.first { queue.remove(at: i) }
    }

    /// The next thing to say, or nil. Call it whenever things may have changed; it says at most one thing.
    mutating func next(_ f: BuddyFacts, wants: Set<NewsTopic>, _ m: BuddyMoment) -> Word? {
        let t = m.now
        // While you look at another Mac nothing gets too old: it is all said when you are back.
        if m.watching { for i in queue.indices { queue[i].at = max(queue[i].at, t - Self.keeps(queue[i].cue) / 2) } }
        queue.removeAll { t - $0.at > Self.keeps($0.cue) }
        // Your own things first, then what needs you.
        for i in queue.indices.sorted(by: { (queue[$0].cue.kind == .asked ? 0 : 1, queue[$0].at) < (queue[$1].cue.kind == .asked ? 0 : 1, queue[$1].at) }) {
            let p = queue[i]
            switch manners.verdict(p.cue, m) {
            case .now(let form):
                queue.remove(at: i)
                manners.said(p.cue, form, now: t)
                return Word(cue: p.cue, form: form, title: Self.merged(p), detail: p.detail)
            case .never: queue.remove(at: i); return next(f, wants: wants, m)
            case .later: continue
            }
        }
        // The old reminders, tried on a copy and kept only when said (or when the level rules them out for good).
        let level = manners.level
        let allowed = level == .quiet ? wants.intersection([.sessions, .health]) : wants
        var trial = news
        let free = !m.busy && !m.away
        guard let n = trial.next(f, wants: allowed, free: free, now: t, gap: level == .quiet ? level.urgentGap : level.gap) else {
            news = trial; return nil
        }
        let cue = Self.cue(n)
        switch manners.verdict(cue, m) {
        case .now(let form):
            news = trial; manners.said(cue, form, now: t)
            return Word(cue: cue, form: form, title: n.title, detail: n.detail, notice: n)
        case .never: news = trial; return nil   // not at this level: taken note of in silence
        case .later: return nil                  // still new next time
        }
    }

    static func cue(_ n: BuddyNotice) -> BuddyCue {
        if let c = n.cue { return c }
        switch n.topic {
        case nil: return .rest
        case .sessions?: return .session
        case .quota?: return .quota
        case .rest?: return .rest
        case .health?: return n.place == .system ? .memory : .health
        }
    }

    /// Several of the same while it waited: said once.
    static func merged(_ p: Pending) -> String {
        let n = p.titles.count
        guard n > 1 else { return p.titles.first ?? "" }
        switch p.cue {
        case .done: return L("\(n) commands finished", "\(n) lệnh đã chạy xong")
        case .reminder: return L("\(n) reminders are due", "\(n) lời hẹn tới giờ")
        case .port: return L("\(n) ports changed", "\(n) cổng thay đổi")
        default: return p.titles.last ?? ""
        }
    }
}
