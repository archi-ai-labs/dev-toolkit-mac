import Foundation
import JavaScriptCore

// The habit rules, run as they are written in nep/src/domain: habit-core.js (built by `npm run build:core` in nep/)
// in a JavaScriptCore context of its own. No rule is written again in Swift. Strings go in and come out; the script
// keeps nothing between calls and reaches no file and no network. One HabitCore is used from one thread at a time.
// As nothing is kept, the context can go after a while without a call, with its 4 MB, and the next call makes it again (15 ms).

/// What one call into the rules answered.
enum HabitAnswer {
    /// `body`: the answer's JSON object, `ok` included.
    case ok(body: [String: Any])
    /// `code`: a habit rules error (NOT_FOUND, INVALID_INPUT, ANCHOR_CYCLE…), UNKNOWN_COMMAND, or INTERNAL.
    case failed(code: String, detail: String)

    var body: [String: Any]? { if case .ok(let b) = self { b } else { nil } }
}

final class HabitCore {
    private let script: String, uuid: () -> String
    private var context: JSContext?, core: JSValue?
    /// Seconds without a call after which the context goes. nil: it stays. Then the calls come on the main thread.
    private let rest: TimeInterval?
    private var usedAt = 0.0, resting: Timer?
    private(set) var lastException: String?
    var isLoaded: Bool { core != nil }

    /// nil when the script does not run or does not set HabitCore.
    init?(script: String, rest: TimeInterval? = nil, uuid: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        (self.script, self.rest, self.uuid) = (script, rest, uuid)
        guard ready() != nil else { return nil }
    }
    deinit { resting?.invalidate() }

    /// The rules, loaded again when they were let go.
    private func ready() -> JSValue? {
        if rest != nil { usedAt = ProcessInfo.processInfo.systemUptime; restLater() }
        if let core { return core }
        guard let context = JSContext() else { return nil }
        context.name = "Habits"
        var thrown: String?
        context.exceptionHandler = { _, value in thrown = value?.toString() ?? "exception" }
        let host = JSValue(newObjectIn: context)
        let makeId: @convention(block) () -> String = { [uuid] in uuid() }
        host?.setObject(makeId, forKeyedSubscript: "uuid" as NSString)
        context.setObject(host, forKeyedSubscript: "NepHost" as NSString)
        context.evaluateScript(script, withSourceURL: URL(string: "habit-core.js"))
        // "NepCore": the global the bundle sets (nep/vite.core.config.ts).
        guard thrown == nil, let core = context.objectForKeyedSubscript("NepCore"), core.isObject,
              core.objectForKeyedSubscript("run")?.isObject == true else { return nil }
        (self.context, self.core) = (context, core)
        context.exceptionHandler = { [weak self] _, value in self?.lastException = value?.toString() ?? "exception" }
        return core
    }

    private func restLater() {
        guard let rest, resting == nil else { return }
        let left = max(rest - (ProcessInfo.processInfo.systemUptime - usedAt), 0.01)
        let t = Timer(timeInterval: left, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.resting = nil
            // A call never spans two turns of the run loop, so none is under way here.
            if ProcessInfo.processInfo.systemUptime - self.usedAt >= rest - 0.005 { (self.context, self.core) = (nil, nil) } else { self.restLater() }
        }
        t.tolerance = rest / 10
        RunLoop.main.add(t, forMode: .common)
        resting = t
    }

    /// The copy inside the app.
    static func bundled() -> HabitCore? {
        guard let url = Bundle.main.url(forResource: "habit-core", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return HabitCore(script: script, rest: 300)
    }

    // MARK: Calls

    var commandNames: [String] {
        guard let s = ready()?.invokeMethod("commandNames", withArguments: [])?.toString(),
              let names = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String] else { return [] }
        return names
    }

    func empty(now: String? = nil) -> HabitAnswer { call("empty", now.map { [$0] } ?? []) }
    func demo(now: String? = nil) -> HabitAnswer { call("demo", now.map { [$0] } ?? []) }
    func load(_ doc: String) -> HabitAnswer { call("load", [doc]) }
    func today(_ doc: String, now: String? = nil) -> HabitAnswer { call("today", [doc] + (now.map { [$0] } ?? [])) }
    func identities(_ doc: String, now: String? = nil) -> HabitAnswer { call("identities", [doc] + (now.map { [$0] } ?? [])) }

    /// The habits in words, for the chat's system prompt.
    func chatContext(_ doc: String, now: String? = nil) -> HabitAnswer { call("chatContext", [doc] + (now.map { [$0] } ?? [])) }

    /// An offer the chat wrote (nep/src/core/chat.ts), worked out on `doc`: `title` for its button, `changed`, and `data`.
    func offer(_ doc: String, offer: String, lang: String, now: String? = nil) -> HabitAnswer {
        call("offer", [doc, offer, lang] + (now.map { [$0] } ?? []))
    }

    /// Runs one command on `doc`. `input` must be a JSON object or array.
    func run(_ doc: String, command: String, input: Any, now: String? = nil) -> HabitAnswer {
        guard JSONSerialization.isValidJSONObject(input), let data = try? JSONSerialization.data(withJSONObject: input),
              let json = String(data: data, encoding: .utf8) else { return .failed(code: "INVALID_INPUT", detail: "input") }
        return call("run", [doc, command, json] + (now.map { [$0] } ?? []))
    }

    private func call(_ name: String, _ args: [String]) -> HabitAnswer {
        let core = ready()
        lastException = nil
        guard let s = core?.invokeMethod(name, withArguments: args)?.toString(), lastException == nil else {
            return .failed(code: "INTERNAL", detail: lastException ?? name)
        }
        return Self.read(s)
    }

    static func read(_ s: String) -> HabitAnswer {
        guard let body = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else {
            return .failed(code: "INTERNAL", detail: "answer")
        }
        if body["ok"] as? Bool == true { return .ok(body: body) }
        let detail = body["detail"].flatMap { d -> String? in
            if let t = d as? String { return t }
            guard JSONSerialization.isValidJSONObject(d), let data = try? JSONSerialization.data(withJSONObject: d) else { return nil }
            return String(data: data, encoding: .utf8)
        } ?? ""
        return .failed(code: body["code"] as? String ?? "INTERNAL", detail: detail)
    }
}

/// The document inside an answer, as JSON text, for the next call or the file.
func habitDocument(_ body: [String: Any]) -> String? {
    guard let d = body["data"], JSONSerialization.isValidJSONObject(d),
          let data = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]) else { return nil }
    return String(data: data, encoding: .utf8)
}
