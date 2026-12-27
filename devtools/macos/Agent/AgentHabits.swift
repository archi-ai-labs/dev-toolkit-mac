import Foundation

// Goals ("I am someone who…", with the outcome wanted) and habits, for agents. Reading is from the store's document;
// every change is a command or an offer of the habit rules (nep/src/core), so no rule is written again here. One change
// is one write through HabitStore.commit, the same path as the chat's.

extension AgentCore {
    private static let maps = ["identities", "entries", "habits", "checkIns", "breakPlans"]
    private typealias Object = [String: Any]

    private func store() throws -> HabitStore {
        guard let habits else { throw AgentError("This copy of Dev Buddy has no habits.") }
        if case .readOnly(let code, _) = habits.state {
            throw AgentError("The habits file can't be read (\(code)), so nothing is read or changed. Ask the user to open Habits in Dev Buddy.")
        }
        return habits
    }

    private static func parse(_ document: String) -> Object {
        (try? JSONSerialization.jsonObject(with: Data(document.utf8))) as? Object ?? [:]
    }
    private static func map(_ doc: Object, _ key: String) -> [String: Object] { doc[key] as? [String: Object] ?? [:] }

    private static func clock(_ minute: Any?) -> String? {
        (minute as? NSNumber).map { String(format: "%02d:%02d", $0.intValue / 60, $0.intValue % 60) }
    }
    private static func days(_ habit: Object) -> String {
        let s = ((habit["schedules"] as? [Object])?.last?["value"] as? Object) ?? [:]
        let kind = s["kind"] as? String ?? "daily"
        guard kind == "custom", let list = s["days"] as? [Int] else { return kind }
        return list.compactMap { ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].indices.contains($0) ? ["sun", "mon", "tue", "wed", "thu", "fri", "sat"][$0] : nil }.joined(separator: ",")
    }

    // MARK: Reading

    private func goal(_ i: Object) -> Object {
        var out: Object = ["id": i["id"] ?? "", "goal": i["statement"] ?? "", "v": Self.version(i)]
        if let o = i["desiredOutcome"] { out["outcome"] = o }
        if i["archivedAt"] != nil { out["archived"] = true }
        return out
    }

    /// One habit. `today`: the habit rules' own answer for it, when it is not retired.
    private func habit(_ h: Object, today: Object?, doc: Object, date: String?, detail: Bool) -> Object {
        let id = h["id"] as? String ?? ""
        let text = today?["text"] ?? (h["levels"] as? [Object])?.last?["text"] ?? ""
        var out: Object = ["id": id, "goal": h["identityId"] ?? "", "text": text, "v": Self.version(h)]
        if let after = today?["after"] { out["after"] = after }
        if let at = Self.clock(h["timeMin"]) { out["at"] = at }
        if let life = h["lifecycle"] as? String, life != "active" { out["status"] = life }
        if let date {
            out["day"] = Self.map(doc, "checkIns")["\(id)|\(date)"]?["status"] ?? "none"
        } else if let state = today?["today"] {
            out["today"] = state
        }
        if detail {
            out["full"] = h["behavior"] ?? ""
            out["where"] = h["location"] ?? ""
            out["days"] = Self.days(h)
            out["start"] = h["startDate"] ?? ""
            if let t = today {
                out["week"] = t["week"] ?? []
                out["totalDone"] = t["totalReps"] ?? 0
                out["rhythm"] = t["rhythm"] ?? ""
            }
        }
        return out
    }

    private func today(_ store: HabitStore) throws -> (day: String, habits: [String: Object]) {
        guard let body = store.today().body, let day = body["today"] as? String else { throw AgentError("Habits could not be read.") }
        let list = body["habits"] as? [Object] ?? []
        return (day, Dictionary(list.compactMap { h in (h["id"] as? String).map { ($0, h) } }) { a, _ in a })
    }

    /// "today", "yesterday" or YYYY-MM-DD.
    private func day(_ a: AgentArgs, today: String) throws -> String? {
        guard let s = try Self.text(a, "date", 10) else { return nil }
        if s == "today" { return today }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        if s == "yesterday", let d = f.date(from: today) { return f.string(from: d.addingTimeInterval(-86_400)) }
        guard let d = f.date(from: s), f.string(from: d) == s else { throw AgentError("date must be YYYY-MM-DD, today or yesterday.") }
        return s
    }

    func readHabits(_ a: AgentArgs) throws -> Any {
        let store = try store()
        let doc = Self.parse(store.document)
        let now = try today(store)
        let date = try day(a, today: now.day)
        let detail = a["detail"] as? Bool ?? false
        let identities = Self.map(doc, "identities"), habits = Self.map(doc, "habits")
        if let id = try Self.text(a, "id", 80) {
            if let h = habits[id] { return ["today": now.day, "habit": habit(h, today: now.habits[id], doc: doc, date: date, detail: true)] as Object }
            if let i = identities[id] { return ["today": now.day, "goal": goal(i)] as Object }
            throw AgentError("No goal or habit has the id \(id). Read habits without an id to list them.")
        }
        let order: (Object, Object) -> Bool = {
            let (x, y) = (($0["order"] as? NSNumber)?.doubleValue ?? 0, ($1["order"] as? NSNumber)?.doubleValue ?? 0)
            return x != y ? x < y : ($0["createdAt"] as? String ?? "") < ($1["createdAt"] as? String ?? "")
        }
        let goals = identities.values.filter { detail || $0["archivedAt"] == nil }.sorted(by: order).map(goal)
        // In the order of the day, as the Today screen shows them; retired ones only on request.
        let inDay = (store.today().body?["day"] as? [Object] ?? []).compactMap { $0["id"] as? String }
        let place = Dictionary(inDay.enumerated().map { ($1, $0) }) { a, _ in a }
        let list = habits.values.filter { detail || $0["lifecycle"] as? String != "retired" }
            .sorted { (place[$0["id"] as? String ?? ""] ?? .max, $0["createdAt"] as? String ?? "") < (place[$1["id"] as? String ?? ""] ?? .max, $1["createdAt"] as? String ?? "") }
            .map { habit($0, today: now.habits[$0["id"] as? String ?? ""], doc: doc, date: date, detail: detail) }
        return ["today": now.day, "goals": goals, "habits": list] as Object
    }

    // MARK: Changing

    private func why(_ code: String, _ detail: String) -> AgentError {
        let words = switch code {
        case "NOT_FOUND": "No such habit, goal or entry (\(detail)). Read habits again for the ids."
        case "DATE_NOT_LOGGABLE": "That day can no longer be logged: only today and the last few days can."
        case "DRAFT_INCOMPLETE": "A new habit needs goal, text (the two-minute version), after (what it follows) and where."
        case "ANCHOR_CYCLE": "A habit cannot follow itself, even through another one."
        case "ANCHOR_NOT_ELIGIBLE": "A habit can follow another only once that one is steady. Name a routine of the day instead."
        case "ANCHOR_HAS_DEPENDENTS": "Other habits follow this one. Move them first."
        case "INVALID_INPUT": "A value is not accepted: \(detail). Times are HH:MM; days are daily, weekdays, weekends or mon,wed,fri."
        case "SAVE_FAILED": "The change could not be saved on this Mac."
        default: "Habits could not make that change (\(code))."
        }
        return AgentError(words)
    }

    private func offer(_ core: HabitCore, _ doc: String, _ fields: Object) throws -> String {
        let json = String(decoding: Self.canonical(fields), as: UTF8.self)
        switch core.offer(doc, offer: json, lang: "en", now: HabitStore.iso(now())) {
        case .failed(let code, let detail): throw why(code, detail)
        case .ok(let body):
            guard let next = habitDocument(body) else { throw why("INTERNAL", "document") }
            return next
        }
    }
    private func command(_ core: HabitCore, _ doc: String, _ name: String, _ input: Object) throws -> String {
        switch core.run(doc, command: name, input: input, now: HabitStore.iso(now())) {
        case .failed(let code, let detail): throw why(code, detail)
        case .ok(let body):
            guard body["changed"] as? Bool == true else { return doc }
            guard let next = habitDocument(body) else { throw why("INTERNAL", "document") }
            return next
        }
    }
    private func now() -> Date { habits?.now() ?? Date() }

    /// Saves `next` and writes down what changed. false: the document says the same as before.
    @discardableResult
    private func keep(_ next: String, store: HabitStore, client: String, verb: String, subject: String) throws -> Bool {
        let before = Self.parse(store.document), after = Self.parse(next)
        var items: [Object] = []
        for m in Self.maps {
            let old = Self.map(before, m), new = Self.map(after, m)
            for key in Set(old.keys).union(new.keys).sorted() where Self.canonical(old[key]) != Self.canonical(new[key]) {
                items.append(["map": m, "key": key, "before": old[key] ?? NSNull(), "after": new[key] ?? NSNull()])
            }
        }
        guard !items.isEmpty else { return false }
        if case .refused(let code, let detail) = store.commit(next, undoLabel: nil) { throw why(code, detail) }
        log.add(client: client, area: .habits, verb: verb, subject: subject, undo: items)
        onChange(.habits)
        return true
    }

    private func same(_ a: String, _ b: String) -> Bool {
        func f(_ s: String) -> String {
            s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ".…"))
        }
        return f(a) == f(b)
    }
    /// "Tôi là người đọc sách" and "đọc sách" name the same goal, as the habit rules read it.
    private func statement(_ s: String) -> String {
        for prefix in ["tôi là người ", "i am someone who ", "i'm someone who "] where s.lowercased().hasPrefix(prefix) {
            return String(s.dropFirst(prefix.count))
        }
        return s
    }
    private func liveGoal(_ words: String, _ doc: Object) -> Object? {
        Self.map(doc, "identities").values.first { $0["archivedAt"] == nil && ($0["id"] as? String == words || same($0["statement"] as? String ?? "", statement(words))) }
    }
    private func words(_ habit: Object) -> String { (habit["levels"] as? [Object])?.last?["text"] as? String ?? "" }

    func changeHabits(_ a: AgentArgs, client: String) throws -> Any {
        let store = try store()
        let core = store.core
        let doc = Self.parse(store.document)
        let day = try today(store).day
        let op = try Self.text(a, "op", 10) ?? ""
        let id = try Self.text(a, "id", 80)
        let habits = Self.map(doc, "habits"), identities = Self.map(doc, "identities")
        let goalWords = try Self.text(a, "goal", 120), outcome = try Self.text(a, "outcome", 200)
        let text = try Self.text(a, "text", 120), full = try Self.text(a, "full", 120)
        let after = try Self.text(a, "after", 80), place = try Self.text(a, "where", 80)
        let at = try Self.text(a, "at", 5), days = try Self.text(a, "days", 40)

        /// What the answer says about one item as it is now.
        func now(_ key: String) throws -> Object {
            let d = Self.parse(store.document)
            if let h = Self.map(d, "habits")[key] { return ["habit": habit(h, today: try today(store).habits[key], doc: d, date: nil, detail: false)] }
            if let i = Self.map(d, "identities")[key] { return ["goal": goal(i)] }
            return [:]
        }

        if op == "add" {
            if let text {
                guard let goalWords else { throw AgentError("Adding a habit needs goal: the id of a goal, or who the user wants to be.") }
                let existing = liveGoal(goalWords, doc)
                if let existing, let twin = habits.values.first(where: {
                    $0["lifecycle"] as? String != "retired" && $0["identityId"] as? String == existing["id"] as? String && same(words($0), text)
                }) {
                    var out = try now(twin["id"] as? String ?? "")
                    out["already"] = true
                    return out
                }
                var fields: Object = ["do": "new", "identity": existing?["id"] ?? statement(goalWords), "text": text]
                for (k, v) in [("after", after), ("where", place), ("behavior", full), ("days", days), ("at", at)] { if let v { fields[k] = v } }
                guard after != nil, place != nil else { throw why("DRAFT_INCOMPLETE", "") }
                var next = try offer(core, store.document, fields)
                let added = Set(Self.map(Self.parse(next), "habits").keys).subtracting(habits.keys)
                guard let new = added.first, let h = Self.map(Self.parse(next), "habits")[new] else { throw why("INTERNAL", "habit") }
                if let outcome, let goal = h["identityId"] as? String, let i = Self.map(Self.parse(next), "identities")[goal], i["desiredOutcome"] == nil {
                    next = try command(core, next, "upsertIdentity", ["id": goal, "statement": i["statement"] ?? "", "desiredOutcome": outcome])
                }
                try keep(next, store: store, client: client, verb: "add", subject: text)
                return try now(new)
            }
            guard let goalWords else { throw AgentError("Adding needs goal (who the user wants to be), or text, goal, after and where for a habit.") }
            if let existing = liveGoal(goalWords, doc) {
                return ["already": true, "goal": goal(existing)] as Object
            }
            var input: Object = ["statement": statement(goalWords)]
            if let outcome { input["desiredOutcome"] = outcome }
            let next = try command(core, store.document, "upsertIdentity", input)
            try keep(next, store: store, client: client, verb: "add", subject: statement(goalWords))
            let new = Set(Self.map(Self.parse(store.document), "identities").keys).subtracting(identities.keys)
            return try now(new.first ?? "")
        }

        guard let id else { throw AgentError("\(op.isEmpty ? "op" : op) needs op (add, edit, mark, pause, archive, restore) and the id from a habits read.") }
        let h = habits[id], i = identities[id]
        guard h != nil || i != nil else { throw why("NOT_FOUND", id) }
        if let v = try Self.text(a, "v", 16), v != Self.version(h ?? i!) {
            throw AgentError("It changed since you read it. Nothing was changed; here it is now.", current: try now(id))
        }
        let subject = h.map(words) ?? i?["statement"] as? String ?? ""
        let retired = h?["lifecycle"] as? String == "retired"

        switch op {
        case "edit":
            var next = store.document
            if h != nil {
                guard !retired else { throw AgentError("This habit is retired and can't be edited.") }
                if let text { next = try offer(core, next, ["do": "edit", "habit": id, "text": text]) }
                var patch: Object = [:]
                if let full { patch["behavior"] = full }
                if let place { patch["location"] = place }
                if let goalWords {
                    guard let g = liveGoal(goalWords, doc) else { throw AgentError("No goal matches \(goalWords). Add the goal first.") }
                    patch["identityId"] = g["id"]
                }
                if !patch.isEmpty { next = try command(core, next, "updateHabit", ["id": id, "patch": patch]) }
                if let at { next = try offer(core, next, ["do": "time", "habit": id, "at": at]) }
                if let days { next = try offer(core, next, ["do": "schedule", "habit": id, "days": days]) }
                if let after { next = try offer(core, next, ["do": "move", "habit": id, "after": after]) }
                guard [text, full, place, goalWords, at, days, after].contains(where: { $0 != nil }) else {
                    throw AgentError("edit needs at least one of text, full, where, goal, at, days, after.")
                }
            } else {
                guard goalWords != nil || a["outcome"] != nil else { throw AgentError("Editing a goal needs goal (the new words) or outcome.") }
                var input: Object = ["id": id, "statement": goalWords.map(statement) ?? i!["statement"] ?? ""]
                if let o = a["outcome"] as? String { input["desiredOutcome"] = outcome ?? o }
                next = try command(core, next, "upsertIdentity", input)
            }
            try keep(next, store: store, client: client, verb: "edit", subject: subject)
        case "mark":
            guard h != nil, !retired else { throw AgentError("Only a habit that is not retired can be marked.") }
            let date = try self.day(a, today: day) ?? day
            let state: String
            switch a["done"] {
            case let b as Bool: state = b ? "done" : "none"
            case let s as String where s == "skip": state = "skipped"
            default: throw AgentError("mark needs done: true, false, or \"skip\".")
            }
            let current = Self.map(doc, "checkIns")["\(id)|\(date)"]?["status"] as? String ?? "none"
            if current != state {
                let next = state == "none" ? try command(core, store.document, "clearDay", ["habitId": id, "date": date])
                    : try command(core, store.document, "logDay", ["habitId": id, "date": date, "status": state])
                try keep(next, store: store, client: client, verb: state == "done" ? "done" : state == "skipped" ? "skip" : "not_done",
                         subject: date == day ? subject : "\(subject) (\(date))")
            }
            return ["id": id, "date": date, "day": state] as Object
        case "pause":
            guard h != nil, !retired else { throw AgentError("Only an active habit can be paused.") }
            try keep(try offer(core, store.document, ["do": "pause", "habit": id]), store: store, client: client, verb: "pause", subject: subject)
        case "archive":
            if h != nil {
                if !retired {
                    try keep(try offer(core, store.document, ["do": "retire", "habit": id]), store: store, client: client, verb: "archive", subject: subject)
                }
            } else {
                if Self.map(doc, "habits").values.contains(where: { $0["identityId"] as? String == id && $0["lifecycle"] as? String != "retired" }) {
                    throw AgentError("This goal still has habits. Archive them or move them to another goal first.")
                }
                try keep(try command(core, store.document, "archiveIdentity", ["id": id]), store: store, client: client, verb: "archive", subject: subject)
            }
        case "restore":
            if h != nil {
                guard !retired else {
                    throw AgentError("No command brings a retired habit back. If an agent retired it, the user can undo that in Dev Buddy under Habits; otherwise add it again.")
                }
                try keep(try offer(core, store.document, ["do": "resume", "habit": id]), store: store, client: client, verb: "restore", subject: subject)
            } else {
                try keep(try command(core, store.document, "restoreIdentity", ["id": id]), store: store, client: client, verb: "restore", subject: subject)
            }
        default:
            throw AgentError("op must be add, edit, mark, pause, archive or restore.")
        }
        return try now(id)
    }

    // MARK: Undo

    /// Puts back only what the agent's change touched, and only while each of those still says what the change left.
    func undoHabits(_ json: String) -> String? {
        guard let habits, habits.state == .ready,
              let items = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [Object] else {
            return L("The habits file can't be read, so nothing was changed.", "Không đọc được file thói quen nên chưa đổi gì.")
        }
        var doc = Self.parse(habits.document)
        var gone: [String: Set<String>] = [:]
        for item in items {
            guard let m = item["map"] as? String, let key = item["key"] as? String, Self.maps.contains(m) else { return Self.changedSince }
            let current = Self.map(doc, m)[key]
            let expected = item["after"] as? Object
            guard Self.canonical(current) == Self.canonical(expected) else { return Self.changedSince }
            if item["before"] is NSNull { gone[m, default: []].insert(key) }
        }
        // Something added is taken away only while nothing made later hangs on it.
        let goneHabits = gone["habits"] ?? [], goneGoals = gone["identities"] ?? [], goneEntries = gone["entries"] ?? []
        for (key, c) in Self.map(doc, "checkIns") where goneHabits.contains(c["habitId"] as? String ?? "") && !(gone["checkIns"] ?? []).contains(key) {
            return Self.changedSince
        }
        for (key, h) in Self.map(doc, "habits") where !goneHabits.contains(key) {
            let anchor = (h["anchor"] as? Object)?["id"] as? String ?? ""
            let prep = ((h["laws"] as? Object)?["easy"] as? Object)?["attachToEntryId"] as? String ?? ""
            if goneGoals.contains(h["identityId"] as? String ?? "") || goneHabits.contains(anchor) || goneEntries.contains(anchor) || goneEntries.contains(prep) {
                return Self.changedSince
            }
        }
        for item in items {
            let m = item["map"] as! String, key = item["key"] as! String
            var map = Self.map(doc, m)
            map[key] = item["before"] as? Object
            doc[m] = map
        }
        // One rev higher, so an open tab sees this as the newer document.
        doc["rev"] = ((doc["rev"] as? NSNumber)?.int64Value ?? 0) + 1
        doc["updatedAt"] = HabitStore.iso(now())
        let next = String(decoding: Self.canonical(doc), as: UTF8.self)
        guard case .ok = habits.core.load(next) else { return Self.changedSince }
        if case .refused = habits.commit(next, undoLabel: nil) { return L("The change could not be saved.", "Không lưu được thay đổi.") }
        return nil
    }
}
