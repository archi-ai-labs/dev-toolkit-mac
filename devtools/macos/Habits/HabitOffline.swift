import Foundation

// The habits in the buddy's chat, without any AI: a habit done told in passing, a new habit's draft, today's habits in words.
// Pure: Habits feeds it the store's answers. Tested in Tests/Buddy (with the chat) and Tests/Habits.

/// Words without their marks, for matching what people type without diacritics: "Máy đang thế nào" → "may dang the nao".
enum Fold {
    static func plain(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "đ", with: "d")
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    static func words(_ s: String) -> [String] { plain(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    /// Typed without any marks at all ("may dang the nao"), so marked keywords may be matched without theirs.
    static func unmarked(_ s: String) -> Bool { plain(s) == s.lowercased() }
}

/// A habit as the chat needs it for today (Habits reads it from the habit rules' today()).
struct HabitToday: Equatable {
    var text: String, behavior: String? = nil, identity: String? = nil, after: String? = nil
    /// "pending", "done", "skipped", "paused", "notScheduled", "beforeStart".
    var state: String
    var timeMin: Int? = nil
    var rhythm: String? = nil
    var id: String = ""
}

/// Today as a schedule: what is due, in the order of the day (the habit rules' `day`), what is done and what comes next.
struct HabitPlan: Equatable {
    struct Row: Equatable, Identifiable {
        var id: String, text: String, after: String? = nil
        /// Minutes after midnight: its own time, or the one it gets from what it follows. nil: no known time.
        var at: Int? = nil
        /// "pending", "done" or "skipped".
        var state: String
        /// Still to do, and its time has gone by.
        var late = false
        var done: Bool { state == "done" }
    }
    var rows: [Row] = []
    var next: String?
    /// There are habits at all, though none may be due today.
    var any = false

    var doneCount: Int { rows.filter(\.done).count }
    /// What today asks for: a day skipped on purpose is not counted.
    var total: Int { rows.filter { $0.state != "skipped" }.count }
    var left: Int { rows.filter { $0.state == "pending" }.count }
    var nextRow: Row? { rows.first { $0.id == next && $0.state == "pending" } ?? rows.first { $0.state == "pending" } }

    init(rows: [Row], next: String? = nil, any: Bool = true) { self.rows = rows; self.next = next; self.any = any }

    /// `habits` by id, `day`: ids in order with their times. A habit missing from `day` goes last rather than unseen.
    init(habits: [HabitToday], day: [(id: String, at: Int?, past: Bool)], next: String?) {
        let known = Dictionary(habits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), placed = Set(day.map(\.id))
        let order = day + habits.filter { !placed.contains($0.id) }.map { (id: $0.id, at: $0.timeMin, past: false) }
        rows = order.compactMap { d in
            guard let h = known[d.id], ["pending", "done", "skipped"].contains(h.state) else { return nil }
            return Row(id: h.id, text: h.text, after: h.after, at: d.at, state: h.state, late: d.past && h.state == "pending")
        }
        self.next = next; any = !habits.isEmpty
    }

    static func clock(_ min: Int) -> String { String(format: "%02d:%02d", (min / 60) % 24, min % 60) }

    /// The day in a few words, for a heading.
    var headline: String {
        if !any { return L("No habits yet", "Chưa có thói quen nào") }
        if rows.isEmpty { return L("Nothing due today", "Hôm nay không có việc nào") }
        if left > 0 { return L("\(left) left today", "Hôm nay còn \(left) việc") }
        return doneCount > 0 ? L("All done for today", "Hôm nay xong hết rồi") : L("Nothing left today", "Hôm nay không còn việc nào")
    }
    /// The one to do now: "21:00 · Mở sách, đọc 1 trang".
    var nextWords: String? { nextRow.map { r in (r.at.map { Self.clock($0) + " · " } ?? "") + r.text } }

    /// As a Markdown list: what a copied or kept answer says in place of the drawing.
    var markdown: String {
        rows.map { r in
            "- " + (r.done ? "✓ " : r.state == "skipped" ? "– " : "○ ") + (r.at.map { Self.clock($0) + " " } ?? "") + r.text
        }.joined(separator: "\n")
    }
}

/// "đọc sách rồi nhé": a habit done, told in passing. Found here, before any AI, so the Log button comes at once, offline too.
enum HabitDone {
    /// Words that say it is done.
    static let marks: Set<String> = ["roi", "xong", "done", "did", "finished"]
    static let leads = ["da ", "vua ", "vua moi ", "i ", "just "]
    /// Words that say it is not.
    static let nots: Set<String> = ["chua", "khong", "chang", "not", "didn", "didnt", "never", "quen"]
    static let filler: Set<String> = ["roi", "xong", "da", "vua", "moi", "nhe", "nha", "nhen", "minh", "toi", "em", "anh", "hom", "nay",
                                      "done", "did", "finished", "i", "just", "the", "my", "a", "today", "ok", "oke", "okay", "cai", "viec",
                                      "duoc", "het", "luon", "sang", "chieu", "la", "va", "voi", "cung", "tui", "to", "bao", "nho", "ghi", "giup"]

    /// The one habit still waiting today that the words name, or nil when unsure.
    static func match(_ text: String, habits: [HabitToday]) -> HabitToday? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 4, t.count <= 80, !t.contains("?"), !t.hasPrefix("/") else { return nil }
        let plain = Fold.plain(t), words = Fold.words(t)
        guard !words.contains(where: nots.contains),
              words.contains(where: marks.contains) || leads.contains(where: plain.hasPrefix) else { return nil }
        let content = Set(words.filter { !filler.contains($0) })
        guard !content.isEmpty else { return nil }
        let scored = habits.filter { $0.state == "pending" }.map { h -> (HabitToday, Double) in
            let own = Set(Fold.words([h.text, h.behavior ?? "", h.identity ?? ""].joined(separator: " ")))
            let hit = content.intersection(own)
            return (h, hit.contains { $0.count >= 3 } || hit.count >= 2 ? Double(hit.count) / Double(content.count) : 0)
        }.sorted { $0.1 > $1.1 }
        guard let best = scored.first, best.1 >= 0.5, scored.dropFirst().first.map({ $0.1 < best.1 }) ?? true else { return nil }
        return best.0
    }

    /// The offer that logs it today, as the chat's [[habit …]] would.
    static func offer(_ h: HabitToday) -> String { json(["do": "log", "habit": h.text, "day": "today"]) }
}

/// A new habit being put together in the chat, one part at a time. The model writes what it knows as [[habit-draft {…}]];
/// the app shows the four parts and makes the habit only when all are there and the person presses Create.
struct HabitDraft: Equatable {
    enum Part: String, CaseIterable { case identity, after, place = "where", text }
    var parts: [Part: String] = [:]

    init(_ parts: [Part: String] = [:]) { self.parts = parts }

    /// What the model wrote between the brackets. nil: not a JSON object, or nothing usable in it.
    init?(json: String) {
        guard json.count <= 2_000, let obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        for p in Part.allCases {
            if let v = (obj[p.rawValue] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !Self.blank(v) { parts[p] = String(v.prefix(120)) }
        }
        if parts.isEmpty { return nil }
    }

    /// Nothing, or only the "…" of the pattern the model was shown.
    static func blank(_ s: String) -> Bool { s.trimmingCharacters(in: CharacterSet(charactersIn: "….").union(.whitespacesAndNewlines)).isEmpty }

    var missing: [Part] { Part.allCases.filter { parts[$0] == nil } }
    var complete: Bool { missing.isEmpty }
    /// The offer that makes it, for the habit rules: only once all four parts are there.
    var offer: String? {
        guard complete else { return nil }
        var o: [String: String] = ["do": "new"]
        for (p, v) in parts { o[p.rawValue] = v }
        return HabitDone.json(o)
    }

    /// Why Create cannot be pressed yet, or nil when it can.
    var blocked: String? { missing.first.map { L("Still missing: ", "Còn thiếu: ") + Self.name($0).lowercased() } }

    static func name(_ p: Part) -> String {
        switch p {
        case .identity: L("Who you are becoming", "Bạn muốn là")
        case .after: L("Right after", "Sau việc")
        case .place: L("Where", "Ở đâu")
        case .text: L("Two-minute version", "Bản 2 phút")
        }
    }
}

extension HabitDone {
    static func json(_ o: [String: String]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return "{}" }
        return String(data: d, encoding: .utf8) ?? "{}"
    }
}

/// What the offline chat says about today's habits, from the data on this Mac.
enum HabitWords {
    static func today(_ habits: [HabitToday]) -> String {
        let waiting = habits.filter { $0.state == "pending" }, done = habits.filter { $0.state == "done" }
        if habits.isEmpty { return L("You have no habits yet. Start one under Personal › Habits, or tell me about it once an AI is connected.", "Bạn chưa có thói quen nào. Bắt đầu ở Cá nhân › Thói quen, hoặc kể mình nghe khi đã kết nối AI.") }
        if waiting.isEmpty { return L("All done for today: \(done.count) of \(done.count).", "Hôm nay xong hết rồi: \(done.count)/\(done.count) việc.") }
        let list = waiting.prefix(4).map { h in "“\(h.text)”" + (h.after.map { L(" after \($0)", " sau \($0)") } ?? "") }.joined(separator: ", ")
        return L("\(waiting.count) left today: \(list).", "Hôm nay còn \(waiting.count) việc: \(list).") + (done.isEmpty ? "" : L(" Done: \(done.count).", " Đã xong \(done.count)."))
    }
}
