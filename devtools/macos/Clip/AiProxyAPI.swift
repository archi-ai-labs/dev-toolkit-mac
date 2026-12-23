import Foundation

/// Chat request the menu-bar app sends to the local AI port (the NOW process).
/// The vendor key is posted to that port first and is not put on this request.
enum AiProxyAPI {
    static let claudeProvider = "claude"
    static let openRouterProvider = "openrouter"

    static func makeKeyRequest(base: String, provider: String, apiKey: String) throws -> URLRequest {
        guard let url = URL(string: base + "/api/ai/keys") else {
            throw NSError(domain: "AiProxy", code: 1)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["provider": provider, "apiKey": apiKey])
        return request
    }

    static func makeChatRequest(base: String, model: String, text: String, prompt: String = HaikuAPI.systemPrompt) throws -> URLRequest {
        guard let url = URL(string: base + "/v1/chat/completions") else {
            throw NSError(domain: "AiProxy", code: 1)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 130)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4_000,
            "response_format": HaikuAPI.responseFormat,
            "messages": [
                ["role": "system", "content": prompt],
                ["role": "user", "content": text],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// OpenAI chat completion, which is what the local port returns for every provider.
    static func parse(status: Int, data: Data) -> HaikuAPI.Outcome {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failed(L("Couldn't read the AI port's reply (HTTP \(status)).", "Không đọc được phản hồi từ cổng AI (HTTP \(status))."))
        }
        if status != 200 {
            let message = json["error"] as? String ?? (json["error"] as? [String: Any])?["message"] as? String ?? ""
            return .failed(hint(for: status) + (message.isEmpty ? "" : " (\(message))"))
        }
        let choices = json["choices"] as? [[String: Any]] ?? []
        let message = choices.first?["message"] as? [String: Any]
        let text = contentText(message?["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failed(L("The model returned no translation.", "Model không trả về bản dịch."))
        }
        let finish = choices.first?["finish_reason"] as? String
        return .translated(finish == "length" ? text + " …" : text)
    }

    private static func contentText(_ raw: Any?) -> String {
        if let s = raw as? String { return s }
        let parts = raw as? [[String: Any]] ?? []
        return parts.compactMap { $0["text"] as? String }.joined()
    }

    private static func hint(for status: Int) -> String {
        switch status {
        case 401: return L("The AI port has no API key for this model.", "Cổng AI chưa có API key cho model này.")
        case 404: return L("This model is not on the local AI port.", "Model này không có trên cổng AI local.")
        case 429: return L("The upstream rate limit or free quota is used up.", "Nguồn đang giới hạn hoặc hết hạn mức miễn phí.")
        case 502, 504: return L("The upstream did not answer.", "Nguồn không trả lời.")
        default: return L("The AI port returned HTTP \(status).", "Cổng AI trả HTTP \(status).")
        }
    }
}
