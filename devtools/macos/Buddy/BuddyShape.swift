import Foundation

/// A question whose answer is a few words in a fixed shape, put to a light AI only: Claude Haiku, or a small model that is
/// already loaded on this Mac. The shape is a JSON schema. Whoever refuses it is asked once more without it, and that is
/// remembered until the app quits. Pure: the sending is handed in, so the tests answer for each of them.
/// Read from their documentation on 2026-12-29:
/// - Claude: `output_config.format`. An array cannot be held to three there, an object with three keys can. Haiku 5.5 turns
///   thinking off with "disabled".
/// - oMLX: `response_format` json_schema, `reasoning_effort` "none".
/// - Ollama: `format` and `think` on its own /api/chat. Not the OpenAI way: that one cannot say how long the context is, and a
///   length other than the loaded one makes Ollama load the model again (server/sched.go, `reloadReason`).
enum ChatBrief {
    /// The most an answer may be, in tokens; and the most the whole thing may take, a second try included, in seconds.
    static let short = 48, patience = 6.0

    /// The provider's own request, made short and given a shape.
    static func request(_ whole: URLRequest, shape: [String: Any]?) -> URLRequest {
        var b = whole.httpBody.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:], r = whole
        b["stream"] = false; b["stream_options"] = nil
        b["max_tokens"] = short
        if b["output_config"] != nil {   // Claude
            b["output_config"] = shape.map { ["effort": "low", "format": ["type": "json_schema", "schema": $0]] } ?? ["effort": "low"]
            b["thinking"] = ["type": "disabled"]
        } else if let shape {
            b["response_format"] = ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": shape]] as [String: Any]
        }
        r.httpBody = try? JSONSerialization.data(withJSONObject: b, options: [.sortedKeys])
        r.timeoutInterval = patience
        return r
    }
    /// For Ollama, with the context as the loaded model has it, so that nothing is loaded again and how long it stays is left alone.
    static func ollama(_ m: LocalAI.Loaded, home: String, ask: String, system: String, shape: [String: Any]?) throws -> URLRequest {
        var b: [String: Any] = ["model": m.name, "stream": false, "think": false, "shift": false, "options": ["num_ctx": m.context, "num_predict": short],
                                "messages": [["role": "system", "content": system], ["role": "user", "content": ask]]]
        b["format"] = shape
        return try ChatProviders.post(home + "/api/chat", headers: [:], body: b, timeout: patience)
    }

    /// The words of an answer in any of the three forms, never what was thought.
    static func read(_ data: Data) -> String {
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return "" }
        if let parts = j["content"] as? [[String: Any]] { return parts.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined() }
        let said = (j["choices"] as? [[String: Any]])?.first?["message"] ?? j["message"]
        return (said as? [String: Any])?["content"] as? String ?? ""
    }

    /// `request`: with the shape or without. `send`: its answer and status. `plain`: it is known to refuse the shape.
    static func ask(plain: Bool, _ request: (_ shaped: Bool) throws -> URLRequest, send: (URLRequest) async throws -> (Data, Int)) async throws -> (text: String?, plain: Bool) {
        var (data, status) = try await send(request(!plain)), without = plain
        // Not for a wrong key, a used up quota or a busy server: asking again would not help there.
        if !plain, [400, 404, 415, 422, 501].contains(status) { without = true; (data, status) = try await send(request(false)) }
        return status == 200 ? (read(data), without) : (nil, plain)
    }
}
