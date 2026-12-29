import Foundation

/// A question whose answer is a few words in a fixed shape: forced with a JSON schema wherever the provider can, and kept short.
/// Asked once more, and only once, when the schema or the word about thinking was refused, or when nothing came for want of room.
/// What a model turned out to need is remembered until the app quits, so that it is asked right the next time.
/// Pure: the sending is handed in, so the tests answer for every provider.
/// Read from their documentation on 2026-12-29:
/// - Claude: `output_config.format`, all models. An array cannot be held to three there, an object with three keys can.
///   Haiku 5.5 turns thinking off with "disabled", Sonnet 5.5 with "between_tools"; the others always may think.
/// - Groq: `response_format` json_schema, not together with streaming. `reasoning_effort` "none", but gpt-oss and Muse always think.
/// - OpenRouter: `response_format` json_schema, model by model; `reasoning.effort` "none", refused where thinking is a must.
/// - Ollama and oMLX: `response_format` json_schema, and `reasoning_effort`.
enum ChatBrief {
    /// For a model that answers at once, and for one that thinks first: the thinking counts in it.
    static let short = 48, room = 512

    struct Needs: Equatable {
        /// Takes no schema.
        var plain = false
        /// Thinks before it answers, whatever it is told.
        var thinks = false
        /// Takes no word about thinking.
        var mute = false
    }
    struct Reply: Equatable { var text = "", cut = false }

    /// What is known of a model before it was ever asked. Claude by way of someone else (the AI port) has no word that turns its thinking off.
    static func first(_ whole: URLRequest) -> Needs {
        let m = model(of: whole).lowercased(), own = body(whole)["output_config"] != nil
        return Needs(thinks: own ? off[m] == nil : ["claude", "gpt-oss", "muse-"].contains(where: m.contains))
    }
    /// The Claude models that can be told not to think first, and the word for it.
    private static let off = [ClaudeModel.haiku.rawValue: "disabled", ClaudeModel.sonnet.rawValue: "between_tools"]
    static func model(of r: URLRequest) -> String { body(r)["model"] as? String ?? "" }
    private static func body(_ r: URLRequest) -> [String: Any] { r.httpBody.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:] }

    /// The provider's own request, made short and given a shape.
    static func request(_ whole: URLRequest, shape: [String: Any], _ n: Needs) -> URLRequest {
        var b = body(whole), r = whole
        let model = (b["model"] as? String ?? "").lowercased()
        b["stream"] = false; b["stream_options"] = nil
        b["max_tokens"] = n.thinks ? room : short
        if b["output_config"] != nil {   // Claude
            var o: [String: Any] = ["effort": "low"]
            if !n.plain { o["format"] = ["type": "json_schema", "schema": shape] }
            b["output_config"] = o
            if !n.mute, let word = off[model] { b["thinking"] = ["type": word] }
        } else {
            b["response_format"] = n.plain ? nil : ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": shape]] as [String: Any]
            let effort = model.contains("gpt-oss") || model.contains("muse-") ? "low" : "none"
            b["reasoning_effort"] = nil
            if !n.mute { if whole.url?.host == "openrouter.ai" { b["reasoning"] = ["effort": effort] } else { b["reasoning_effort"] = effort } }
        }
        r.httpBody = try? JSONSerialization.data(withJSONObject: b, options: [.sortedKeys])
        r.timeoutInterval = 25
        return r
    }

    /// Either format's whole answer: only the words, never what was thought.
    static func read(_ data: Data) -> Reply {
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return Reply() }
        if let parts = j["content"] as? [[String: Any]] {
            return Reply(text: parts.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(), cut: j["stop_reason"] as? String == "max_tokens")
        }
        guard let c = (j["choices"] as? [[String: Any]])?.first else { return Reply() }
        return Reply(text: (c["message"] as? [String: Any])?["content"] as? String ?? "", cut: c["finish_reason"] as? String == "length")
    }

    /// What to change after a refusal; nil: asking again would not help (the key, the quota, a busy server).
    static func after(_ status: Int, _ data: Data, _ was: Needs) -> Needs? {
        guard [400, 404, 415, 422, 501].contains(status) else { return nil }
        let why = String(decoding: data.prefix(8000), as: UTF8.self).lowercased()
        let shape = ["response_format", "json_schema", "schema", "structured", "output_config.format", "grammar", "json"].contains(where: why.contains)
        let thought = ["reasoning", "thinking"].contains(where: why.contains)
        var n = was
        if shape || !thought { n.plain = true }
        // It thinks and will not be told not to: then it needs the room.
        if thought || !shape { n.mute = true; n.thinks = true }
        return n == was ? nil : n
    }

    /// `send`: one request, its answer and status. `good`: there is something to use in these words.
    static func ask(_ whole: URLRequest, shape: [String: Any], known: Needs? = nil, good: (String) -> Bool,
                    send: (URLRequest) async throws -> (Data, Int)) async throws -> (text: String?, needs: Needs, status: Int, data: Data) {
        var n = known ?? first(whole), again = false
        while true {
            let (data, status) = try await send(request(whole, shape: shape, n))
            if status == 200 {
                let r = read(data)
                if good(r.text) { return (r.text, n, status, data) }
                // Nothing at all, or the end came first: it was thinking.
                if !again, !n.thinks, r.cut || r.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { n.thinks = true; again = true; continue }
                return (nil, n, status, data)
            }
            if !again, let next = after(status, data, n) { n = next; again = true; continue }
            return (nil, n, status, data)
        }
    }
}
