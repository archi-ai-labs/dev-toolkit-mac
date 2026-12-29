import Foundation

/// One question to the AI chosen for the buddy, the whole answer back: for pages that need words or numbers, not a chat.
/// The same choice, keys, privacy checks and spending count as the chat. Used by YouTube and by Health › Limits.
enum BuddyAsk {
    struct Problem: Error { let message: String }

    /// The AI chosen for the buddy, or why there is none.
    @MainActor static func chosen() -> (ai: ChatProvider?, label: String) {
        let p = ChatProviders.find(BuddySettings.provider)
        if p is OfflineProvider { return (nil, L("Choose an AI for the buddy first (/ai in its chat).", "Chọn AI cho buddy trước đã (gõ /ai trong khung chat).")) }
        return (p, p.stays ? L("\(p.name), on this Mac", "\(p.name), trên máy này") : "\(p.name) (\(p.company))")
    }

    @MainActor static func once(_ ask: String, system: String) async throws -> String {
        let (ai, why) = chosen()
        guard let ai else { throw Problem(message: why) }
        if let tool = ai as? ToolProvider { return try await run(tool, ask, system) }
        let key = try await key(for: ai, quiet: false)
        try Task.checkCancellation()
        let req = try ai.chatRequest([ChatTurn(role: .user, text: ask)], key: key, system: system)
        // A model on this Mac: past any proxy, and never on to another address.
        let (bytes, response) = try await (ai.stays ? LocalAI.session : URLSession.shared).bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await b in bytes { data.append(b); if data.count > 64_000 { break } }
            throw Problem(message: ai.problem(status: status, body: data))
        }
        var out = "", meter = AIMeter(), ended = false
        defer { AISpend.shared.add(meter, id: ai.id, stays: ai.stays) }
        do {
            for try await line in bytes.lines {
                meter.take(line)
                if !ended {
                    switch ai.read(line: line) {
                    case .text(let t): out += t
                    case .end(let note):
                        if let note { out += "\n\n" + note }
                        ended = true
                        // The counts may follow the last words; a server that sends none is not waited for.
                        if !meter.done { let task = bytes.task; Task { try? await Task.sleep(for: .seconds(2)); task.cancel() } }
                    case .failed(let m): throw Problem(message: m)
                    case nil: break
                    }
                }
                if ended, meter.done { break }
            }
        } catch where ended {}
        return try whole(out)
    }

    /// The key it needs, if any. `quiet`: one that is locked stays locked, and no Touch ID comes up for it.
    @MainActor private static func key(for ai: ChatProvider, quiet: Bool) async throws -> String {
        var key = ""
        func secret(_ name: String) async -> String? {
            await withCheckedContinuation { c in
                if quiet { VaultMemory.quietSecret(name) { c.resume(returning: $0) } } else { VaultMemory.secret(name) { c.resume(returning: $0) } }
            }
        }
        // Finds where it listens, and that it still keeps the words on this Mac.
        if let own = ai as? LocalProvider, await LocalAI.shared.check(own.engine) == .spread {
            throw Problem(message: L("oMLX shares its work with other Macs, so nothing was sent.", "oMLX đang chạy chung với máy khác nên chưa gửi gì."))
        }
        if ai.needsKey {
            guard let name = BuddySettings.keyName(ai.id) else { throw Problem(message: L("The buddy's AI has no key yet. Add it in the buddy's chat.", "AI của buddy chưa có khoá. Thêm trong khung chat của buddy.")) }
            let read = await secret(name)
            guard let read, let usable = ai.usable(read) else { throw Problem(message: L("Couldn't read \(name) from the Vault.", "Không đọc được \(name) từ Két.")) }
            key = usable
        } else if let own = BuddySettings.keyName(ai.id) {   // oMLX, when it asks for a key
            key = await secret(own) ?? ""
        }
        return key
    }

    /// The two that are light enough to be asked for a few words while the person types. The buddy's own AI is never used for that.
    enum Light: String { case haiku, local }
    /// Can it be used, and the model it would be. Nothing is loaded for it: with no small model loaded there is no name.
    @MainActor static func light(_ who: Light) async -> (usable: Bool, name: String?) {
        switch who {
        case .haiku: return (BuddySettings.keyName(ClaudeProvider().id) != nil, ClaudeModel.haiku.name)
        case .local: let now = await LocalAI.shared.loaded(); return (now.answers, now.small.map { LocalAI.short($0.name) })
        }
    }
    /// Those that turned the shape down, until the app quits.
    @MainActor private static var plain: Set<String> = []
    /// A few words in a fixed shape. Nothing comes up, whatever goes wrong: then it is nil.
    @MainActor static func brief(_ who: Light, _ ask: String, system: String, shape: [String: Any]) async -> String? {
        await withTaskGroup(of: String?.self) { g in
            g.addTask { try? await asked(who, ask, system, shape) }
            g.addTask { try? await Task.sleep(for: .seconds(ChatBrief.patience)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }
    @MainActor private static func asked(_ who: Light, _ ask: String, _ system: String, _ shape: [String: Any]) async throws -> String? {
        let ai: ChatProvider, here: LocalAI.Loaded?
        switch who {
        case .haiku: ai = ClaudeProvider(model: .haiku); here = nil
        case .local:
            // Looked up right before it is asked: one that has gone since would be loaded again.
            guard let m = await LocalAI.shared.loaded().small else { return nil }
            ai = LocalProvider(engine: m.engine, model: m.name); here = m
        }
        let key = try await key(for: ai, quiet: true)
        try Task.checkCancellation()
        let done = try await ChatBrief.ask(plain: plain.contains(ai.pick)) { shaped in
            if let here, here.engine == .ollama { return try ChatBrief.ollama(here, home: LocalAI.home(.ollama), ask: ask, system: system, shape: shaped ? shape : nil) }
            return ChatBrief.request(try ai.chatRequest([ChatTurn(role: .user, text: ask)], key: key, system: system), shape: shaped ? shape : nil)
        } send: { r in
            let (data, response) = try await (ai.stays ? LocalAI.session : URLSession.shared).data(for: r), status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { AISpend.shared.add(.of(data), id: ai.id, stays: ai.stays) }
            return (data, status)
        }
        if done.plain { plain.insert(ai.pick) }
        return done.text
    }

    /// An AI tool on this Mac with its own sign-in (Claude Code, Codex…), as the chat runs it: no tools, nothing to read.
    @MainActor private static func run(_ p: ToolProvider, _ ask: String, _ system: String) async throws -> String {
        guard let path = p.tool.path() else { throw Problem(message: L("\(p.tool.name) isn't installed on this Mac.", "Máy này chưa cài \(p.tool.name).")) }
        let run = ToolRun()
        var out = "", failed: String?, meter = AIMeter()
        defer { if !meter.uses.isEmpty || !out.isEmpty { AISpend.shared.add(meter, id: p.id) } }
        let lines: AsyncThrowingStream<String, Error>
        do { lines = try run.lines(path, p.tool.arguments(prompt: ask, system: system, model: p.model, effort: BuddySettings.effort)) }
        catch { throw Problem(message: L("Couldn't start \(p.tool.name): \(error.localizedDescription)", "Không chạy được \(p.tool.name): \(error.localizedDescription)")) }
        try await withTaskCancellationHandler {
            reading: for try await line in lines {
                meter.take(line)
                switch p.read(line: line) {
                case .text(let t)?: out += t
                case .end?: break reading
                case .failed(let m)?: failed = m; break reading
                case nil: break
                }
            }
        } onCancel: { run.stop() }
        try Task.checkCancellation()
        _ = await Task.detached { run.finish() }.value
        let complaint = failed ?? (out.isEmpty && !run.complaint.isEmpty ? run.complaint : nil)
        if let complaint {
            throw Problem(message: CLITool.signedOut(complaint) ? L("\(p.tool.name) needs you to sign in.", "\(p.tool.name) cần bạn đăng nhập.") : String(complaint.prefix(300)))
        }
        return try whole(out)
    }

    private static func whole(_ out: String) throws -> String {
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { throw Problem(message: L("The AI returned nothing.", "AI không trả về gì.")) }
        return t
    }
}
