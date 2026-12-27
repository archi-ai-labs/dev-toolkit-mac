import Foundation

/// What is left of today, in the order of the day: the habits and the reminders you set, in one list. Pure; the card that
/// shows it is BuddyTodayView.swift. Tested in Tests/Buddy.
struct TodayList: Equatable {
    struct Item: Equatable, Identifiable {
        enum From: Equatable { case habit(HabitPlan.Row), reminder(BuddyReminder) }
        var from: From, text: String
        /// Minutes after midnight. nil: no known time.
        var at: Int?
        var late = false
        var id: String { switch from { case .habit(let r): "h" + r.id; case .reminder(let r): "r" + r.id } }
        var reminds: Bool { if case .reminder = from { true } else { false } }
    }
    var left: [Item] = [], done: [Item] = []
    var isEmpty: Bool { left.isEmpty && done.isEmpty }

    init() {}
    /// `fired`: reminders already said today and not ticked yet; `gone`: those ticked today.
    init(plan: HabitPlan?, reminders: [BuddyReminder], kept: Kept, now: Date, cal: Calendar = .current) {
        func item(_ r: BuddyReminder) -> Item {
            let d = Date(timeIntervalSince1970: r.at), c = cal.dateComponents([.hour, .minute], from: d)
            return Item(from: .reminder(r), text: r.what.isEmpty ? L("Reminder", "Lời hẹn") : r.what, at: (c.hour ?? 0) * 60 + (c.minute ?? 0), late: d <= now)
        }
        // The habits come in the order of the day, which may end past midnight: a time that goes back belongs to the end.
        var key = 0, all: [(key: Int, item: Item)] = []
        for r in plan?.rows ?? [] where r.state != "skipped" {
            if let at = r.at { key = at + (at < key % 1440 || key >= 1440 ? 1440 : 0) }
            let i = Item(from: .habit(r), text: r.text, at: r.at, late: r.late)
            if r.done { done.append(i) } else { all.append((key, i)) }
        }
        let coming = reminders.filter { cal.isDate(Date(timeIntervalSince1970: $0.at), inSameDayAs: now) }
        for r in kept.today(now, cal).fired + coming {
            let i = item(r), k = i.at ?? 0
            all.insert((k, i), at: all.firstIndex { $0.key > k } ?? all.count)
        }
        left = all.map(\.item)
        done += kept.today(now, cal).gone.map { var i = item($0); i.late = false; return i }
    }

    /// How long until then, in few words. nil: its time has gone by.
    static func away(_ at: Int, now: Int) -> String? {
        let d = at - now, h = d / 60, m = d % 60
        if d <= 0 { return nil }
        if h == 0 { return L("in \(m) min", "còn \(m) phút") }
        return m == 0 || h > 2 ? L("in \(h) h", "còn \(h) giờ") : L("in \(h) h \(m) min", "còn \(h) giờ \(m) phút")
    }

    /// The reminders of today that are no longer waiting for their time: kept so that one you were told about stays on the
    /// list until you tick it, and a tick can be taken back.
    struct Kept: Equatable, Codable {
        var fired: [BuddyReminder] = [], gone: [BuddyReminder] = []
        /// Yesterday's are over.
        func today(_ now: Date, _ cal: Calendar = .current) -> Kept {
            func of(_ l: [BuddyReminder]) -> [BuddyReminder] { l.filter { cal.isDate(Date(timeIntervalSince1970: $0.at), inSameDayAs: now) } }
            return Kept(fired: of(fired), gone: of(gone))
        }
        mutating func tick(_ r: BuddyReminder) { fired.removeAll { $0.id == r.id }; gone.append(r) }
        /// True: its time is still to come, so it goes back among the reminders.
        mutating func untick(_ r: BuddyReminder, now: Date) -> Bool {
            gone.removeAll { $0.id == r.id }
            if r.at > now.timeIntervalSince1970 { return true }
            fired.append(r); fired.sort { $0.at < $1.at }
            return false
        }
    }
}
