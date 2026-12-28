import CryptoKit
import Foundation

// What an agent may ask the running app to do. A fixed list of actions and nothing else: no Vault, keys, passwords,
// clipboard, chats, Terminal, settings or deletion. Every change goes through the app's own stores on the main thread,
// works on the data as it is now, and is written down in AgentLog so the person can take it back.

/// Why an action was not done, in words that say what to correct. `current`: the item as it is now.
struct AgentError: Error {
    var message: String
    var current: Any? = nil
    init(_ message: String, current: Any? = nil) { self.message = message; self.current = current }
}

typealias AgentArgs = [String: Any]

@MainActor
final class AgentCore {
    let log: AgentLog
    let habits: HabitStore?
    /// Set by the running app (AgentHost/); nil where there is none.
    var mac: AgentMacSource?
    var news: AgentNewsSource?
    var library: AgentLibrary?
    /// Told when something an agent (or an undo) changed, with the area, so what is open shows it.
    var onChange: (AgentLog.Area) -> Void = { _ in }

    init(directory: URL, habits: HabitStore?, clock: @escaping () -> Date = Date.init) {
        self.log = AgentLog(directory: directory, clock: clock)
        self.habits = habits
    }

    /// The whole list. A name that is not here does not exist.
    private var actions: [String: (AgentArgs, String) async throws -> Any] {
        [
            "habits.read": { [unowned self] a, _ in try readHabits(a) },
            "habits.change": { [unowned self] a, who in try changeHabits(a, client: who) },
            "mac.health": { [unowned self] a, _ in
                guard let read = await mac?.health() else { throw AgentError("Health readings are not available.") }
                return Self.health(read.sample, cpuPercent: read.cpuPercent, alerts: read.alerts, detail: a["detail"] as? Bool ?? false)
            },
            "mac.ports": { [unowned self] a, _ in
                guard let mac else { throw AgentError("The port list is not available.") }
                return Self.ports(await mac.ports(), detail: a["detail"] as? Bool ?? false)
            },
            "news.read": { [unowned self] a, _ in try await readNews(a) },
            "news.follow": { [unowned self] a, who in try await changeFollows(a, client: who) },
            "characters.read": { [unowned self] a, _ in try readCharacters(a) },
            "characters.save": { [unowned self] a, who in try saveCharacter(a, client: who) },
        ]
    }

    var actionNames: [String] { actions.keys.sorted() }

    /// One request: {"action", "args", "client"} → {"ok": true, "result"} or {"ok": false, "error", "current"?}.
    func handle(_ request: Data) async -> Data {
        var reply: [String: Any]
        if let body = (try? JSONSerialization.jsonObject(with: request)) as? [String: Any], let name = body["action"] as? String {
            if let action = actions[name] {
                do {
                    reply = ["ok": true, "result": try await action(body["args"] as? AgentArgs ?? [:], Self.client(body["client"]))]
                } catch let e as AgentError {
                    reply = ["ok": false, "error": e.message]
                    if let c = e.current { reply["current"] = c }
                } catch {
                    reply = ["ok": false, "error": "Dev Buddy could not do that."]
                }
            } else {
                reply = ["ok": false, "error": "Not allowed: \(String(name.prefix(40))) is not on Dev Buddy's list of agent actions."]
            }
        } else {
            reply = ["ok": false, "error": "The request is not a JSON object with an action."]
        }
        return (try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys, .withoutEscapingSlashes]))
            ?? Data(#"{"ok":false,"error":"The answer could not be written."}"#.utf8)
    }

    /// The name a client gave itself: one short line, only ever shown as such.
    static func client(_ value: Any?) -> String {
        let s = (value as? String ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.union(.illegalCharacters).contains($0) }
        let name = String(String.UnicodeScalarView(s)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "unnamed agent" : String(name.prefix(40))
    }

    // MARK: Reading the arguments

    /// A trimmed one-line string, nil when absent or empty. Too long is refused, never cut.
    static func text(_ a: AgentArgs, _ key: String, _ most: Int, lines: Bool = false) throws -> String? {
        guard let v = a[key], !(v is NSNull) else { return nil }
        guard var s = v as? String else { throw AgentError("\(key) must be text.") }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lines { s = s.split(whereSeparator: \.isNewline).joined(separator: " ") }
        guard s.utf16.count <= most else { throw AgentError("\(key) is too long: \(s.utf16.count) characters, at most \(most).") }
        return s.isEmpty ? nil : s
    }

    // MARK: Versions

    /// The same value for the same content, however the JSON was written.
    static func canonical(_ value: Any?) -> Data {
        guard let value else { return Data() }
        return (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
    }

    /// A short mark of an item's content: an edit that carries it is refused when the item changed since.
    static func version(_ value: Any) -> String {
        SHA256.hash(data: canonical(value)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Undo

    /// The person takes back one agent change. nil: done; otherwise why it cannot be, in their language.
    @discardableResult
    func undo(_ id: String) -> String? {
        guard let entry = log.entry(id), entry.undone == nil else { return L("That change was already taken back.", "Thay đổi này đã được hoàn tác.") }
        let problem: String? = switch entry.area {
        case .habits: undoHabits(entry.undo)
        case .follows: undoFollows(entry.undo)
        case .characters: undoCharacters(entry.undo)
        }
        if problem == nil {
            log.markUndone(id)
            onChange(entry.area)
        }
        return problem
    }

    static var changedSince: String {
        L("It was changed after the agent did this, so undoing would lose your change. Nothing was touched.",
          "Mục này đã được sửa sau khi agent làm, hoàn tác sẽ mất thay đổi của bạn. Chưa đổi gì cả.")
    }
}
