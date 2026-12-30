import Foundation

/// The apps that run AI models on this Mac. The raw value is the start of a saved pick ("local:gemma3:4b", "omlx:qwen"):
/// "local" has meant Ollama since before there was a choice, so the same model name in both apps never gets mixed up.
enum LocalEngine: String, CaseIterable {
    case ollama = "local", omlx

    var name: String { switch self { case .ollama: "Ollama"; case .omlx: "oMLX" } }
    var app: String { name + ".app" }
    var site: String { switch self { case .ollama: "https://ollama.com/download"; case .omlx: "https://github.com/jundot/omlx/releases" } }
    var other: LocalEngine { self == .ollama ? .omlx : .ollama }
}

/// A model that runs on this Mac, through Ollama or oMLX. No cost, and what is typed stays here.
struct LocalProvider: ChatProvider {
    var engine = LocalEngine.ollama
    /// nil: the person wants one, but there is none to pick yet.
    var model: String?
    var id: String { engine.rawValue }
    var company: String { engine.name }
    /// oMLX can be set to ask for a key of its own; Ollama never does.
    var keyWords: [String] { engine == .omlx ? ["OMLX"] : [] }
    var keysPage: String { engine == .omlx ? LocalAI.home(.omlx) + "/admin" : "" }
    let keyStart = "", canAct = false, needsKey = false
    var name: String { model ?? L("AI on this Mac", "AI trên máy này") }
    var about: String {
        model == nil ? L("Free, no key; needs \(engine.name)", "Miễn phí, không cần khoá; cần \(engine.name)")
            : L("\(engine.name), on this Mac; chat only", "\(engine.name), trên máy này; chỉ trò chuyện")
    }
    var pick: String { id + (model.map { ":" + $0 } ?? "") }

    init(engine: LocalEngine = .ollama, model: String? = nil) { self.engine = engine; self.model = model }
    /// From what is saved. nil: not a model on this Mac.
    init?(pick: String?) {
        guard let pick, let e = LocalEngine.allCases.first(where: { pick == $0.rawValue || pick.hasPrefix($0.rawValue + ":") }) else { return nil }
        let m = String(pick.dropFirst(e.rawValue.count + 1))
        engine = e; model = m.isEmpty ? nil : m
    }

    /// Can answer now, as far as is known.
    func ready(_ s: LocalAI.State) -> Bool {
        switch s {
        case .unknown: model != nil
        case .off, .locked, .spread: false
        case .models(let have): model.map(have.contains) ?? false
        }
    }

    /// Loading a model into memory takes a while, hence the long wait. `key` is oMLX's own; Ollama is never handed one.
    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest {
        var body = OpenChat.body(model ?? "", turns, longest: 8_000, system: system), headers: [String: String] = [:]
        // Some models think unless told not to: a long silence (over a minute with Qwen on Ollama), and the answer cut short by
        // what was thought.
        body["reasoning_effort"] = "none"
        if engine == .omlx, !key.isEmpty { headers["authorization"] = "Bearer \(key)" }
        return try ChatProviders.post(LocalAI.home(engine) + "/v1/chat/completions", headers: headers, body: body, timeout: 300)
    }
    func read(line: String) -> ChatEvent? { OpenChat.read(line, from: company) }
    func problem(status: Int, body: Data) -> String { ChatProviders.problem(company, status: status, body: body) }
}

/// What Ollama and oMLX have on this Mac. Asked only when a list or the chat is about to be shown.
@MainActor final class LocalAI {
    enum State: Equatable {
        case unknown, off, models([String])
        /// oMLX wants a key, and there is none or it is not the right one.
        case locked
        /// oMLX may split a model over several Macs: the words would leave this one, so it is not used.
        case spread
    }
    static let shared = LocalAI()
    private var states: [LocalEngine: State] = [:]
    func state(_ e: LocalEngine) -> State { states[e] ?? .unknown }
    func names(_ e: LocalEngine) -> [String] { if case .models(let m) = state(e) { m } else { [] } }

    /// Where each one listens, always on this Mac. oMLX's is looked up again at every check.
    nonisolated static func home(_ e: LocalEngine) -> String { switch e { case .ollama: ollamaHome; case .omlx: omlxHome } }
    nonisolated(unsafe) static var ollamaHome = "http://127.0.0.1:11434"
    nonisolated(unsafe) static var omlxHome = omlxDefault
    nonisolated static let omlxDefault = "http://127.0.0.1:8000"
    /// An address of your own for oMLX: `defaults write local.devtools.menubar buddy.omlx.address http://127.0.0.1:9000`.
    nonisolated static let addressKey = "buddy.omlx.address"
    /// Reads the saved address and oMLX's settings file.
    var omlxFacts: () -> (saved: String?, settings: Data?) = {
        (UserDefaults.standard.string(forKey: LocalAI.addressKey), try? Data(contentsOf: URL(fileURLWithPath: NSHomeDirectory() + "/.omlx/settings.json")))
    }
    /// The key chosen for oMLX, without asking for Touch ID. Set by the app; nil: none, or still locked.
    var omlxKey: () async -> String? = { nil }

    /// The two things needed from oMLX's own settings. The file also holds secrets: nothing else in it is decoded.
    struct OMLXSettings: Decodable {
        struct Server: Decodable { var port: Int?, distributed_inference_enabled: Bool? }
        var server: Server?
    }
    /// The address of your own when it is on this Mac, else the port in oMLX's settings, else the one oMLX comes with.
    nonisolated static func omlx(saved: String?, settings: Data?) -> (home: String, spread: Bool) {
        let s = settings.flatMap { try? JSONDecoder().decode(OMLXSettings.self, from: $0) }?.server
        let spread = s?.distributed_inference_enabled == true
        if let base = saved.flatMap(OtherProvider.base), OtherProvider.loopback(base) { return (String(base.dropLast("/v1".count)), spread) }
        if let p = s?.port, (1...65535).contains(p) { return ("http://127.0.0.1:\(p)", spread) }
        return (omlxDefault, spread)
    }

    /// Straight to this Mac: past any proxy, and never on to another address.
    nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil; c.connectionProxyDictionary = [:]
        return URLSession(configuration: c, delegate: StayHere(), delegateQueue: nil)
    }()
    private final class StayHere: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    @discardableResult func check(_ e: LocalEngine) async -> State {
        let s = e == .ollama ? await askOllama() : await askOMLX()
        states[e] = s
        return s
    }
    /// Both at the same time: one that is off or slow adds nothing to the other's wait.
    func checkAll() async {
        async let a = check(.ollama), b = check(.omlx)
        _ = await (a, b)
    }

    private func askOllama() async -> State {
        guard let (status, data) = await Self.get(Self.home(.ollama) + "/api/tags"), status == 200, let m = Self.models(in: data) else { return .off }
        return .models(m)
    }
    private func askOMLX() async -> State {
        let f = omlxFacts(), at = Self.omlx(saved: f.saved, settings: f.settings)
        Self.omlxHome = at.home
        if at.spread { return .spread }
        let url = at.home + "/v1/models"
        guard var (status, data) = await Self.get(url) else { return .off }
        // The key goes out only once oMLX itself has asked for it: something else may be listening on that port.
        if status == 401 {
            guard Self.asksForKey(data) else { return .off }
            guard let key = await omlxKey(), !key.isEmpty else { return .locked }
            guard let again = await Self.get(url, key: key) else { return .off }
            (status, data) = again
            if status == 401 { return .locked }
        }
        guard status == 200, let m = Self.omlxModels(in: data) else { return .off }
        return .models(m)
    }
    /// A chat model that is in memory now.
    struct Loaded: Equatable, Sendable { var engine: LocalEngine, name: String, bytes: Int, context = 0 }
    /// Larger than this is too slow for a word in passing, and somebody's real work.
    nonisolated static let light = 20_000_000_000
    /// Whether either app answers, and the smallest light chat model one of them has loaded. Only asks: nothing is loaded or changed.
    func loaded(now: Date = Date()) async -> (answers: Bool, small: Loaded?) {
        await checkAll()
        var all: [Loaded] = [], answers = false
        if case .models(let chat) = state(.ollama) {
            answers = true
            if let (status, data) = await Self.get(Self.home(.ollama) + "/api/ps"), status == 200 { all += Self.ollamaLoaded(in: data, chat: chat, now: now) }
        }
        if case .models(let chat) = state(.omlx) {
            answers = true
            let url = Self.home(.omlx) + "/v1/models/status"
            var got = await Self.get(url)
            if let g = got, g.0 == 401, Self.asksForKey(g.1), let key = await omlxKey(), !key.isEmpty { got = await Self.get(url, key: key) }
            if let (status, data) = got, status == 200 { all += Self.omlxLoaded(in: data, chat: chat) }
        }
        return (answers, all.filter { $0.bytes > 0 && $0.bytes <= Self.light }.min { $0.bytes < $1.bytes })
    }
    /// From GET /api/ps. One about to go, or whose context is not told, is left out: asking it could load it again.
    nonisolated static func ollamaLoaded(in data: Data, chat: [String], now: Date) -> [Loaded] {
        let list = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["models"] as? [[String: Any]] ?? []
        return list.compactMap { m in
            guard let name = m["name"] as? String, chat.contains(name), let bytes = m["size"] as? Int, let context = m["context_length"] as? Int, context > 0,
                  let goes = (m["expires_at"] as? String).flatMap({ ISO8601DateFormatter().date(from: $0.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)) }),
                  goes.timeIntervalSince(now) > 30 else { return nil }
            return Loaded(engine: .ollama, name: name, bytes: bytes, context: context)
        }
    }
    /// From oMLX's GET /v1/models/status.
    nonisolated static func omlxLoaded(in data: Data, chat: [String]) -> [Loaded] {
        let list = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["models"] as? [[String: Any]] ?? []
        return list.compactMap { m in
            guard let id = m["id"] as? String, chat.contains(id), m["loaded"] as? Bool == true, m["is_loading"] as? Bool != true, m["is_helper"] as? Bool != true, m["distributed"] as? Bool != true,
                  let bytes = m["actual_size"] as? Int ?? m["estimated_size"] as? Int else { return nil }
            return Loaded(engine: .omlx, name: id, bytes: bytes)
        }
    }
    nonisolated private static func get(_ url: String, key: String? = nil) async -> (Int, Data)? {
        guard let u = URL(string: url) else { return nil }
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
        if let key { r.setValue("Bearer \(key)", forHTTPHeaderField: "authorization") }
        guard let (data, response) = try? await session.data(for: r), let h = response as? HTTPURLResponse else { return nil }
        return (h.statusCode, data)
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

    /// oMLX's models that can chat, from GET /v1/models. nil: some other server answered.
    /// Each says its kind: "llm" and "vlm" chat, the rest embed, rank, listen or speak. One without a kind goes by its name.
    nonisolated static func omlxModels(in data: Data) -> [String]? {
        guard let list = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["data"] as? [[String: Any]] else { return nil }
        let own = list.filter { $0["owned_by"] as? String == "omlx" }
        if own.isEmpty, !list.isEmpty { return nil }
        let silent = ["embed", "rerank", "bert", "bge-", "whisper", "tts"]
        return Set(own.compactMap { m -> String? in
            guard let id = m["id"] as? String, !id.isEmpty, !id.hasPrefix("cluster--") else { return nil }
            if let kind = m["model_type"] as? String { return kind == "llm" || kind == "vlm" ? id : nil }
            let low = id.lowercased()
            return silent.contains(where: low.contains) ? nil : id
        }).sorted()
    }
    /// A model's name as people say it: Ollama adds ":latest".
    nonisolated static func short(_ m: String) -> String { m.hasSuffix(":latest") ? String(m.dropLast(7)) : m }
    /// The same model under the other app's name for it. Only ever suggested: the person switches.
    nonisolated static func twin(_ m: String?, in have: [String]) -> String? {
        guard let m else { return nil }
        return have.first { short($0).lowercased() == short(m).lowercased() }
    }
    /// What "Use" picks: the model used last, or for a first time the one used in the other app, else the first.
    /// nil: the one used last is gone, so the person picks; or there is none.
    nonisolated static func start(saved: String?, have: [String], elsewhere: String?) -> String? {
        if let saved { return have.contains(saved) ? saved : nil }
        return twin(elsewhere, in: have) ?? have.first
    }
    nonisolated static func gone(_ saved: String?, _ s: State) -> Bool {
        if case .models(let have) = s, let saved { !have.contains(saved) } else { false }
    }
    /// The line under the app's name in Settings. No model to chat with is a plain fact, not a fault.
    nonisolated static func line(_ e: LocalEngine, saved: String?, mine: State, other: State) -> (ok: Bool, text: String) {
        switch mine {
        case .unknown, .off: return (false, L("Not running", "Chưa chạy"))
        case .locked: return (false, L("Needs its key", "Cần khoá"))
        case .spread: return (false, L("Shared with other Macs", "Đang chạy chung nhiều máy"))
        case .models(let have):
            guard gone(saved, mine), let saved else {
                return have.isEmpty ? (false, L("No chat model", "Chưa có mô hình trò chuyện")) : (true, L("Ready · \(have.count) model(s)", "Sẵn sàng · \(have.count) mô hình"))
            }
            var there: [String] = []
            if case .models(let o) = other { there = o }
            let left = twin(saved, in: there) != nil ? L("\(e.other.name) has it", "\(e.other.name) đang có")
                : have.isEmpty ? L("no chat model", "chưa có mô hình trò chuyện") : L("pick another", "chọn mô hình khác")
            return (!have.isEmpty, L("\(short(saved)) is gone · \(left)", "Không còn \(short(saved)) · \(left)"))
        }
    }
    /// How oMLX words a 401.
    nonisolated static func asksForKey(_ data: Data) -> Bool {
        let e = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? [String: Any]
        return e?["type"] as? String == "authentication_error"
    }
}
