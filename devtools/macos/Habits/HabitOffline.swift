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
            if let v = (obj[p.rawValue] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { parts[p] = String(v.prefix(120)) }
        }
        if parts.isEmpty { return nil }
    }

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
