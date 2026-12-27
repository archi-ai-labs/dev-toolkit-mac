import Foundation

// When the buddy speaks up by itself. It has no opinions of its own: every line repeats a verdict the app already shows
// somewhere else (the AI tab, Health, the System tab). Pure: no clock, no system calls. Tested in Tests/Buddy.

enum NewsTopic: String, CaseIterable {
    case sessions, quota, health, rest
    var name: String {
        switch self {
        case .sessions: L("A Claude session waits for you", "Phiên Claude chờ bạn")
        case .quota: L("Claude quota runs out early", "Hạn mức Claude sắp cạn sớm")
        case .health: L("Mac health", "Sức khoẻ máy")
        case .rest: L("Time for a break", "Nghỉ giải lao")
        }
    }
    static func read(_ saved: [String]?) -> Set<NewsTopic> { saved.map { Set($0.compactMap(NewsTopic.init)) } ?? Set(allCases) }
}

/// What is true at this moment. nil: not known, so nothing is said and nothing is forgotten.
struct BuddyFacts {
    struct Session: Equatable { var id: String, title: String, open: String? }
    struct Trouble: Equatable { var key: String, title: String, advice: String }
    var waiting: [Session]?
    /// Seconds until the weekly quota runs out, when that comes before it starts over.
    var quotaLeft: Double?
    var rest: (level: String, say: String)?
    var troubles: [Trouble] = []
    var memoryCritical = false
    /// Charge in percent; nil when not read (no battery, or the topic is off).
    var battery: Int?, onAC = false
}

struct BuddyNotice: Equatable {
    /// Where its button leads. `here`: the button does something on the spot (BuddyCompany holds what); `none`: no button.
    enum Place: Equatable { case session(String), sessions, ai, health(String), system, ports, here, none }
    /// nil for what is not one of the reminder topics: a finished command, a reminder you set, a port, the clipboard.
    var topic: NewsTopic?, title: String, detail: String
    var button: String, place: Place
    var cue: BuddyCue? = nil
    /// More buttons, after the main one (what to do with something dropped on it).
    var choices: [String] = []
}

struct BuddyNews {
    /// How long a reminder stays before it goes away by itself, in seconds.
    static let shownFor = 10.0
    /// Between two notices that are not about a session.
    static let gap = 600.0
    /// A trouble that goes on is mentioned again after this long.
    static let again = 86_400.0
    /// When each thing was last said, seconds since 1970. Saved, so a restart does not repeat everything.
    private(set) var told: [String: Double]
    private var seen: Set<String>?          // sessions that were already waiting, or already mentioned
    private var last = -Double.infinity

    init(told: [String: Double] = [:]) { self.told = told }

    /// The next thing worth saying, or nil. `free`: the person is not in the middle of something with the buddy. What can't
    /// be said now is said later, if it is still true.
    mutating func next(_ f: BuddyFacts, wants: Set<NewsTopic>, free: Bool, now: Double, gap: Double = BuddyNews.gap) -> BuddyNotice? {
        told = told.filter { now - $0.value < Self.again && $0.value <= now }
        if f.rest == nil { told = told.filter { !$0.key.hasPrefix("rest.") } }   // rested: the next time counts again

        if let waiting = f.waiting {
            let ids = Set(waiting.map(\.id))
            // The first look, or a topic that is off: take note in silence, so switching it on later is not a flood.
            if seen == nil || !wants.contains(.sessions) { seen = ids } else { seen!.formIntersection(ids) }
            let new = waiting.filter { !seen!.contains($0.id) }
            if free, let first = new.first {
                seen!.formUnion(ids)
                return new.count == 1
                    ? BuddyNotice(topic: .sessions, title: L("A Claude session waits for you", "Một phiên Claude đang chờ bạn"), detail: first.title,
                                  button: first.open == nil ? L("Open sessions", "Mở trang Phiên") : L("Open session", "Mở phiên"), place: first.open.map { .session($0) } ?? .sessions)
                    : BuddyNotice(topic: .sessions, title: L("\(new.count) Claude sessions wait for you", "\(new.count) phiên Claude đang chờ bạn"),
                                  detail: new.prefix(3).map(\.title).joined(separator: ", ") + (new.count > 3 ? "…" : ""), button: L("Open sessions", "Mở trang Phiên"), place: .sessions)
            }
        }
        func fresh(_ key: String) -> Bool { told[key] == nil }
        // Low battery: once at 10%, once more at 5%. Plugging in starts over. At 5% it does not wait for the gap.
        if f.onAC { told = told.filter { !$0.key.hasPrefix("battery.") } }
        let level = f.onAC ? nil : f.battery.flatMap { $0 <= 5 ? 5 : $0 <= 10 ? 10 : nil }
        let low = wants.contains(.health) ? level.flatMap { fresh("battery.\($0)") ? $0 : nil } : nil
        guard free, now - last >= gap || low == 5 else { return nil }
        var pick: (String, BuddyNotice)?
        if let l = low, let b = f.battery {
            pick = ("battery.\(l)", BuddyNotice(topic: .health, title: L("Battery at \(b)%", "Pin còn \(b)%"),
                                              detail: l == 5 ? L("Plug in now, or the Mac will go to sleep.", "Cắm sạc ngay, máy sắp tự ngủ.") : L("Plug in the charger soon.", "Cắm sạc sớm nhé."),
                                              button: "", place: .none, cue: .battery))
        } else if wants.contains(.health), f.memoryCritical, fresh("memory") {
            pick = ("memory", BuddyNotice(topic: .health, title: L("The Mac is almost out of memory", "Máy sắp hết bộ nhớ"), detail: L("Close an app you are not using.", "Đóng bớt app bạn không dùng."),
                                          button: L("See what uses it", "Xem app nào dùng nhiều"), place: .system))
        } else if wants.contains(.quota), let left = f.quotaLeft, fresh("quota") {
            pick = ("quota", BuddyNotice(topic: .quota, title: L("Claude quota runs out in \(Self.time(left))", "Hạn mức Claude còn đủ \(Self.time(left))"),
                                         detail: L("That is before the week starts over, at your current pace.", "Với nhịp dùng hiện tại, hạn mức cạn trước khi sang tuần mới."), button: L("See quota", "Xem hạn mức"), place: .ai))
        } else if wants.contains(.health), let t = f.troubles.first(where: { fresh("health." + $0.key) }) {
            pick = ("health." + t.key, BuddyNotice(topic: .health, title: t.title, detail: t.advice, button: L("Open Health", "Mở Sức khoẻ"), place: .health(t.key)))
        } else if wants.contains(.rest), let r = f.rest, fresh("rest." + r.level) {
            pick = ("rest." + r.level, BuddyNotice(topic: .rest, title: L("Time for a break", "Nghỉ một chút nhé"), detail: r.say, button: L("Open AI tab", "Mở tab AI"), place: .ai))
        }
        guard let (key, notice) = pick else { return nil }
        told[key] = now; last = now
        return notice
    }

    static func time(_ seconds: Double) -> String {
        let h = Int(seconds / 3600)
        if h >= 48 { return L("\(h / 24) days", "\(h / 24) ngày") }
        if h >= 1 { return L(h == 1 ? "1 hour" : "\(h) hours", "\(h) giờ") }
        return L("under an hour", "chưa tới 1 giờ")
    }
}
