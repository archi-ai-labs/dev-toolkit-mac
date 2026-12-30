import Foundation

// What the chat answers by itself, before any AI: commands that start with /, setting up which AI answers, and (with no AI)
// simple questions about the Mac. Pure.

enum ChatCommand: String, CaseIterable {
    case new, clear, task, focus, ai, model, offline, weather, news, follow, scene, start, help

    var about: String {
        switch self {
        case .new: L("New conversation", "Cuộc trò chuyện mới")
        case .clear: L("Clear the conversation", "Xoá cuộc trò chuyện")
        case .task: L("Give a task", "Giao việc")
        case .focus: L("Focus timer: /focus 40, /focus stop", "Hẹn giờ tập trung: /focus 40, /focus stop")
        case .ai: L("Choose the AI", "Chọn AI")
        case .model: L("Choose the model", "Chọn mô hình")
        case .offline: L("Answer without AI", "Trả lời không cần AI")
        case .weather: L("Weather: /weather, /weather Paris", "Thời tiết: /weather, /weather Huế")
        case .news: L("Today's headlines", "Tin mới")
        case .follow: L("Follow a topic: /follow gold price", "Theo dõi: /follow giá vàng")
        case .scene: L("Holiday scene: /scene tet", "Cảnh ngày lễ: /scene tet")
        case .start: L("Getting started", "Làm quen")
        case .help: L("What I can do", "Mình làm được gì")
        }
    }
    /// Other names for it. Commands are English words only.
    var also: [String] {
        switch self {
        case .new: []
        case .clear: ["reset"]
        case .task: ["agent"]
        case .focus: ["timer", "pomodoro"]
        case .ai: ["setup", "connect"]
        case .model: ["models"]
        case .offline, .weather: []
        case .news: ["headlines"]
        case .follow: ["unfollow"]
        case .scene: ["scenes", "holiday"]
        case .start: ["tour", "welcome"]
        case .help: ["?"]
        }
    }
    /// The commands a half-typed "/…" may still be.
    static func matching(_ draft: String) -> [ChatCommand] {
        guard draft.hasPrefix("/"), !draft.contains(" ") else { return [] }
        let w = draft.dropFirst().lowercased()
        return allCases.filter { w.isEmpty || $0.rawValue.hasPrefix(w) || $0.also.contains { $0.hasPrefix(w) } }
    }
}

/// A question about the Mac that needs no AI.
enum MacQuestion: String, CaseIterable {
    case status, quota, cpu, ram, battery, disk, network, ports, apps, busy, habits, time, devtools, size, hello

    var words: [String] {
        switch self {
        case .status: ["máy đang thế nào", "máy thế nào", "tình trạng máy", "máy sao rồi", "how is my mac", "how's my mac", "mac doing"]
        case .quota: ["hạn mức", "quota", "usage limit", "rate limit"]
        case .devtools: ["dev buddy làm được", "dev buddy có gì", "what can dev buddy", "dev tools làm được", "dev tools có gì", "what can dev tools"]
        case .size: ["thu nhỏ", "phóng to", "to lên", "nhỏ lại", "smaller", "bigger"]
        case .cpu: ["cpu", "chip", "vi xử lý", "processor"]
        case .ram: ["ram", "bộ nhớ", "memory"]
        case .battery: [" pin ", " pin?", "battery", "sạc"]
        case .disk: ["ổ đĩa", "ổ cứng", "dung lượng", "disk", "storage", "còn trống", "free space"]
        case .network: ["mạng", "wifi", "wi-fi", "địa chỉ ip", " ip", "ip ", "internet", "network", "dns", "router"]
        case .ports: ["cổng", "port", "server", "localhost"]
        case .apps: ["app nào", "ứng dụng", "app đang mở", "open apps", "apps"]
        case .busy: ["tiến trình", "process", "ngốn", "nặng máy", "chậm", "lag", "busy"]
        case .habits: ["thói quen", "còn việc gì", "việc gì hôm nay", "hôm nay làm gì", "habit", "what's left today", "left to do today"]
        case .time: ["mấy giờ", "giờ rồi", "hôm nay", "ngày mấy", "what time", "date today", "thứ mấy"]
        case .hello: ["xin chào", " chào", "hello", " hi ", " hey ", " alo "]
        }
    }
}

enum BuddyRoute: Equatable {
    case command(ChatCommand)
    /// "dùng groq": the connection to switch to, by its id.
    case use(String)
    /// "kết nối AI": show the ways.
    case setup
    case mac([MacQuestion])
    /// A holiday greeting: its scene plays.
    case scene(HolidayScene)
    /// "mở terminal": Dev Buddy's own window comes up. Nothing is run or typed in it.
    case terminal
}

/// "/focus 40" → 40 minutes, "/focus" → 25, "/focus stop" → stop (0). nil: not understood.
enum FocusWords {
    static func minutes(_ text: String) -> Int? {
        let rest = text.split(separator: " ", maxSplits: 1).dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        if rest.isEmpty { return 25 }
        if ["stop", "off", "end", "dừng", "tắt", "thôi"].contains(rest) { return 0 }
        let digits = rest.prefix { $0.isNumber }
        guard let m = Int(digits), (1...180).contains(m) else { return nil }
        return m
    }
}

/// Without the model's own judgement (no lookups): an order to do something on the Mac, said plainly. Anything unsure is a
/// question, and a task still only shows a plan to approve. Pure. Tested in Tests/Buddy.
enum BuddyIntent {
    static let verbs = ["mở", "tạo", "đóng", "tắt", "bật", "xoá", "xóa", "di chuyển", "chuyển", "đổi tên", "sắp xếp", "dọn", "gõ", "điền", "gửi", "lưu", "chép", "sao chép", "dán", "thêm", "nén", "giải nén", "cài", "gỡ", "khởi động lại", "chụp",
                        "open", "create", "make", "close", "quit", "turn on", "turn off", "delete", "remove", "move", "rename", "sort", "clean up", "type", "fill", "send", "save", "copy", "paste", "add", "zip", "unzip", "install", "uninstall", "restart", "take a screenshot"]
    static let asks = ["?", "làm sao", "làm thế nào", "cách ", "thế nào", "là gì", "bằng gì", "có nên", "có thể", "được không", "tại sao", "vì sao", "ở đâu",
                       "how ", "what ", "why ", "where ", "which ", "can i", "should i", "is it", "how do"]
    static let polite = ["hãy ", "giúp tôi ", "giúp mình ", "giúp ", "làm ơn ", "bạn ", "please ", "can you ", "could you ", "go ahead and "]

    static func isTask(_ text: String) -> Bool {
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 4, t.count <= 400, !t.hasPrefix("/") else { return false }
        if asks.contains(where: { t.contains($0) }) { return false }
        for _ in 0..<2 { if let p = polite.first(where: { t.hasPrefix($0) }) { t = String(t.dropFirst(p.count)) } }
        return verbs.contains { t == $0 || t.hasPrefix($0 + " ") }
    }
}

enum BuddyRouter {
    /// Anywhere in the message: "my key is sk-ant-…" too.
    static func looksLikeKey(_ text: String) -> Bool {
        text.split(whereSeparator: { $0.isWhitespace || "\"'`:=,;()<>".contains($0) }).contains { w in
            w.count >= 20 && ["sk-ant-", "sk-or-", "gsk_", "sk-proj-", "AIza"].contains { w.hasPrefix($0) }
        }
    }

    /// What to do with what was typed, or nil to hand it to the AI. `offline`: there is no AI, so questions are answered here.
    static func route(_ text: String, offline: Bool, day: BuddyDay? = BuddyDay.on(Date())) -> BuddyRoute? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("/") {
            let word = t.dropFirst().split(separator: " ").first.map { $0.lowercased() } ?? ""
            if let c = ChatCommand.allCases.first(where: { $0.rawValue == word || $0.also.contains(word) }) { return .command(c) }
            return .command(.help)
        }
        if let s = HolidayWords.greeting(t, day: day) { return .scene(s) }
        // Only a message that is nothing but "switch to X" is taken as one: "how do I use claude code hooks?" goes to the AI.
        var bare = t.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!?,"))
        for filler in [" nhé", " nha", " đi", " thôi", " luôn", " giúp mình", " giúp tôi", " please", " instead"] where bare.hasSuffix(filler) { bare.removeLast(filler.count) }
        if let verb = ["dùng ", "chuyển sang ", "đổi sang ", "kết nối ", "kết nối với ", "use ", "switch to ", "connect ", "connect to "].filter({ bare.hasPrefix($0) }).max(by: { $0.count < $1.count }) {
            let rest = String(bare.dropFirst(verb.count)).trimmingCharacters(in: .whitespaces)
            if let c = Connection.all.first(where: { $0.words.contains(rest) }) { return .use(c.id) }
            if ["ai", "model", "mô hình", "ai khác", "model khác", "mô hình khác", "an ai", "another ai", "another model"].contains(rest) { return .setup }
        }
        if ["cài ai", "cài đặt ai", "thiết lập ai", "setup ai", "set up ai", "chọn ai", "đổi ai"].contains(bare) { return .setup }
        if opensTerminal(bare) { return .terminal }
        guard offline else { return nil }
        return .mac(questions(t))
    }

    /// Only the window, asked for and nothing more: "mở terminal và chạy ls" is a task for the AI, with its plan to approve.
    private static func opensTerminal(_ bare: String) -> Bool {
        var w = Fold.words(bare)
        if let p = [["giup", "minh"], ["giup", "toi"], ["can", "you"], ["could", "you"], ["hay"], ["please"]].first(where: { w.starts(with: $0) }) { w.removeFirst(p.count) }
        return ["mo terminal", "mo cua so terminal", "bat terminal", "open terminal", "open the terminal", "open a terminal", "show terminal", "show the terminal"].contains(w.joined(separator: " "))
    }

    /// The questions about the Mac in what was typed. Typed without marks ("may dang the nao"), the keywords are matched
    /// without theirs too, as whole words, so "cong" never hides inside "cong viec" in a marked sentence.
    static func questions(_ text: String) -> [MacQuestion] {
        let low = " " + text.lowercased() + " ", bare = Fold.unmarked(text)
        let plain = " " + Fold.words(text).joined(separator: " ") + " "
        let found = MacQuestion.allCases.filter { q in
            q.words.contains { w in
                if low.contains(w) { return true }
                guard bare else { return false }
                let k = Fold.words(w).joined(separator: " ")
                return !k.isEmpty && plain.contains(" " + k + " ")
            }
        }
        // "chào, cpu sao rồi": the question, not the greeting. "Máy thế nào" says it all; the parts it covers are not repeated.
        var asked = found.count > 1 ? found.filter { $0 != .hello } : found
        // "App nào ngốn máy nhất": the busiest, not the list of open ones.
        if asked.contains(.busy) { asked.removeAll { $0 == .apps } }
        if asked.contains(.status) { asked.removeAll { [.cpu, .ram, .battery, .disk].contains($0) } }
        // "hôm nay còn việc gì": the habits, not the date.
        if asked.contains(.habits) { asked.removeAll { $0 == .time } }
        return asked
    }
}

/// Answers made of the Mac's own numbers, in plain words. `reading` is what the strip shows.
enum OfflineAnswer {
    static func text(_ q: MacQuestion, _ r: BuddyReading, now: Date = Date(), lookups: (MacQuestion) -> String? = { _ in nil }) -> String {
        switch q {
        case .status:
            let parts = [MacQuestion.cpu, .ram, .battery, .disk].map { text($0, r) }.filter { $0 != unknown && $0 != noBattery }
            return parts.isEmpty ? unknown : parts.joined(separator: " ")
        case .quota:
            guard let q = r.quota else { return L("I can't see the Claude quota yet. Turn on Claude in the menu bar.", "Mình chưa thấy hạn mức Claude. Bật mục Claude trên thanh menu nhé.") }
            return L("Claude quota used (5 hours · 7 days): \(q).", "Hạn mức Claude đã dùng (5 giờ · 7 ngày): \(q).") + (r.quotaShort ? L(" At this pace the week runs out early.", " Cứ đà này sẽ hết trước cuối tuần.") : "")
        case .devtools:
            return L("Dev Buddy keeps these in one place.", "Dev Buddy gom những việc này vào một chỗ.")
        case .size: return L("Right-click me, then Size.", "Bấm chuột phải vào mình, chọn Kích thước.")
        case .cpu: return r.cpu.map { L("The CPU is at \(Int($0.rounded()))%.", "CPU đang dùng \(Int($0.rounded()))%.") + (InfoAlarm.level(.cpu, r) > .normal ? L(" That's busy.", " Hơi bận đấy.") : "") } ?? unknown
        case .ram:
            guard let m = r.ram else { return unknown }
            let p = InfoAlarm.level(.ram, r) == .hot ? L(" Memory is almost full.", " Bộ nhớ sắp đầy.") : r.pressure >= 2 ? L(" Memory is getting tight.", " Bộ nhớ hơi căng.") : InfoAlarm.level(.ram, r) > .normal ? L(" That's high.", " Hơi cao.") : ""
            return L("Memory is \(Int(m.rounded()))% used.", "RAM đang dùng \(Int(m.rounded()))%.") + p
        case .battery:
            guard let b = r.battery else { return noBattery }
            return L("Battery at \(b)%", "Pin còn \(b)%") + (r.onAC ? L(", charging.", ", đang cắm sạc.") : ".")
        case .disk:
            return r.diskFree.map { L("\(MacFacts.bytes($0)) free on the disk.", "Ổ đĩa còn trống \(MacFacts.bytes($0)).") } ?? unknown
        case .time:
            let f = DateFormatter(); f.locale = Locale(identifier: Lang.current == .vi ? "vi_VN" : "en_US"); f.dateFormat = Lang.current == .vi ? "H:mm, EEEE d/M/yyyy" : "h:mm a, EEEE, MMMM d"
            return L("It's \(f.string(from: now)).", "Bây giờ là \(f.string(from: now)).")
        case .hello: return L("Hi! I'm offline, so I can answer simple things about this Mac. Type / to see what I can do.", "Chào bạn! Mình đang ngoại tuyến, hỏi mình về máy nhé. Gõ / để xem mình làm được gì.")
        case .network, .ports, .apps, .busy, .habits: return lookups(q) ?? unknown
        }
    }
    /// The whole offline answer: cards for the numbers, and words for the rest. The words never read a card out again;
    /// over cards they say what the numbers mean.
    static func reply(_ asked: [MacQuestion], _ r: BuddyReading, now: Date = Date(), lookups: (MacQuestion) -> String? = { _ in nil }) -> (cards: [MacFact], text: String) {
        let cards = MacFacts.cards(asked, r)
        var carded: Set<MacQuestion> = cards.isEmpty ? [] : [.status, .cpu, .ram, .battery, .disk]
        let quota = asked.contains(.quota) ? MacFacts.quota(r) : []
        let time = asked.contains(.time) ? [MacFacts.time(now)] : []
        if !time.isEmpty { carded.insert(.time) }   // the card says it all
        var parts = asked.filter { !carded.contains($0) }.map { q in
            q != .quota || quota.isEmpty ? text(q, r, lookups: lookups)
                : r.quotaShort ? L("At this pace the Claude week runs out early.", "Cứ đà này hạn mức Claude sẽ hết trước cuối tuần.")
                : L("Your Claude quota so far.", "Hạn mức Claude bạn đã dùng tới giờ.")
        }
        if !cards.isEmpty { parts.insert(verdict(cards), at: 0) }
        return (time + cards + quota, parts.joined(separator: " "))
    }

    /// What Dev Buddy does, a row for each part.
    static var parts: AnswerCard {
        AnswerCard(rows: [
            .init(icon: "gauge.with.dots.needle.50percent", title: L("Numbers in the menu bar", "Số liệu trên thanh menu"), detail: L("CPU, RAM and Claude quota", "CPU, RAM, hạn mức Claude")),
            .init(icon: "leaf", title: L("Habits", "Thói quen"), detail: L("Today's schedule, ticked right here", "Lịch hôm nay, đánh dấu ngay tại đây")),
            .init(icon: "doc.on.clipboard", title: L("Clipboard", "Kho chép"), detail: L("History, translation, decoding", "Lịch sử chép, dịch, giải mã")),
            .init(icon: "network", title: L("Ports", "Cổng"), detail: L("Which servers run, and what is safe to stop", "Máy chủ nào đang chạy, cái nào tắt được")),
            .init(icon: "heart.text.square", title: L("Mac health", "Sức khoẻ máy"), detail: L("Warns before something goes wrong", "Báo trước khi có vấn đề")),
            .init(icon: "lock.shield", title: L("Vault", "Két"), detail: L("Keeps API keys behind Touch ID", "Cất khoá API sau Touch ID")),
        ])
    }

    /// /help: each row is a question or a command, asked when pressed.
    static func helpCard(habits: Bool) -> AnswerCard {
        var rows: [AnswerCard.Row] = [
            .init(icon: "laptopcomputer", title: L("How is my Mac?", "Máy đang thế nào?"), detail: L("CPU, RAM, battery, disk", "CPU, RAM, pin, ổ đĩa"), say: L("How is my Mac?", "Máy đang thế nào?")),
            .init(icon: "flame", title: L("Which apps use the most?", "App nào ngốn máy nhất?"), say: L("Which apps use the most?", "App nào ngốn máy nhất?")),
            .init(icon: "network", title: L("Which ports are open?", "Cổng nào đang mở?"), say: L("Which ports are open?", "Cổng nào đang mở?")),
        ]
        if habits { rows.append(.init(icon: "leaf", title: L("What's left today?", "Hôm nay còn việc gì?"), detail: L("Your habits, in order", "Thói quen, theo thứ tự trong ngày"), say: L("What's left today?", "Hôm nay còn việc gì?"))) }
        rows += [
            .init(icon: "cloud.sun", title: L("What's the weather today?", "Thời tiết hôm nay?"), value: "/weather", say: "/weather"),
            .init(icon: "newspaper", title: L("Any news?", "Có tin gì mới?"), value: "/news", say: "/news"),
            .init(icon: "dot.radiowaves.left.and.right", title: L("What I follow", "Mục đang theo dõi"), value: "/follow", say: "/follow"),
            .init(icon: "timer", title: L("Focus for 25 minutes", "Tập trung 25 phút"), value: "/focus", say: "/focus 25"),
            .init(icon: "gift", title: L("Play a holiday scene", "Xem cảnh ngày lễ"), value: "/scene", say: "/scene"),
            .init(icon: "sparkles", title: L("Choose the AI that answers", "Chọn AI trả lời"), value: "/ai", say: "/ai"),
            .init(icon: "hand.wave", title: L("The first steps again", "Xem lại phần làm quen"), value: "/start", say: "/start"),
        ]
        return AnswerCard(rows: rows, note: L("Type / to see every command.", "Gõ / để xem mọi lệnh."))
    }

    /// /scene alone: every scene, played when pressed.
    static var sceneCard: AnswerCard {
        AnswerCard(rows: HolidayScene.allCases.map { s in
            let name = s.name.components(separatedBy: ": "), word = "/scene " + HolidayWords.command(s)
            return .init(icon: s.icon, title: name[0], detail: name.count > 1 ? name[1].prefix(1).uppercased() + name[1].dropFirst() : "", value: word, say: word)
        }, note: L("Or just wish me a merry Christmas, a happy new year…", "Hoặc cứ chúc mình: Giáng sinh vui vẻ, chúc mừng năm mới…"))
    }

    /// One line over the cards: what needs a look, or that all is well.
    static func verdict(_ cards: [MacFact]) -> String {
        let flagged = cards.filter { $0.warn != nil }
        guard let first = flagged.first else { return cards.count == 1 ? L("That's fine.", "Mức này ổn.") : L("All fine.", "Máy đang ổn.") }
        let what = "\(first.label.components(separatedBy: ",")[0]) " + (first.warn ?? "").lowercased()
        let rest = cards.count > flagged.count ? L(", the rest is fine.", ", còn lại ổn.") : "."
        return L("\(what.prefix(1).uppercased() + what.dropFirst())\(rest)", "\(what.prefix(1).uppercased() + what.dropFirst())\(rest)")
    }

    /// The questions worth pressing next, after an answer to `asked`: never one just answered, three at most.
    /// Each one is answered offline (Tests/Buddy checks they route back to their question).
    static func next(after asked: [MacQuestion], habits: Bool) -> [String] {
        var out: [(MacQuestion, String)] = [
            (.busy, L("Which apps use the most?", "App nào ngốn máy nhất?")),
            (.ports, L("Which ports are open?", "Cổng nào đang mở?")),
        ]
        if habits { out.append((.habits, L("What's left today?", "Hôm nay còn việc gì?"))) }
        out += [(.status, L("How is my Mac?", "Máy đang thế nào?")), (.network, L("How is the network?", "Mạng thế nào?"))]
        let covered = asked.contains(.status) ? asked + [.cpu, .ram, .battery, .disk] : asked
        return Array(out.filter { !covered.contains($0.0) }.map(\.1).prefix(3))
    }

    /// Nothing matched: the three questions closest to what was typed, by shared words, to press instead.
    static func closest(_ text: String, habits: Bool) -> [String] {
        var all = [L("How is my Mac?", "Máy đang thế nào?"), L("Which apps use the most?", "App nào ngốn máy nhất?"), L("Which ports are open?", "Cổng nào đang mở?"),
                   L("How much disk is free?", "Ổ đĩa còn trống bao nhiêu?"), L("How is the network?", "Mạng thế nào?"), L("What time is it?", "Mấy giờ rồi?")]
        if habits { all.insert(L("What's left today?", "Hôm nay còn việc gì?"), at: 1) }
        // Question words say nothing about which question: only what it is about counts.
        let asking: Set<String> = ["the", "nao", "bao", "nhieu", "gi", "con", "dang", "la", "co", "khong", "roi", "sao", "how", "is", "the", "what", "which", "my", "are", "it"]
        let said = Set(Fold.words(text)).subtracting(asking)
        func score(_ q: String) -> Int { Set(Fold.words(q)).intersection(said).count }
        let ranked: [(q: String, n: Int, i: Int)] = all.enumerated().map { (q: $0.element, n: score($0.element), i: $0.offset) }
        let sorted = ranked.sorted { $0.n != $1.n ? $0.n > $1.n : $0.i < $1.i }
        return sorted.prefix(3).map { $0.q }
    }

    static var noBattery: String { L("I can't see a battery on this Mac.", "Mình không thấy pin trên máy này.") }
    static var unknown: String { L("I don't have that number yet. Try again in a moment.", "Mình chưa có số này. Thử lại sau chút nhé.") }
    /// Nothing matched: what it can do without AI.
    static var cannot: String {
        L("I didn't catch that offline. One of these, maybe? Or type /ai to connect an AI.",
          "Ngoại tuyến mình chưa hiểu câu này. Có phải bạn muốn hỏi một trong mấy câu dưới? Hoặc gõ /ai để kết nối AI.")
    }
    static var help: String {
        L("I can do these right away. Press one to try it.", "Mình làm được ngay mấy việc này. Bấm để thử.")
    }
}
