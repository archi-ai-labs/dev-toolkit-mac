import Foundation

// Nếp's one document on this Mac: ~/Library/Application Support/Dev Tools/nep.json. Every change goes through a
// command of NepCore, as in the web app's store; nothing here edits the JSON by hand except the rev and time an
// undo is stamped with. A file it cannot read is never overwritten: the store opens read-only and says why.

/// Why Nếp did not do something: a Nếp error code (NOT_FOUND, INVALID_INPUT…) and what it was about.
struct NepRefusal: Error, Equatable { var code: String; var detail: String }

final class NepStore {
    enum State: Equatable {
        case ready
        /// The file is there but not usable (damaged, or from a newer Nếp). Nothing is written until it is fixed.
        case readOnly(code: String, detail: String)
    }

    enum Outcome: Equatable {
        case changed
        /// The command left the document as it was: nothing saved.
        case same
        case refused(code: String, detail: String)
    }

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dev Tools", isDirectory: true)
    }

    let core: NepCore
    let url: URL
    private(set) var state: State
    private(set) var document: String
    /// One level, like the web app's "Hoàn tác": the document before the labelled change.
    private(set) var undo: (label: String, document: String)?
    private let clock: () -> Date

    init(core: NepCore, directory: URL = NepStore.defaultDirectory, clock: @escaping () -> Date = Date.init) {
        self.core = core
        self.url = directory.appendingPathComponent("nep.json")
        self.clock = clock
        let fm = FileManager.default
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            state = fm.fileExists(atPath: url.path) ? .readOnly(code: "UNREADABLE", detail: url.lastPathComponent) : .ready
            document = core.empty(now: Self.iso(clock())).body.flatMap(nepDocument) ?? "{}"
            return
        }
        switch core.load(raw) {
        case .ok(let body):
            state = .ready
            document = nepDocument(body) ?? raw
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
            guard let next = nepDocument(body) else { return .refused(code: "INTERNAL", detail: "document") }
            return commit(next, undoLabel: undoLabel)
        }
    }

    private func commit(_ next: String, undoLabel: String?) -> Outcome {
        let before = document
        document = next
        do { try save() } catch {
            document = before
            return .refused(code: "SAVE_FAILED", detail: error.localizedDescription)
        }
        undo = undoLabel.map { ($0, before) }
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
        return true
    }

    // MARK: The chat

    /// Nếp in words for the chat. nil while the file cannot be read: the chat then knows nothing rather than a blank.
    func chatContext() -> String? {
        guard state == .ready else { return nil }
        return core.chatContext(document, now: Self.iso(clock())).body?["text"] as? String
    }

    /// The words for an offer's button, worked out on the document as it is now; or why it cannot be.
    func preview(offer: String, lang: String) -> Result<String, NepRefusal> {
        if case .readOnly(let code, let detail) = state { return .failure(NepRefusal(code: code, detail: detail)) }
        switch core.offer(document, offer: offer, lang: lang, now: Self.iso(clock())) {
        case .failed(let code, let detail): return .failure(NepRefusal(code: code, detail: detail))
        case .ok(let body):
            guard let title = body["title"] as? String else { return .failure(NepRefusal(code: "INTERNAL", detail: "title")) }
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
            guard let next = nepDocument(body) else { return .refused(code: "INTERNAL", detail: "document") }
            return commit(next, undoLabel: body["title"] as? String ?? offer)
        }
    }

    func today() -> NepAnswer { core.today(document, now: Self.iso(clock())) }
    func identities() -> NepAnswer { core.identities(document, now: Self.iso(clock())) }

    private func save() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(document.utf8).write(to: url, options: [.atomic])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}
