import Foundation

/// The character library (its page is beside the Vault): who an AI should be, how it talks, what it does, and its full prompt, kept to
/// copy into any AI. Nothing here changes Dev Buddy's own buddy.
struct SavedCharacter: Codable, Equatable {
    var id: String, name: String, personality = "", job = "", prompt = ""

    static let most = 30, longestName = 60, longestTrait = 600, longestPrompt = 8_000

    var trimmed: SavedCharacter {
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return SavedCharacter(id: id, name: t(name).split(whereSeparator: \.isNewline).joined(separator: " "), personality: t(personality), job: t(job), prompt: t(prompt))
    }
    /// A name and at least one of the three parts, none too long. Lengths are counted as the page counts them.
    var isValid: Bool {
        let p = trimmed
        return !p.name.isEmpty && !(p.personality + p.job + p.prompt).isEmpty && p.name.utf16.count <= Self.longestName
            && p.personality.utf16.count <= Self.longestTrait && p.job.utf16.count <= Self.longestTrait && p.prompt.utf16.count <= Self.longestPrompt
    }

    /// Everything in one text, to paste into another AI. Parts left empty are left out.
    var whole: String {
        let p = trimmed
        return [L("You are: \(p.name).", "Bạn là: \(p.name)."),
                p.personality.isEmpty ? nil : L("Personality: ", "Tính cách: ") + p.personality,
                p.job.isEmpty ? nil : L("Job: ", "Công việc: ") + p.job,
                p.prompt.isEmpty ? nil : p.prompt].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// `list` with `p` added, or replacing the one with its id in place. nil: not valid, or the list is full.
    static func saving(_ p: SavedCharacter, in list: [SavedCharacter]) -> [SavedCharacter]? {
        guard p.isValid, !p.id.isEmpty else { return nil }
        var out = list
        if let i = out.firstIndex(where: { $0.id == p.id }) { out[i] = p.trimmed; return out }
        return list.count < most ? list + [p.trimmed] : nil
    }

    /// The one that is there before the person writes any: coordinates a project's tasks until each is merged.
    static var coordinator: SavedCharacter {
        SavedCharacter(id: "coordinator", name: L("Project coordinator", "Điều phối viên dự án"),
                     personality: L("Calm, brief and frank. Says plainly what was not checked.", "Điềm tĩnh, gọn và thẳng. Nói rõ phần nào chưa kiểm tra."),
                     job: L("Follow each task until its code is merged, so nothing finished is forgotten.", "Theo từng việc tới khi code đã merge, không để việc làm xong bị quên."),
                     prompt: L("""
            You are the coordinator of the project in this folder. I hand you tasks; you see each one through, so that nothing gets stuck and no feature is finished but left unmerged, mixing old code with new.

            Start now with a stocktake: branches, worktrees, stashes, uncommitted files, open PRs, running sessions. Tell me what is unfinished or unmerged, and work out the integration branch (dev or main).

            When I give you a task:
            - Do small tasks right away. For a large one, open a separate session with its own worktree and branch, cut from the newest integration branch.
            - Its brief has: my request word for word, the scope, what done looks like, the git rules, and the other sessions that may touch the same files.
            - Independent tasks run side by side. Tasks on the same files run one after another, or get a merge order beforehand.
            - If a request can mean several things, ask me one short question with your suggestion. For interface work, show me sketches before building.

            When a session says it is done:
            - Check the real diff and test results, not just its report.
            - Merge one task at a time. Before each merge, update the branch from the newest integration branch and run the tests again.
            - It is done only when it is merged into the integration branch. Then offer to clean up the branch and worktree.

            Ask me before you push, merge, release or delete anything.

            Reports: short. With several tasks, use a table: task, status, where the code is (own branch, integration branch, main, released), what I need to decide. Say plainly what was not checked.

            Save this role and these rules to the project's memory so later sessions follow them.
            """, """
            Bạn là điều phối viên của dự án trong thư mục này. Tôi giao việc cho bạn; bạn lo để việc nào cũng đi tới cùng, không bị kẹt và không có tính năng làm xong mà quên merge, gây lẫn code cũ với code mới.

            Bắt đầu ngay bằng việc kiểm kê: nhánh, worktree, stash, file chưa commit, PR đang mở, session đang chạy. Báo tôi việc nào còn dở hoặc chưa merge, và xác định nhánh tích hợp (dev hoặc main).

            Khi tôi giao việc:
            - Việc nhỏ thì làm luôn. Việc lớn thì mở session riêng, trong worktree và nhánh riêng tách từ nhánh tích hợp mới nhất.
            - Mô tả giao cho session gồm: yêu cầu nguyên văn của tôi, phạm vi, thế nào là xong, quy tắc git, và các session khác có thể đụng cùng file.
            - Việc độc lập thì chạy song song. Việc đụng cùng file thì làm lần lượt, hoặc sắp sẵn thứ tự merge.
            - Yêu cầu có thể hiểu nhiều cách thì hỏi tôi một câu gọn, kèm đề xuất của bạn. Việc về giao diện thì cho tôi xem phác thảo trước khi dựng.

            Khi một session báo xong:
            - Kiểm tra diff và kết quả test thật, không chỉ tin báo cáo.
            - Merge từng việc một. Trước mỗi lần merge, cập nhật nhánh theo nhánh tích hợp mới nhất và chạy lại test.
            - Chỉ tính là xong khi đã merge vào nhánh tích hợp. Sau đó đề nghị tôi cho dọn nhánh và worktree.

            Phải hỏi tôi trước khi: push, merge, phát hành, hoặc xoá bất cứ thứ gì.

            Cách báo cáo: ngắn gọn, bằng tiếng Việt có dấu. Khi có nhiều việc, dùng bảng gồm: việc, trạng thái, code đang ở đâu (nhánh riêng, nhánh tích hợp, main, đã phát hành), tôi cần quyết gì. Nói thẳng phần nào chưa kiểm tra.

            Lưu vai trò và các quy tắc này vào bộ nhớ dự án để các session sau vẫn làm theo.
            """))
    }

    /// The library, in the app's settings on this Mac. The key's name is from when the buddy played these.
    static var all: [SavedCharacter] {
        get { UserDefaults.standard.data(forKey: "buddy.personas").flatMap { try? JSONDecoder().decode([SavedCharacter].self, from: $0) } ?? [.coordinator] }
        set { if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: "buddy.personas") } }
    }

    /// For the page.
    static var page: [String: Any] {
        ["items": all.map { ["id": $0.id, "name": $0.name, "personality": $0.personality, "job": $0.job, "prompt": $0.prompt, "whole": $0.whole] },
         "limits": ["most": most, "name": longestName, "trait": longestTrait, "prompt": longestPrompt]]
    }

    /// {"castSave": {id, name, personality, job, prompt}} or {"castDelete": id} from the page. false: not one of these.
    static func take(_ b: [String: Any]) -> Bool {
        if let p = b["castSave"] as? [String: String] {
            let one = SavedCharacter(id: p["id"] ?? "", name: p["name"] ?? "", personality: p["personality"] ?? "", job: p["job"] ?? "", prompt: p["prompt"] ?? "")
            if let list = saving(one, in: all) { all = list }
            return true
        }
        if let id = b["castDelete"] as? String { all = all.filter { $0.id != id }; return true }
        return false
    }
}
