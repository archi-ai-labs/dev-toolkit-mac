import Foundation

/// Claude Haiku request/response shape (raw HTTP — there is no official Swift SDK).
/// The app sends chat through the local AI port; these builders stay for the Clip tests
/// and for the same field names the port's Claude adapter must keep.
enum HaikuAPI {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let model = "claude-haiku-5-5"
    static let apiVersion = "2026-10-21"
    static let maxInputCharacters = 8_000

    /// Line that separates the translation from the term notes when a model ignores the JSON shape.
    static let termsMarker = "@@TERMS@@"
    static let maxTerms = 6

    /// English → Vietnamese, used by the offline request tests. Live translation calls `prompt(from:to:)`.
    static var systemPrompt: String { prompt(from: "English", to: "Vietnamese") }

    /// Object the chat request requires. `translation` is the word-by-word text. Each `terms` item is
    /// one extra reading a single fluent sentence would have collapsed.
    static let jsonSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "properties": [
            "translation": ["type": "string"],
            "terms": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "term": ["type": "string"],
                        "gloss": ["type": "string"],
                        "other": ["type": "string"],
                    ],
                    "required": ["term", "gloss", "other"],
                ],
            ],
        ],
        "required": ["translation", "terms"],
    ]

    /// OpenAI-style constraint. The local port copies `schema` into Claude's `output_config.format`.
    static let responseFormat: [String: Any] = [
        "type": "json_schema",
        "json_schema": [
            "name": "translation",
            "strict": true,
            "schema": jsonSchema,
        ],
    ]

    /// Word-by-word translation, forced into `jsonSchema`. `terms` stays empty when nothing has a second reading.
    static func prompt(from source: String, to target: String) -> String {
        """
        You translate \(source) into \(target), word by word.
        Return only a JSON object with the keys "translation" and "terms". No markdown fence and no prose around the JSON.
        "translation" is a string and is the translation only. Keep the source word order and the clause order. Render each word or fixed phrase as its closest \(target) equivalent. Do not summarize, soften, or rewrite it into a different sentence. Keep line breaks, lists, code, URLs, numbers and proper nouns as they are. If a part is already \(target), or is code, leave that part unchanged. For an idiom, "translation" is still the word-by-word gloss, not the idiomatic meaning.
        "terms" is an array of at most \(maxTerms) objects. Each object has "term" (the source word or phrase), "gloss" (that word-by-word rendering, in \(target)), and "other" (another reading in \(target): an idiom, jargon, tone, or a more natural way to say it). Use an empty string for "other" when there is no second reading. Use an empty array when every word has only one plain reading.
        """
    }

    struct Term: Equatable {
        var term: String
        var meaning: String
    }

    /// Splits Claude's reply at the last marker line. No marker → the whole reply is the translation.
    /// Lines that are not "term :: meaning" are dropped, so a stray line never ends up in the notes.
    static func splitTerms(_ reply: String) -> (translation: String, terms: [Term]) {
        let lines = reply.components(separatedBy: "\n")
        guard let i = lines.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces) == termsMarker }) else {
            return (reply.trimmingCharacters(in: .whitespacesAndNewlines), [])
        }
        let translation = lines[..<i].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = lines[(i + 1)...].compactMap { line -> Term? in
            var l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("- ") || l.hasPrefix("• ") { l.removeFirst(2) }
            guard let r = l.range(of: "::") else { return nil }
            let term = l[..<r.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " `*\""))
            let meaning = l[r.upperBound...].trimmingCharacters(in: .whitespaces)
            return term.isEmpty || meaning.isEmpty ? nil : Term(term: term, meaning: meaning)
        }
        let fallback = lines.filter { $0.trimmingCharacters(in: .whitespaces) != termsMarker }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (translation.isEmpty ? fallback : translation,
                Array(terms.prefix(maxTerms)))
    }

    enum Decoded: Equatable {
        case ready(String, [Term])
        case unreadable
    }

    /// JSON object when the reply is one. A plain sentence, or the old marker block, still comes through.
    /// A reply that starts as JSON and does not parse is unreadable, so the raw object is never shown as the translation.
    static func decode(_ reply: String) -> Decoded {
        switch probeJSON(reply) {
        case .object(let object):
            guard let translation = object["translation"] as? String else { return .unreadable }
            let text = translation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return .unreadable }
            return .ready(text, jsonTerms(object["terms"]))
        case .broken:
            return .unreadable
        case .absent:
            let split = splitTerms(reply)
            let text = split.translation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return .unreadable }
            return .ready(text, split.terms)
        }
    }

    private enum JSONProbe {
        case absent
        case object([String: Any])
        case broken
    }

    /// A fenced block or a reply that starts with `{` is JSON. Anything else is left for the plain-text path.
    private static func probeJSON(_ reply: String) -> JSONProbe {
        var s = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let fenced = s.hasPrefix("```")
        if fenced {
            if let nl = s.firstIndex(of: "\n") { s = String(s[s.index(after: nl)...]) }
            if let fence = s.range(of: "```", options: .backwards) { s = String(s[..<fence.lowerBound]) }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard fenced || s.hasPrefix("{") else { return .absent }
        guard let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}"), start < end else { return .broken }
        let slice = Data(String(s[start...end]).utf8)
        guard let object = (try? JSONSerialization.jsonObject(with: slice)) as? [String: Any] else { return .broken }
        return .object(object)
    }

    private static func jsonTerms(_ raw: Any?) -> [Term] {
        let rows = raw as? [[String: Any]] ?? []
        let terms = rows.compactMap { row -> Term? in
            let term = (row["term"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let gloss = (row["gloss"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let other = (row["other"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let meaning: String
            if !gloss.isEmpty && !other.isEmpty { meaning = "\(gloss) | \(other)" }
            else { meaning = gloss.isEmpty ? other : gloss }
            return term.isEmpty || meaning.isEmpty ? nil : Term(term: term, meaning: meaning)
        }
        return Array(terms.prefix(maxTerms))
    }

    enum Outcome: Equatable {
        case translated(String)
        case failed(String)
    }

    static func makeRequest(text: String, apiKey: String) throws -> URLRequest {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 8_000,                       // room for adaptive thinking + the translation
            "output_config": [                         // translation needs little reasoning: fast + cheap
                "effort": "low",
                "format": ["type": "json_schema", "schema": jsonSchema],
            ],
            "system": systemPrompt,
            "messages": [["role": "user", "content": text]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parse(status: Int, data: Data) -> Outcome {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failed(L("Couldn't read the response from Anthropic (HTTP \(status)).", "Phản hồi từ Anthropic không đọc được (HTTP \(status))."))
        }
        guard status == 200 else {
            let message = (json["error"] as? [String: Any])?["message"] as? String ?? ""
            return .failed(hint(for: status) + (message.isEmpty ? "" : " (\(message))"))
        }
        let stopReason = json["stop_reason"] as? String
        if stopReason == "refusal" {
            return .failed(L("Claude declined to translate this text.", "Claude từ chối dịch đoạn này."))
        }
        // Read blocks by type: Haiku 5.5 may put `thinking` blocks before the text.
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failed(L("Claude returned no translation.", "Claude không trả về bản dịch."))
        }
        return .translated(stopReason == "max_tokens" ? text + " …" : text)
    }

    static func hint(for status: Int) -> String {
        switch status {
        case 401, 403: return L("The API key is wrong or has been revoked.", "API key sai hoặc đã bị thu hồi.")
        case 429: return L("Too many requests or quota used up — try again later.", "Gửi quá nhiều yêu cầu hoặc hết hạn mức — thử lại sau.")
        case 400: return L("Invalid request.", "Yêu cầu không hợp lệ.")
        case 500...599: return L("Anthropic's server is busy — try again later.", "Máy chủ Anthropic đang bận — thử lại sau.")
        default: return L("HTTP error \(status).", "Lỗi HTTP \(status).")
        }
    }
}
