import Foundation

/// A model that runs on this Mac, through Ollama. No key and no cost, and what is typed stays here.
struct LocalProvider: ChatProvider {
    /// nil: the person wants one, but there is none to pick yet.
    var model: String?
    let id = "local", company = "Ollama", keyWords: [String] = [], keyStart = "", keysPage = "", canAct = false, needsKey = false
    var name: String { model ?? L("AI on this Mac", "AI trên máy này") }
    var about: String { model == nil ? L("Free, no key; needs Ollama", "Miễn phí, không cần khoá; cần Ollama") : L("On this Mac, free; chat only", "Trên máy này, miễn phí; chỉ trò chuyện") }
    var pick: String { model.map { "local:" + $0 } ?? "local" }

    init(model: String? = nil) { self.model = model }
    /// From what is saved. nil: not a model on this Mac.
    init?(pick: String?) {
        guard let pick, pick == "local" || pick.hasPrefix("local:") else { return nil }
        let m = String(pick.dropFirst("local:".count))
        model = m.isEmpty ? nil : m
    }

    /// Can answer now, as far as is known.
    func ready(_ s: LocalAI.State) -> Bool {
        switch s {
        case .unknown: model != nil
        case .off: false
        case .models(let have): model.map(have.contains) ?? false
        }
    }

    /// The key is never used, whatever is handed in. Loading a model into memory takes a while, hence the long wait.
    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest {
        try ChatProviders.post(LocalAI.home + "/v1/chat/completions", headers: [:], body: OpenChat.body(model ?? "", turns, longest: 8_000, system: system), timeout: 300)
    }
    func read(line: String) -> ChatEvent? { OpenChat.read(line, from: company) }
    func problem(status: Int, body: Data) -> String { ChatProviders.problem(company, status: status, body: body) }
}

/// What Ollama has on this Mac. Asked only when a list or the chat is about to be shown.
@MainActor final class LocalAI {
    enum State: Equatable { case unknown, off, models([String]) }
    nonisolated static let home = "http://127.0.0.1:11434"
    static let shared = LocalAI()
    private(set) var state = State.unknown
    var names: [String] { if case .models(let m) = state { m } else { [] } }

    /// Straight to this Mac: past any proxy, and never on to another address.
    nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil; c.connectionProxyDictionary = [:]
        return URLSession(configuration: c, delegate: StayHere(), delegateQueue: nil)
    }()
    private final class StayHere: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    @discardableResult func check() async -> State {
        let r = URLRequest(url: URL(string: Self.home + "/api/tags")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
        if let (data, response) = try? await Self.session.data(for: r), (response as? HTTPURLResponse)?.statusCode == 200, let m = Self.models(in: data) { state = .models(m) } else { state = .off }
        return state
    }

    /// The models that can chat and run here. Ollama also lists ones that run on its own servers: those send the words out.
    nonisolated static func models(in data: Data) -> [String]? {
        guard let list = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["models"] as? [[String: Any]] else { return nil }
        return list.compactMap { m in
            guard let name = m["name"] as? String, !name.isEmpty else { return nil }
            let away = !(m["remote_host"] as? String ?? "").isEmpty || !(m["remote_model"] as? String ?? "").isEmpty || name.hasSuffix(":cloud") || name.hasSuffix("-cloud")
            let family = (m["details"] as? [String: Any])?["family"] as? String ?? ""
            let can = m["capabilities"] as? [String]
            let talks = can.map { $0.isEmpty || $0.contains("completion") } ?? true
            return away || !talks || family.contains("bert") || name.contains("embed") ? nil : name
        }.sorted()
    }
}
