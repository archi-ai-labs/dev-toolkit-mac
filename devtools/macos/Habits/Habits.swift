import Foundation

// The habits inside the running app: the one store, opened the first time something asks for it, and what the buddy's chat
// needs from it in the chat's own terms. Used from the main thread only, like the chat.

@MainActor
enum Habits {
    /// nil when the rules did not load (habit-core.js missing from the app): the chat then knows nothing of habits.
    static let store: HabitStore? = HabitCore.bundled().map { HabitStore(core: $0) }

    private static var lang: String { Lang.current.rawValue }

    /// What the chat is told about the person's habits.
    static func context() -> String? { store?.chatContext() }

    /// The button's words for an offer the answer wrote. nil: not an offer that can be carried out now, so no button.
    static func title(offer: String) -> String? {
        guard let store, case .success(let title) = store.preview(offer: offer, lang: lang) else { return nil }
        return title
    }

    /// The offer could not be carried out because no habit (or more than one) goes by the name it gave: the chat then
    /// asks which habit was meant instead of dropping the button.
    static func unknown(offer: String) -> Bool {
        guard let store, case .failure(let r) = store.preview(offer: offer, lang: lang) else { return false }
        return r.code == "NOT_FOUND"
    }

    /// Today's habits, in day order. Empty without the habit rules or when the file cannot be read.
    static func today() -> [HabitToday] {
        guard let store, store.state == .ready, let list = store.today().body?["habits"] as? [[String: Any]] else { return [] }
        return list.compactMap(HabitToday.init(core:))
    }

    /// Today's schedule. nil: no habit rules in this copy, or the file cannot be read (`unreadable`).
    static func plan() -> HabitPlan? {
        guard let store, store.state == .ready, let body = store.today().body, let list = body["habits"] as? [[String: Any]] else { return nil }
        let day = (body["day"] as? [[String: Any]] ?? []).compactMap { d -> (id: String, at: Int?, past: Bool)? in
            (d["id"] as? String).map { ($0, (d["atMin"] as? NSNumber)?.intValue, d["past"] as? Bool ?? false) }
        }
        return HabitPlan(habits: list.compactMap(HabitToday.init(core:)), day: day, next: body["next"] as? String)
    }
    static var unreadable: Bool { if case .readOnly? = store?.state { true } else { false } }

    /// Carries out an offer the person pressed. nil: done; otherwise why not, in the person's language.
    static func take(offer: String) -> String? {
        guard let store else { return L("Habits are not available in this copy of Dev Buddy.", "Bản Dev Buddy này không có phần thói quen.") }
        switch store.accept(offer: offer, lang: lang) {
        case .changed, .same: return nil
        case .refused(let code, _): return why(code)
        }
    }

    static func why(_ code: String) -> String {
        if case .readOnly = store?.state { return L("The habits file can't be read, so nothing was changed.", "Không đọc được file thói quen nên chưa đổi gì.") }
        return switch code {
        case "NOT_FOUND": L("That habit is no longer there, or the words fit more than one.", "Không còn thói quen đó, hoặc lời mô tả khớp với nhiều thói quen.")
        case "DATE_NOT_LOGGABLE": L("That day can no longer be logged.", "Ngày đó không còn ghi được nữa.")
        case "ANCHOR_CYCLE": L("A habit cannot follow itself, even through another one.", "Thói quen không thể nối sau chính nó, kể cả qua thói quen khác.")
        case "ANCHOR_NOT_ELIGIBLE": L("A habit can follow another only once that one is steady.", "Chỉ nối được sau một thói quen khi thói quen đó đã đều đặn.")
        case "ANCHOR_HAS_DEPENDENTS": L("Other habits follow this one. Move them first.", "Có thói quen khác đang nối sau việc này. Chuyển chúng đi trước.")
        case "DRAFT_INCOMPLETE": L("A new habit needs who you are becoming, a two-minute version, what it follows and where.", "Thói quen mới cần: bạn muốn trở thành người thế nào, bản 2 phút, làm sau việc gì và ở đâu.")
        case "SCHEMA_NEWER": L("The habits file is from a newer Dev Buddy. Update Dev Buddy first.", "File thói quen là của bản Dev Buddy mới hơn. Hãy cập nhật Dev Buddy trước.")
        case "SAVE_FAILED": L("The change could not be saved.", "Không lưu được thay đổi.")
        default: L("Habits could not make that change.", "Phần Thói quen không thực hiện được thay đổi này.")
        }
    }
}

extension HabitToday {
    /// One habit of the habit rules' today() answer.
    init?(core h: [String: Any]) {
        guard let text = h["text"] as? String, let state = h["today"] as? String else { return nil }
        self.init(text: text, behavior: h["behavior"] as? String, identity: h["identity"] as? String, after: h["after"] as? String,
                  state: state, timeMin: (h["timeMin"] as? NSNumber)?.intValue, rhythm: h["rhythm"] as? String,
                  id: h["id"] as? String ?? "")
    }
}
