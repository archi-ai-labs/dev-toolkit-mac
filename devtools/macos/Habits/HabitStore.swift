import Foundation

// The habits' one document on this Mac: ~/Library/Application Support/Dev Tools/nep.json. Every change goes through a
// command of HabitCore, as in the web app's store; nothing here edits the JSON by hand except the rev and time an
// undo is stamped with. A file it cannot read is never overwritten: the store opens read-only and says why.

/// Why the habit rules did not do something: a habit rules error code (NOT_FOUND, INVALID_INPUT…) and what it was about.
struct HabitRefusal: Error, Equatable { var code: String; var detail: String }

final class HabitStore {
    enum State: Equatable {
        case ready
        /// The file is there but not usable (damaged, or from a newer version of the habit rules). Nothing is written until it is fixed.
        case readOnly(code: String, detail: String)
    }

    enum Outcome: Equatable {
        case changed
        /// The command left the document as it was: nothing saved.
        case same
        case refused(code: String, detail: String)
    }

    static var defaultDirectory: URL { SupportFolder.url }

    let core: HabitCore
    let url: URL
    private(set) var state: State
    private(set) var document: String
    /// One level, like the web app's "Hoàn tác": the document before the labelled change.
    private(set) var undo: (label: String, document: String)?
    private let clock: () -> Date
    /// The time the store works with (pinned in tests).
    func now() -> Date { clock() }
    /// Told after a change made here (the chat, an undo), with the new rev, so an open Habits tab reads the file again.
    /// Not told for a write that came from the tab itself.
    var onChange: ((Int64) -> Void)?
    /// The Habits tab's other keys (drafts, the sample data, snapshots), in nep-ui.json beside the document.
    private var side: [String: String]
    private let sideURL: URL
    /// The document has been written to the file at least once: until then the tab sees a first run.
    private var saved: Bool

    init(core: HabitCore, directory: URL = HabitStore.defaultDirectory, clock: @escaping () -> Date = Date.init) {
        self.core = core
        self.url = directory.appendingPathComponent("nep.json")
        self.clock = clock
        self.sideURL = directory.appendingPathComponent("nep-ui.json")
        self.side = (try? Data(contentsOf: sideURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] } ?? [:]
        let fm = FileManager.default
        saved = fm.fileExists(atPath: url.path)
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            state = fm.fileExists(atPath: url.path) ? .readOnly(code: "UNREADABLE", detail: url.lastPathComponent) : .ready
            document = core.empty(now: Self.iso(clock())).body.flatMap(habitDocument) ?? "{}"
            return
        }
        switch core.load(raw) {
        case .ok(let body):
            state = .ready
            document = habitDocument(body) ?? raw
            if body["migrated"] as? Bool == true {
                // The old file stays beside the new one, as the web app keeps a copy before a migration.
                try? raw.write(to: directory.appendingPathComponent("nep.premigrate.json"), atomically: true, encoding: .utf8)
                try? save()
            }
        case .failed(let code, let detail):
            state = .readOnly(code: code, detail: detail)
            document = raw
        }
    }

    /// Runs one command and saves the result. `undoLabel`: this change can be undone once, under that name.
    @discardableResult
    func apply(_ command: String, input: Any, undoLabel: String? = nil) -> Outcome {
        if case .readOnly(let code, let detail) = state { return .refused(code: code, detail: detail) }
        switch core.run(document, command: command, input: input, now: Self.iso(clock())) {
        case .failed(let code, let detail):
            return .refused(code: code, detail: detail)
        case .ok(let body):
            guard body["changed"] as? Bool == true else { return .same }
            guard let next = habitDocument(body) else { return .refused(code: "INTERNAL", detail: "document") }
            return commit(next, undoLabel: undoLabel)
        }
    }

    /// The one way a new document is put in place by anything but the tab: the chat, a tick, an agent (Agent/AgentHabits.swift).
    /// With the tab's own `setValue`, every write ends in `save()`, which is where syncing between Macs would listen.
    @discardableResult
    func commit(_ next: String, undoLabel: String?) -> Outcome {
        let before = document
        document = next
        do { try save() } catch {
            document = before
            return .refused(code: "SAVE_FAILED", detail: error.localizedDescription)
        }
        undo = undoLabel.map { ($0, before) }
        onChange?(Self.rev(of: document) ?? 0)
        return .changed
    }

    /// Puts back the document from before the last labelled change. false: there is none.
    @discardableResult
    func revertUndo() -> Bool {
        guard state == .ready, let u = undo,
              var old = try? JSONSerialization.jsonObject(with: Data(u.document.utf8)) as? [String: Any],
              let cur = try? JSONSerialization.jsonObject(with: Data(document.utf8)) as? [String: Any],
              let rev = (cur["rev"] as? NSNumber)?.int64Value else { return false }
        // One rev higher than now, so a copy opened elsewhere sees the undo as the newer document.
        old["rev"] = rev + 1
        old["updatedAt"] = Self.iso(clock())
        guard let data = try? JSONSerialization.data(withJSONObject: old, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return false }
        let before = document
        document = text
        do { try save() } catch { document = before; return false }
        undo = nil
        onChange?(rev + 1)
        return true
    }

    // MARK: The chat

    /// The habits in words for the chat. nil while the file cannot be read: the chat then knows nothing rather than a blank.
    func chatContext() -> String? {
        guard state == .ready else { return nil }
        return core.chatContext(document, now: Self.iso(clock())).body?["text"] as? String
    }

    /// The words for an offer's button, worked out on the document as it is now; or why it cannot be.
    func preview(offer: String, lang: String) -> Result<String, HabitRefusal> {
        if case .readOnly(let code, let detail) = state { return .failure(HabitRefusal(code: code, detail: detail)) }
        switch core.offer(document, offer: offer, lang: lang, now: Self.iso(clock())) {
        case .failed(let code, let detail): return .failure(HabitRefusal(code: code, detail: detail))
        case .ok(let body):
            guard let title = body["title"] as? String else { return .failure(HabitRefusal(code: "INTERNAL", detail: "title")) }
            return .success(title)
        }
    }

    /// Carries out an offer the person pressed, worked out again on the document as it is now, and saves it.
    /// It can be undone once, under its button's words.
    func accept(offer: String, lang: String) -> Outcome {
        if case .readOnly(let code, let detail) = state { return .refused(code: code, detail: detail) }
        switch core.offer(document, offer: offer, lang: lang, now: Self.iso(clock())) {
        case .failed(let code, let detail): return .refused(code: code, detail: detail)
        case .ok(let body):
            guard body["changed"] as? Bool == true else { return .same }
            guard let next = habitDocument(body) else { return .refused(code: "INTERNAL", detail: "document") }
            return commit(next, undoLabel: body["title"] as? String ?? offer)
        }
    }

    func today() -> HabitAnswer { core.today(document, now: Self.iso(clock())) }

    /// Done today, or not after all (the check-in goes): the Today screen's tick. Undone once, like a chat offer.
    @discardableResult
    func mark(habit id: String, done: Bool) -> Outcome {
        guard let body = today().body, let day = body["today"] as? String else { return .refused(code: "INTERNAL", detail: "today") }
        // Done over done would only move the time it was logged: a second tick leaves it as it was.
        let now = (body["habits"] as? [[String: Any]])?.first { $0["id"] as? String == id }?["today"] as? String
        if done, now == "done" { return .same }
        return done ? apply("logDay", input: ["habitId": id, "date": day, "status": "done"], undoLabel: "logDay")
                    : apply("clearDay", input: ["habitId": id, "date": day], undoLabel: "clearDay")
    }
    func identities() -> HabitAnswer { core.identities(document, now: Self.iso(clock())) }

    // MARK: The Habits tab

    /// The key under which the web app keeps the person's own document (nep/src/store/persistence.ts KEYS.data('real')).
    static let documentKey = "nep:data:real"

    /// What the tab reads for a key. The document is this store's: one copy of the truth for the tab and the chat.
    func value(_ key: String) -> String? {
        key == Self.documentKey ? (saved ? document : nil) : side[key]
    }

    func keys(prefix: String) -> [String] {
        var all = side.keys.filter { $0.hasPrefix(prefix) }
        if saved, Self.documentKey.hasPrefix(prefix) { all.append(Self.documentKey) }
        return all.sorted()
    }

    /// A write from the tab. The document is checked by the habit rules' own loader and must be newer than the one here, so the
    /// tab never writes over a change the chat made meanwhile: it is refused and told to read the file again.
    func setValue(_ key: String, _ value: String) throws {
        guard key == Self.documentKey else {
            side[key] = value
            try saveSide()
            return
        }
        guard case .ok(let body) = core.load(value), let next = habitDocument(body) else {
            throw HabitRefusal(code: "INVALID_INPUT", detail: "document")
        }
        if saved, state == .ready, let mine = Self.rev(of: document), let theirs = Self.rev(of: next), theirs <= mine, next != document {
            onChange?(mine)
            throw HabitRefusal(code: "STALE", detail: "rev \(theirs) ≤ \(mine)")
        }
        let before = (document, state, saved)
        document = next
        state = .ready
        do { try save() } catch {
            (document, state, saved) = before
            throw HabitRefusal(code: "SAVE_FAILED", detail: error.localizedDescription)
        }
        undo = nil
    }

    func removeValue(_ key: String) throws {
        // The tab never deletes the person's document: "start again" writes a new one over it.
        guard key != Self.documentKey else { return }
        side.removeValue(forKey: key)
        try saveSide()
    }

    private func saveSide() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: sideURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: side, options: [.sortedKeys]).write(to: sideURL, options: [.atomic])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sideURL.path)
    }

    static func rev(of doc: String) -> Int64? {
        ((try? JSONSerialization.jsonObject(with: Data(doc.utf8))) as? [String: Any])?["rev"].flatMap { ($0 as? NSNumber)?.int64Value }
    }

    private func save() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(document.utf8).write(to: url, options: [.atomic])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        saved = true
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
    /// The habits were saved, by the tab, the chat or a tick: whatever shows them reads them again.
    static let changed = Notification.Name("HabitStore.changed")

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}
