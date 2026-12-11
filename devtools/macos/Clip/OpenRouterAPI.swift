import Foundation

/// OpenRouter chat completion for the free router (`openrouter/free`).
/// Same translation instructions as Claude Haiku, so the JSON object still splits the same way.
enum OpenRouterAPI {
    static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
    static let model = "openrouter/free"
    static let maxInputCharacters = HaikuAPI.maxInputCharacters

    static func makeRequest(text: String, apiKey: String) throws -> URLRequest {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "authorization")
        request.setValue("Dev Tools", forHTTPHeaderField: "x-title")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4_000,
            "response_format": HaikuAPI.responseFormat,
            "messages": [
                ["role": "system", "content": HaikuAPI.systemPrompt],
                ["role": "user", "content": text],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parse(status: Int, data: Data) -> HaikuAPI.Outcome {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failed(L("Couldn't read the response from OpenRouter (HTTP \(status)).", "Phản hồi từ OpenRouter không đọc được (HTTP \(status))."))
        }
        guard status == 200 else {
            let message = errorMessage(json)
            return .failed(hint(for: status) + (message.isEmpty ? "" : " (\(message))"))
        }
        let choices = json["choices"] as? [[String: Any]] ?? []
        let message = choices.first?["message"] as? [String: Any]
        let text = contentText(message?["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failed(L("OpenRouter returned no translation.", "OpenRouter không trả về bản dịch."))
        }
        let finish = choices.first?["finish_reason"] as? String
        return .translated(finish == "length" ? text + " …" : text)
    }

    /// A message content is a string, or a list of parts (`{"type":"text","text":…}`).
    private static func contentText(_ raw: Any?) -> String {
        if let s = raw as? String { return s }
        let parts = raw as? [[String: Any]] ?? []
        return parts.compactMap { $0["text"] as? String }.joined()
    }

    private static func errorMessage(_ json: [String: Any]) -> String {
        if let s = json["error"] as? String { return s }
        return (json["error"] as? [String: Any])?["message"] as? String ?? ""
    }

    static func hint(for status: Int) -> String {
        switch status {
        case 401, 403: return L("The API key is wrong or has been revoked.", "API key sai hoặc đã bị thu hồi.")
        case 429: return L("Too many requests or the free quota is used up — try again later.", "Gửi quá nhiều yêu cầu hoặc hết hạn mức miễn phí — thử lại sau.")
        case 400: return L("Invalid request.", "Yêu cầu không hợp lệ.")
        case 500...599: return L("OpenRouter's server is busy — try again later.", "Máy chủ OpenRouter đang bận — thử lại sau.")
        default: return L("HTTP error \(status).", "Lỗi HTTP \(status).")
        }
    }
}
