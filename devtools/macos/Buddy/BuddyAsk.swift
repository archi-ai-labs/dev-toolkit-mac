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

    /// `longest`: only a few words are wanted, and the answer ends at so many tokens. That is asked for while the person does
    /// something else, so a key that is locked stays locked: no Touch ID comes up for it.
    @MainActor static func once(_ ask: String, system: String, longest: Int? = nil) async throws -> String {
        let (ai, why) = chosen()
        guard let ai else { throw Problem(message: why) }
        if let tool = ai as? ToolProvider { return try await run(tool, ask, system, longest == nil ? BuddySettings.effort : .low) }
        var key = ""
        func secret(_ name: String) async -> String? {
            await withCheckedContinuation { c in
                if longest == nil { VaultMemory.secret(name) { c.resume(returning: $0) } } else { VaultMemory.quietSecret(name) { c.resume(returning: $0) } }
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
        try Task.checkCancellation()
        let whole = try ai.chatRequest([ChatTurn(role: .user, text: ask)], key: key, system: system)
        // A model on this Mac: past any proxy, and never on to another address.
        let way = ai.stays ? LocalAI.session : URLSession.shared
        var (bytes, response) = try await way.bytes(for: longest.map { ChatProviders.brief(whole, longest: $0) } ?? whole)
        // Refused as it stands: once more without the word about thinking, which not every server takes.
        if let longest, (response as? HTTPURLResponse)?.statusCode == 400 { (bytes, response) = try await way.bytes(for: ChatProviders.brief(whole, longest: longest, plain: true)) }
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
                        if let note, longest == nil { out += "\n\n" + note }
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
        return try full(out)
    }

    /// An AI tool on this Mac with its own sign-in (Claude Code, Codex…), as the chat runs it: no tools, nothing to read.
    @MainActor private static func run(_ p: ToolProvider, _ ask: String, _ system: String, _ effort: Effort) async throws -> String {
        guard let path = p.tool.path() else { throw Problem(message: L("\(p.tool.name) isn't installed on this Mac.", "Máy này chưa cài \(p.tool.name).")) }
        let run = ToolRun()
        var out = "", failed: String?, meter = AIMeter()
        defer { if !meter.uses.isEmpty || !out.isEmpty { AISpend.shared.add(meter, id: p.id) } }
        let lines: AsyncThrowingStream<String, Error>
        do { lines = try run.lines(path, p.tool.arguments(prompt: ask, system: system, model: p.model, effort: effort)) }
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
        return try full(out)
    }

    private static func full(_ out: String) throws -> String {
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { throw Problem(message: L("The AI returned nothing.", "AI không trả về gì.")) }
        return t
    }
}
