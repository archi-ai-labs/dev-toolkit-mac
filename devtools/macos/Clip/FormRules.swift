import Foundation

// What the fill-in form (FormSheet.swift) checks and says. Pure, tested.

enum FormField: Hashable { case name, value, note, form }

/// What is in the form. The value stays in this process: never logged, saved in defaults or sent to the page.
struct FormDraft {
    var name = ""
    var note = ""
    /// Empty: guess from the name when saving.
    var kinds: Set<VaultKind> = []
    /// What the value field holds.
    var typed = ""
    /// Taken from the clipboard and not touched since: kept letter for letter, with its line breaks and outer spaces,
    /// which a hidden field would drop.
    var pasted: String?
    /// Filled in from the clipboard history: line breaks at its ends are kept too.
    var whole = false

    /// The public form for an item of the clipboard history: only a name is left to type.
    static func kept(_ text: String) -> FormDraft { FormDraft(pasted: text, whole: true) }

    /// The value to save; nil when there is none.
    var value: String? {
        let v = pasted.map { whole ? $0 : $0.trimmingCharacters(in: .newlines) } ?? typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : v
    }
    var cleanNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Which form it is.
struct FormSpec {
    enum Kind { case secret, open, apiKey }
    var kind: Kind
    /// The entry being edited; nil for a new one.
    var editing: String?

    var asksName: Bool { kind != .apiKey && editing == nil }
    var asksKinds: Bool { kind == .secret }
    var asksNote: Bool { kind != .apiKey }
    /// A secret being edited may leave the value empty: the stored one stays.
    var valueRequired: Bool { !(kind == .secret && editing != nil) }
    /// A public value may be a whole prompt or certificate, and has nothing to hide.
    var longValue: Bool { kind == .open }

    var title: String {
        if kind == .apiKey { return L("Claude API key", "API key Claude") }
        if let editing { return L("Edit \(editing)", "Sửa \(editing)") }
        return kind == .open ? L("Add a public item", "Thêm mục công khai") : L("Add a secret", "Thêm bí mật")
    }
    var lead: String {
        switch kind {
        case .secret: L("Kept in the Keychain. Editing or deleting asks for Touch ID or the Mac password.", "Cất trong Keychain. Sửa hay xoá thì hỏi Touch ID hoặc mật khẩu máy.")
        case .open: L("Kept in a plain file and shown on the page. Not for secrets.", "Lưu trong file thường và hiện trên trang. Đừng để bí mật ở đây.")
        case .apiKey: L("Kept in the Keychain. With Claude Haiku on, the text you select is sent to Anthropic.", "Cất trong Keychain. Khi bật Claude Haiku, chữ bạn bôi đen được gửi tới Anthropic.")
        }
    }
    var valueLabel: String {
        kind == .apiKey ? "API key" : valueRequired ? L("Value", "Giá trị") : L("New value", "Giá trị mới")
    }
    var nameExample: String { kind == .open ? L("e.g. TRON_MAIN_ADDR", "VD: TRON_MAIN_ADDR") : L("e.g. GITHUB_TOKEN", "VD: GITHUB_TOKEN") }
    var valueExample: String {
        switch kind {
        case .apiKey: L("e.g. sk-ant-…", "VD: sk-ant-…")
        case .open: L("e.g. a wallet address, or a whole prompt", "VD: địa chỉ ví, hoặc cả một prompt")
        case .secret: valueRequired ? L("e.g. ghp_…", "VD: ghp_…") : L("Leave empty to keep the old value", "Để trống: giữ giá trị cũ")
        }
    }
    var noteExample: String { kind == .open ? L("e.g. main wallet", "VD: ví chính") : L("e.g. repo read token, expires 03/2027", "VD: token đọc repo, hết hạn 03/2027") }
}

enum FormRules {
    /// Required fields still empty, in the order of the form.
    static func missing(_ d: FormDraft, _ spec: FormSpec) -> [FormField] {
        var out: [FormField] = []
        if spec.asksName, VaultName.normalize(d.name).isEmpty { out.append(.name) }
        if spec.valueRequired, d.value == nil { out.append(.value) }
        return out
    }

    /// "Còn thiếu: tên và giá trị", for the save button; nil when nothing is missing.
    static func missingLine(_ fields: [FormField], _ spec: FormSpec) -> String? {
        let words = fields.map { $0 == .name ? L("name", "tên") : spec.kind == .apiKey ? "API key" : L("value", "giá trị") }
        return words.isEmpty ? nil : L("Still missing: ", "Còn thiếu: ") + words.joined(separator: L(" and ", " và "))
    }

    /// Under an empty required field, once saving was tried.
    static func missingHint(_ f: FormField, _ spec: FormSpec) -> String {
        f == .name ? L("Give it a name to save", "Đặt tên thì mới lưu được")
            : spec.kind == .apiKey ? L("Paste the API key to save", "Dán API key thì mới lưu được")
            : L("Paste or type the value to save", "Dán hoặc gõ giá trị thì mới lưu được")
    }

    /// Fields whose content can't be saved, each with how to fix it. Empty fields are `missing`, not wrong.
    /// `secrets`, `open`: the names already on each side of the Vault. A name lives on one side only.
    static func wrong(_ d: FormDraft, _ spec: FormSpec, secrets: Set<String> = [], open: Set<String> = []) -> [FormField: String] {
        var out: [FormField: String] = [:]
        let name = VaultName.normalize(d.name)
        if spec.asksName, !name.isEmpty {
            if let p = VaultName.problem(name) { out[.name] = p }
            else if spec.kind == .open, secrets.contains(name) {
                out[.name] = L("Already a secret. Pick another name, or delete the secret.", "Đã có ở phần bí mật. Đặt tên khác, hoặc xoá bí mật đó.")
            } else if spec.kind == .secret, open.contains(name) {
                out[.name] = L("Already public. Pick another name, or delete the public item.", "Đã có ở phần công khai. Đặt tên khác, hoặc xoá mục đó.")
            }
        }
        if spec.kind == .apiKey, let v = d.value?.trimmingCharacters(in: .whitespacesAndNewlines), v.contains(where: \.isWhitespace) {
            out[.value] = L("There is a space or line break in it. Copy the key alone.", "Có khoảng trắng hoặc xuống dòng ở giữa. Chép riêng key thôi.")
        }
        return out
    }

    /// Under the name while it is typed: how it will be stored, or how many characters are left.
    static func nameHint(_ raw: String) -> String? {
        let name = VaultName.normalize(raw), left = VaultName.maxLength - name.count
        if left < 0 { return nil }
        if left <= VaultName.maxLength / 4 { return L("\(left) characters left", "Còn \(left) ký tự") }
        return name.isEmpty || name == raw || !VaultName.isValid(name) ? nil : L("Saved as \(name)", "Sẽ lưu là \(name)")
    }

    /// Beside the kinds while none is picked: the one the name points to.
    static func kindHint(_ d: FormDraft, _ spec: FormSpec) -> String {
        let name = VaultName.normalize(spec.editing ?? d.name)
        if !d.kinds.isEmpty { return "" }
        return name.isEmpty ? L("none picked: read from the name", "bỏ trống thì nhận theo tên")
            : L("from the name: \(VaultKind.guess(name).label)", "theo tên: \(VaultKind.guess(name).label)")
    }

    static var clipboardHint: String { L("The clipboard is empty. Copy the value first (⌘C).", "Clipboard đang trống. Chép giá trị trước (⌘C).") }

    static func lines(_ s: String) -> Int {
        s.trimmingCharacters(in: .newlines).replacingOccurrences(of: "\r\n", with: "\n").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
    }
    /// Shown in place of the hidden field when what was pasted has line breaks (a key, a certificate).
    static func pastedLine(_ s: String) -> String { L("\(lines(s)) lines from the clipboard", "\(lines(s)) dòng từ clipboard") }
}
