import Foundation
import JavaScriptCore

// Nếp's habit rules, run as they are written in nep/src/domain: nep-core.js (built by `npm run build:core` in nep/)
// in a JavaScriptCore context of its own. No rule is written again in Swift. Strings go in and come out; the script
// keeps nothing between calls and reaches no file and no network. One NepCore is used from one thread at a time.

/// What one call into the rules answered.
enum NepAnswer {
    /// `body`: the answer's JSON object, `ok` included.
    case ok(body: [String: Any])
    /// `code`: a Nếp error (NOT_FOUND, INVALID_INPUT, ANCHOR_CYCLE…), UNKNOWN_COMMAND, or INTERNAL.
    case failed(code: String, detail: String)

    var body: [String: Any]? { if case .ok(let b) = self { b } else { nil } }
}

final class NepCore {
    private let context: JSContext
    private let core: JSValue
    private(set) var lastException: String?

    /// nil when the script does not run or does not set NepCore.
    init?(script: String, uuid: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        guard let context = JSContext() else { return nil }
        self.context = context
        context.name = "Nếp"
        var thrown: String?
        context.exceptionHandler = { _, value in thrown = value?.toString() ?? "exception" }
        let host = JSValue(newObjectIn: context)
        let makeId: @convention(block) () -> String = { uuid() }
        host?.setObject(makeId, forKeyedSubscript: "uuid" as NSString)
        context.setObject(host, forKeyedSubscript: "NepHost" as NSString)
        context.evaluateScript(script, withSourceURL: URL(string: "nep-core.js"))
        guard thrown == nil, let core = context.objectForKeyedSubscript("NepCore"), core.isObject,
              core.objectForKeyedSubscript("run")?.isObject == true else { return nil }
        self.core = core
        context.exceptionHandler = { [weak self] _, value in self?.lastException = value?.toString() ?? "exception" }
    }

    /// The copy inside the app.
    static func bundled() -> NepCore? {
        guard let url = Bundle.main.url(forResource: "nep-core", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return NepCore(script: script)
    }

    // MARK: Calls

    var commandNames: [String] {
        guard let s = core.invokeMethod("commandNames", withArguments: [])?.toString(),
              let names = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String] else { return [] }
        return names
    }

    func empty(now: String? = nil) -> NepAnswer { call("empty", now.map { [$0] } ?? []) }
    func demo(now: String? = nil) -> NepAnswer { call("demo", now.map { [$0] } ?? []) }
    func load(_ doc: String) -> NepAnswer { call("load", [doc]) }
    func today(_ doc: String, now: String? = nil) -> NepAnswer { call("today", [doc] + (now.map { [$0] } ?? [])) }
    func identities(_ doc: String, now: String? = nil) -> NepAnswer { call("identities", [doc] + (now.map { [$0] } ?? [])) }

    /// Nếp in words, for the chat's system prompt.
    func chatContext(_ doc: String, now: String? = nil) -> NepAnswer { call("chatContext", [doc] + (now.map { [$0] } ?? [])) }

    /// An offer the chat wrote (nep/src/core/chat.ts), worked out on `doc`: `title` for its button, `changed`, and `data`.
    func offer(_ doc: String, offer: String, lang: String, now: String? = nil) -> NepAnswer {
        call("offer", [doc, offer, lang] + (now.map { [$0] } ?? []))
    }

    /// Runs one command on `doc`. `input` must be a JSON object or array.
    func run(_ doc: String, command: String, input: Any, now: String? = nil) -> NepAnswer {
        guard JSONSerialization.isValidJSONObject(input), let data = try? JSONSerialization.data(withJSONObject: input),
              let json = String(data: data, encoding: .utf8) else { return .failed(code: "INVALID_INPUT", detail: "input") }
        return call("run", [doc, command, json] + (now.map { [$0] } ?? []))
    }

    private func call(_ name: String, _ args: [String]) -> NepAnswer {
        lastException = nil
        guard let s = core.invokeMethod(name, withArguments: args)?.toString(), lastException == nil else {
            return .failed(code: "INTERNAL", detail: lastException ?? name)
        }
        return Self.read(s)
    }

    static func read(_ s: String) -> NepAnswer {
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
func nepDocument(_ body: [String: Any]) -> String? {
    guard let d = body["data"], JSONSerialization.isValidJSONObject(d),
          let data = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys]) else { return nil }
    return String(data: data, encoding: .utf8)
}
