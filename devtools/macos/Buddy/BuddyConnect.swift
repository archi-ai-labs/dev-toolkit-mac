import Foundation

// The ways to reach an AI besides an API key: the AI tools already signed in on this Mac (their own plans), Groq, a server
// that speaks the OpenAI format, and no AI at all. Pure, except `ToolRun`, which starts the tool.

/// How hard the model thinks. Only some connections take it (`Connection.thinks`).
enum Effort: String, CaseIterable {
    case auto, low, medium, high, xhigh, max
    var name: String {
        switch self {
        case .auto: "Auto"; case .low: "Low"; case .medium: "Medium"; case .high: "High"; case .xhigh: "X-High"; case .max: L("Max", "Tối đa")
        }
    }
    var about: String {
        switch self {
        case .auto: L("The model decides.", "Mô hình tự quyết.")
        case .low: L("Quick answers, little thinking.", "Trả lời nhanh, ít suy nghĩ.")
        case .medium: L("Some thinking. A good balance for most work.", "Suy nghĩ vừa phải. Hợp với đa số việc.")
        case .high: L("Thinks it through. Slower.", "Suy nghĩ kỹ. Chậm hơn.")
        case .xhigh: L("Thinks longer still.", "Suy nghĩ lâu hơn nữa.")
        case .max: L("As much as it takes. Slowest.", "Suy nghĩ hết mức. Chậm nhất.")
        }
    }
    /// What the request carries: nil leaves it to the model.
    var sent: String? { self == .auto ? nil : rawValue }
    /// Set from the settings before each answer.
    nonisolated(unsafe) static var now = Effort.auto
}

// MARK: AI tools on this Mac

/// An AI tool the person installed and signed in to. It is run as it is, with its own sign-in: Dev Buddy never reads or
/// keeps its credentials. It runs with no tools of its own (or read-only where it has no such switch), in an empty folder.
enum CLITool: String, CaseIterable {
    case claude, antigravity, cursor, codex

    var command: String {
        switch self { case .claude: "claude"; case .antigravity: "agy"; case .cursor: "cursor-agent"; case .codex: "codex" }
    }
    var name: String {
        switch self { case .claude: "Claude Code"; case .antigravity: "Antigravity"; case .cursor: "Cursor"; case .codex: "Codex" }
    }
    /// Who the words go to.
    var company: String {
        switch self { case .claude: "Anthropic"; case .antigravity: "Google"; case .cursor: "Cursor"; case .codex: "OpenAI" }
    }
    var thinks: Bool { self == .claude || self == .antigravity }
    /// Run and locked down on a real Mac. Cursor and Codex are not yet: they are shown, never offered.
    var checked: Bool { self == .claude || self == .antigravity }

    /// Where it may be installed. The app gets no shell PATH, so only absolute paths.
    func places(home: String) -> [String] {
        var dirs = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin"]
        if self == .claude { dirs.append("\(home)/.claude/local") }
        if self == .codex { dirs.append("/Applications/Codex.app/Contents/Resources") }
        return dirs.map { "\($0)/\(command)" }
    }
    func path(home: String = NSHomeDirectory(), exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        places(home: home).first(where: exists)
    }
    /// What signs in, typed in Terminal.
    var login: [String] {
        switch self { case .claude: ["auth", "login"]; case .antigravity, .cursor, .codex: ["login"] }
    }

    /// One question. `prompt` already holds the talk so far.
    func arguments(prompt: String, system: String, model: String?, effort: Effort) -> [String] {
        var a: [String]
        switch self {
        case .claude:
            // No tools at all, no settings, hooks or MCP servers of the person's own, nothing saved.
            a = ["-p", prompt, "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--tools", "",
                 "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config", "--system-prompt", system]
        case .antigravity:
            a = ["-p", system + "\n\n" + prompt, "--output-format", "stream-json", "--mode", "plan", "--sandbox"]   // plan: reads, never writes
        case .cursor:
            a = ["-p", system + "\n\n" + prompt, "--output-format", "stream-json", "--stream-partial-output", "--mode", "ask"]   // ask: read-only
        case .codex:
            a = ["exec", "--json", "--skip-git-repo-check", "--sandbox", "read-only", system + "\n\n" + prompt]
        }
        if let model, !model.isEmpty { a += self == .codex ? ["-m", model] : ["--model", model] }
        if thinks, let e = effort.sent { a += ["--effort", e] }
        return a
    }

    /// The talk so far and the new question, as one prompt: these tools take one at a time.
    static func prompt(_ turns: [ChatTurn], _ text: String) -> String {
        guard !turns.isEmpty else { return text }
        let before = turns.suffix(12).map { ($0.role == .user ? "User: " : "You: ") + $0.text }.joined(separator: "\n\n")
        return "Earlier in this chat:\n\n" + before + "\n\nNow the user says:\n\n" + text
    }

    /// One line of what it prints.
    func read(_ line: String) -> ChatEvent? {
        guard let j = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return nil }
        switch self {
        case .claude:
            switch j["type"] as? String {
            case "stream_event":
                guard let e = j["event"] as? [String: Any], e["type"] as? String == "content_block_delta",
                      let d = e["delta"] as? [String: Any], d["type"] as? String == "text_delta", let t = d["text"] as? String else { return nil }
                return .text(t)
            case "result":
                if j["is_error"] as? Bool == true { return .failed(Self.why(j["result"] as? String, self)) }
                return .end(j["stop_reason"] as? String == "max_tokens" ? ChatProviders.cutOff : nil)
            default: return nil
            }
        case .antigravity:
            if let s = j["step_update"] as? [String: Any] {
                guard s["step_type"] as? String == "agent_response", let t = s["text_delta"] as? String, !t.isEmpty else { return nil }
                return .text(t)
            }
            if let r = j["result"] as? [String: Any] {
                return r["status"] as? String == "SUCCESS" ? .end(nil) : .failed(Self.why((r["error"] as? String) ?? (r["message"] as? String), self))
            }
            return nil
        case .cursor:
            switch j["type"] as? String {
            case "assistant":
                let parts = ((j["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? []
                let t = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
                return t.isEmpty ? nil : .text(t)
            case "result":
                return j["is_error"] as? Bool == true ? .failed(Self.why(j["result"] as? String, self)) : .end(nil)
            default: return nil
            }
        case .codex:
            switch j["type"] as? String {
            case "item.completed":
                guard let i = j["item"] as? [String: Any], i["type"] as? String == "agent_message", let t = i["text"] as? String else { return nil }
                return .text(t)
            case "turn.completed": return .end(nil)
            case "turn.failed": return .failed(Self.why((j["error"] as? [String: Any])?["message"] as? String, self))
            case "error": return .failed(Self.why(j["message"] as? String, self))
            default: return nil
            }
        }
    }

    /// Words that mean it is not signed in. Said as a button to sign in, not as an error.
    static func signedOut(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["/login", "log in", "login", "sign in", "authentication required", "not logged in", "unauthorized", "invalid api key"].contains { t.contains($0) }
    }
    private static func why(_ text: String?, _ tool: CLITool) -> String {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? L("\(tool.name) stopped without an answer.", "\(tool.name) dừng mà không trả lời.") : String(t.prefix(300))
    }

    /// What `models` prints: one `id<tab or spaces>name` a line. Lines that are not a model are left out.
    static func models(_ out: String) -> [(id: String, name: String)] {
        out.split(separator: "\n").compactMap { line in
            let f = line.split(maxSplits: 1, whereSeparator: { $0 == "\t" }).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let id = f.first, !id.isEmpty, !id.contains(" "), id.rangeOfCharacter(from: .letters) != nil else { return nil }
            return (id, f.count > 1 && !f[1].isEmpty ? f[1] : id)
        }
    }
    /// How it lists its models, if it can.
    var listModels: [String]? {
        switch self { case .antigravity: ["models"]; case .cursor: ["--list-models"]; case .claude, .codex: nil }
    }
}

/// A question answered by an AI tool on this Mac, with the person's own plan.
struct ToolProvider: ChatProvider {
    var tool: CLITool
    var model: String?
    var id: String { "cli." + tool.rawValue }
    var name: String { model.map { ToolProvider.short($0, tool) } ?? tool.name }
    var about: String { L("With your \(tool.name) sign-in", "Dùng tài khoản \(tool.name) của bạn") }
    var pick: String { "cli:\(tool.rawValue)" + (model.map { ":" + $0 } ?? "") }
    var company: String { tool.company }
    let keyWords: [String] = [], keyStart = "", keysPage = "", canAct = false
    var needsKey: Bool { false }
    var stays: Bool { false }

    init(tool: CLITool, model: String? = nil) { self.tool = tool; self.model = model }
    init?(pick: String?) {
        guard let pick, pick.hasPrefix("cli:") else { return nil }
        let f = pick.dropFirst(4).split(separator: ":", maxSplits: 1).map(String.init)
        guard let t = f.first.flatMap(CLITool.init(rawValue:)) else { return nil }
        tool = t; model = f.count > 1 ? f[1] : nil
    }

    /// Claude Code takes the same models as the API.
    static func short(_ model: String, _ tool: CLITool) -> String {
        ClaudeModel(rawValue: model).map { $0.name.replacingOccurrences(of: "Claude ", with: "") } ?? model
    }

    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest { throw URLError(.unsupportedURL) }
    func read(line: String) -> ChatEvent? { tool.read(line) }
    func problem(status: Int, body: Data) -> String { "" }
}

/// Starts an AI tool and hands over what it prints, a line at a time.
final class ToolRun: @unchecked Sendable {
    private let process = Process()
    private let errors = Pipe()
    private var said = Data()

    /// An empty folder of its own: it starts there, so there is nothing around it to read.
    static var room: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DevTools/buddy-room", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// Just enough of a shell for the tool to find itself and its sign-in.
    static func environment(home: String, path: String) -> [String: String] {
        let bin = (path as NSString).deletingLastPathComponent
        var e = ["HOME": home, "PATH": "\(bin):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", "LANG": "en_US.UTF-8", "TERM": "dumb"]
        for k in ["USER", "LOGNAME", "TMPDIR"] { if let v = ProcessInfo.processInfo.environment[k] { e[k] = v } }
        return e
    }

    func lines(_ path: String, _ arguments: [String]) throws -> AsyncThrowingStream<String, Error> {
        let out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = Self.room
        process.environment = Self.environment(home: NSHomeDirectory(), path: path)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = errors
        errors.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if let self, self.said.count < 4_000 { self.said.append(d) }
        }
        try process.run()
        return AsyncThrowingStream { go in
            Task.detached {
                do { for try await line in out.fileHandleForReading.bytes.lines { go.yield(line) } ; go.finish() } catch { go.finish(throwing: error) }
            }
        }
    }
    /// What it wrote to stderr, for when it ends without an answer.
    var complaint: String { String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    func stop() { if process.isRunning { process.terminate() } }
    func finish() -> Int32 { process.waitUntilExit(); errors.fileHandleForReading.readabilityHandler = nil; return process.terminationStatus }
}

// MARK: API keys and servers

/// Groq: fast open models, an API key.
struct GroqProvider: ChatProvider {
    var model: String?
    let id = "groq", company = "Groq", keyWords = ["GROQ"], keyStart = "gsk_", keysPage = "https://console.groq.com/keys", canAct = false
    static let base = "https://api.groq.com/openai/v1"
    /// Until its list has come: a model Groq has had for long.
    static let fallback = "openai/gpt-oss-120b"
    var name: String { model ?? "Groq" }
    var about: String { L("Fast open models; API key", "Mô hình mở, nhanh; khoá API") }
    var pick: String { "groq" + (model.map { ":" + $0 } ?? "") }
    init(model: String? = nil) { self.model = model }
    init?(pick: String?) {
        guard let pick, pick == "groq" || pick.hasPrefix("groq:") else { return nil }
        let m = String(pick.dropFirst(5)); model = m.isEmpty ? nil : m
    }
    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest {
        try ChatProviders.post(Self.base + "/chat/completions", headers: ["authorization": "Bearer \(key)"], body: OpenChat.body(model ?? Self.fallback, turns, longest: 8_000, system: system), timeout: 120)
    }
    func read(line: String) -> ChatEvent? { OpenChat.read(line, from: company) }
    func problem(status: Int, body: Data) -> String { ChatProviders.problem(company, status: status, body: body) }
}

/// Any server that speaks the OpenAI format: LM Studio, llama.cpp, vLLM, a proxy. No key for now.
struct OtherProvider: ChatProvider {
    var address: String
    var model: String
    let id = "other", pick = "other", keyWords: [String] = [], keyStart = "", keysPage = "", canAct = false
    var name: String { model.isEmpty ? L("Other server", "Máy chủ khác") : model }
    var about: String { L("OpenAI-compatible server", "Máy chủ chuẩn OpenAI") }
    var company: String { URL(string: address)?.host ?? L("your server", "máy chủ của bạn") }
    var needsKey: Bool { false }
    /// Only this Mac counts as here: an address on the network is somewhere else.
    var stays: Bool { Self.loopback(address) }
    static func loopback(_ address: String) -> Bool {
        guard let h = URL(string: address)?.host?.lowercased() else { return false }
        return h == "localhost" || h == "127.0.0.1" || h == "::1" || h == "[::1]"
    }
    /// The base given, cleaned: up to /v1, no trailing slash.
    static func base(_ address: String) -> String? {
        var a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.contains("://") { a = "http://" + a }
        guard let u = URL(string: a), let s = u.scheme, s == "http" || s == "https", u.host != nil else { return nil }
        while a.hasSuffix("/") { a.removeLast() }
        if a.hasSuffix("/chat/completions") { a.removeLast("/chat/completions".count) }
        if !a.hasSuffix("/v1") { a += "/v1" }
        return a
    }
    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest {
        try ChatProviders.post(address + "/chat/completions", headers: [:], body: OpenChat.body(model, turns, longest: 8_000, system: system), timeout: 300)
    }
    func read(line: String) -> ChatEvent? { OpenChat.read(line, from: company) }
    func problem(status: Int, body: Data) -> String { ChatProviders.problem(company, status: status, body: body) }
}

/// No AI: it reads the Mac and answers simple questions itself (BuddyRouter). Works with no network.
struct OfflineProvider: ChatProvider {
    let id = "offline", pick = "offline", company = "", keyWords: [String] = [], keyStart = "", keysPage = "", canAct = false
    var name: String { L("Offline", "Ngoại tuyến") }
    var about: String { L("No AI: simple questions about the Mac", "Không dùng AI: hỏi đáp đơn giản về máy") }
    var needsKey: Bool { false }
    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest { throw URLError(.unsupportedURL) }
    func read(line: String) -> ChatEvent? { nil }
    func problem(status: Int, body: Data) -> String { "" }
}

/// Dev Buddy' own AI port on this Mac: it holds the keys and lists the models of every source plugged into it.
struct PortProvider: ChatProvider {
    var model: String?
    let id = "port", keyWords: [String] = [], keyStart = "", keysPage = "", canAct = false
    /// Set by the app from its settings; 4400 unless changed.
    nonisolated(unsafe) static var port = 4400
    /// Its models when last asked.
    nonisolated(unsafe) static var listed: [String] = []
    static var address: String { "http://127.0.0.1:\(port)/v1" }
    var pick: String { "port" + (model.map { ":" + $0 } ?? "") }
    var name: String { model ?? L("Dev Buddy AI port", "Cổng AI Dev Buddy") }
    var about: String { L("Models plugged into the AI port", "Model đã cắm vào Cổng AI") }
    var company: String { L("AI port", "Cổng AI") }
    var needsKey: Bool { false }
    /// The port passes the chat on to its sources (OpenRouter, Groq…), so it leaves this Mac.
    var stays: Bool { false }
    init(model: String? = nil) { self.model = model }
    init?(pick: String?) {
        guard let pick, pick == "port" || pick.hasPrefix("port:") else { return nil }
        let m = String(pick.dropFirst(5)); model = m.isEmpty ? nil : m
    }
    func chatRequest(_ turns: [ChatTurn], key: String, system: String) throws -> URLRequest {
        // With no model chosen yet: the first one it listed. The port explains itself when there is none.
        let m = model ?? Self.listed.first ?? ""
        return try ChatProviders.post(Self.address + "/chat/completions", headers: [:], body: OpenChat.body(m, turns, longest: 8_000, system: system), timeout: 300)
    }
    func read(line: String) -> ChatEvent? { OpenChat.read(line, from: company) }
    func problem(status: Int, body: Data) -> String {
        status == 0 ? L("The AI port is not running.", "Cổng AI chưa chạy.") : ChatProviders.problem(company, status: status, body: body)
    }
    /// The models that write text, from GET /v1/models.
    static func catalog(_ data: Data) -> [String] {
        guard let list = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { m in
            guard let id = m["id"] as? String, !id.isEmpty else { return nil }
            let caps = m["capabilities"] as? [String] ?? ["language"]
            return caps.contains("language") ? id : nil
        }
    }
}

/// The list "AI" picks from: one row a way of connecting, its models one level down.
struct Connection: Identifiable, Equatable {
    enum Kind: Equatable { case tool(CLITool), port, key, here, server, none }
    let id: String, name: String, kind: Kind
    /// A letter or symbol in a circle, and its colour, as the list shows it.
    let mark: String, tint: UInt32

    static let all: [Connection] = [
        Connection(id: "cli.claude", name: "Claude", kind: .tool(.claude), mark: "✳", tint: 0xD97757),
        Connection(id: "cli.antigravity", name: "Antigravity", kind: .tool(.antigravity), mark: "A", tint: 0x4285F4),
        Connection(id: "cli.cursor", name: "Cursor", kind: .tool(.cursor), mark: "C", tint: 0x8A8A8A),
        Connection(id: "cli.codex", name: "Codex", kind: .tool(.codex), mark: "◎", tint: 0x10A37F),
        Connection(id: "port", name: L("Dev Buddy AI port", "Cổng AI Dev Buddy"), kind: .port, mark: "{}", tint: 0x14A3A3),
        Connection(id: "claude", name: L("Claude (API key)", "Claude (khoá API)"), kind: .key, mark: "✳", tint: 0xD97757),
        Connection(id: "groq", name: "Groq", kind: .key, mark: "G", tint: 0xF55036),
        Connection(id: "openrouter", name: "OpenRouter", kind: .key, mark: "R", tint: 0x6467F2),
        Connection(id: "local", name: "Ollama", kind: .here, mark: "O", tint: 0x9A9A9A),
        Connection(id: "omlx", name: "oMLX", kind: .here, mark: "M", tint: 0x3F7FBF),
        Connection(id: "other", name: L("Other (OpenAI-compatible)", "Khác (chuẩn OpenAI)"), kind: .server, mark: "o", tint: 0x9A9A9A),
        Connection(id: "offline", name: L("Offline", "Ngoại tuyến"), kind: .none, mark: "⌁", tint: 0x9A9A9A),
    ]
    /// The app behind a `.here` row.
    var engine: LocalEngine { LocalEngine(rawValue: id) ?? .ollama }
    static func of(_ p: ChatProvider) -> Connection { all.first { $0.id == p.id } ?? all[all.count - 1] }
    var thinks: Bool {
        switch kind { case .tool(let t): t.thinks; case .key: id == "claude"; default: false }
    }
    /// The words that name it in a sentence ("dùng groq").
    var words: [String] {
        switch id {
        case "cli.claude": ["claude code", "claude"]
        case "cli.antigravity": ["antigravity", "agy", "gemini"]
        case "cli.cursor": ["cursor"]
        case "cli.codex": ["codex", "chatgpt"]
        case "claude": ["claude api", "anthropic"]
        case "groq": ["groq"]
        case "openrouter": ["openrouter", "open router"]
        case "local": ["ollama"]
        case "omlx": ["omlx", "mlx"]
        case "port": ["cổng ai", "cổng", "ai port", "port", "dev tools"]
        case "other": ["lm studio", "lmstudio", "openai-compatible", "máy chủ khác", "other server"]
        default: ["offline", "ngoại tuyến", "không dùng ai", "không ai", "no ai"]
        }
    }
}

/// How much a model is used: one point a question, worth half after two weeks, so the list follows the person's habits.
/// Kept on this Mac only.
struct ModelUse: Codable, Equatable {
    /// `ChatProvider.pick`: the connection and its model.
    var pick: String, name: String, score: Double, at: Date

    static let half: TimeInterval = 14 * 86400
    func worth(_ now: Date) -> Double { score * pow(0.5, max(0, now.timeIntervalSince(at)) / Self.half) }

    /// One more question to `pick`. The least used go when there are more than 20.
    static func add(_ pick: String, name: String, to list: [ModelUse], now: Date = Date()) -> [ModelUse] {
        let before = list.first { $0.pick == pick }?.worth(now) ?? 0
        let all = list.filter { $0.pick != pick } + [ModelUse(pick: pick, name: name, score: before + 1, at: now)]
        return Array(sorted(all, now).prefix(20))
    }
    /// The most used first, without the one in use.
    static func top(_ list: [ModelUse], without pick: String, now: Date = Date()) -> [ModelUse] { sorted(list, now).filter { $0.pick != pick } }
    private static func sorted(_ l: [ModelUse], _ now: Date) -> [ModelUse] {
        l.sorted { let a = $0.worth(now), b = $1.worth(now); return a == b ? $0.pick < $1.pick : a > b }
    }
}
